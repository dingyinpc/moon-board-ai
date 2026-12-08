#!/usr/bin/env python3
"""
moon-board-ai | Interactive Visual Web Studio Server (Zero Third-Party Dependencies)

Serves `web/` AND provides live local APIs so users can drag-and-drop or one-click import
Python AI scripts (`.py`) and watch Human-vs-Python, MoonBit-vs-Python, or Python-vs-Python
games play out step-by-step with real-time animations and transparent protocol logs.

Supports two Python script styles automatically:
  1. Simple Function Bot: defines `def choose_move(state: dict)` (returns move str or dict)
  2. Standard UCI / UCCI / `ai_duel.py` Stdin/Stdout Bot (like `tools/bots/py_greedy_bot.py`)

Usage:
  python tools/web_studio.py                 # starts on http://127.0.0.1:8080
  python tools/web_studio.py --port 18089    # custom port
"""

from __future__ import annotations

import argparse
import ast
import atexit
import json
import mimetypes
import os
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import uuid
from dataclasses import dataclass, field
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Dict, List, Optional, Tuple


REPO_ROOT = Path(__file__).resolve().parent.parent
WEB_DIR = REPO_ROOT / "web"
BOTS_DIR = REPO_ROOT / "tools" / "bots"

BUILTIN_CATALOG = [
    {
        "id": "builtin:gemini_4_neon_bot.py",
        "filename": "gemini_4_neon_bot.py",
        "label": "MoonBit Neon（原生编译三棋旗舰）",
        "description": "核心 100% 由 MoonBit 编译驱动：PVS+Aspiration+LMR+History 搜索 + 位棋盘结构评估 + 象棋士象全/中炮 + 五子棋 VCF 绝杀 + 经典开局库",
    },
    {
        "id": "builtin:gemini_4_hydrogen_bot.py",
        "filename": "gemini_4_hydrogen_bot.py",
        "label": "MoonBit Hydrogen（动态攻杀三棋旗舰）",
        "description": "核心 100% 由 MoonBit 编译驱动：动态反击开局库 + PVS/LMR 深度裁剪 + 12 步五子棋 VCF 求解，适合与 Neon 互弈评测",
    },
    {
        "id": "builtin:py_ab_baseline.py",
        "filename": "py_ab_baseline.py",
        "label": "纯 Python Alpha-Beta 基线（速度对比）",
        "description": "纯 Python 实现的国际象棋 Alpha-Beta 对照基线，用于与 MoonBit 原生引擎同深度直测节点吞吐加速比与棋力差",
    },
    {
        "id": "builtin:py_greedy_bot.py",
        "filename": "py_greedy_bot.py",
        "label": "基础贪心示例 Bot（1-Ply Demo）",
        "description": "轻量 1 层吃子贪心示例脚本，适合作为对比基准或教学参考（UCI/UCCI，支持三棋）",
    },
    {
        "id": "builtin:py_random_bot.py",
        "filename": "py_random_bot.py",
        "label": "随机基准 Bot（Random）",
        "description": "46 行极简确定性随机走子基准脚本（UCI/UCCI 协议，支持三棋）",
    },
]

# Persistent line-delimited JSON worker runner for function-style bots (keeps TT warm across moves!)
FUNCTION_BOT_RUNNER = r"""
import contextlib
import importlib.util
import io
import json
import sys
import traceback

def main():
    script_path = sys.argv[1]
    stdout_buf = io.StringIO()
    try:
        spec = importlib.util.spec_from_file_location("user_board_bot", script_path)
        if spec is None or spec.loader is None:
            raise RuntimeError("Unable to load Python module")
        mod = importlib.util.module_from_spec(spec)
        with contextlib.redirect_stdout(stdout_buf):
            spec.loader.exec_module(mod)
            fn = getattr(mod, "choose_move", None)
            if not callable(fn):
                raise RuntimeError("Script does not define callable choose_move(state)")
    except Exception as exc:
        print(json.dumps({
            "ok": False,
            "error": f"{type(exc).__name__}: {exc}",
            "traceback": traceback.format_exc(),
            "prints": stdout_buf.getvalue(),
        }, ensure_ascii=False), flush=True)
        return

    print(json.dumps({"ok": True, "ready": True}, ensure_ascii=False), flush=True)

    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        if line == "__QUIT__":
            break
        stdout_buf = io.StringIO()
        try:
            state = json.loads(line)
            with contextlib.redirect_stdout(stdout_buf):
                result = fn(state)
        except Exception as exc:
            print(json.dumps({
                "ok": False,
                "error": f"{type(exc).__name__}: {exc}",
                "traceback": traceback.format_exc(),
                "prints": stdout_buf.getvalue(),
            }, ensure_ascii=False), flush=True)
            continue

        move = ""
        thought = ""
        score = None
        if isinstance(result, str):
            move = result.strip()
        elif isinstance(result, dict):
            move = str(result.get("move", "")).strip()
            thought = str(result.get("thought", "")).strip()
            sc = result.get("score", None)
            if isinstance(sc, (int, float)):
                score = int(sc)
        else:
            print(json.dumps({
                "ok": False,
                "error": f"choose_move() must return str or dict, got {type(result).__name__}",
                "prints": stdout_buf.getvalue(),
            }, ensure_ascii=False), flush=True)
            continue

        print(json.dumps({
            "ok": True,
            "move": move,
            "thought": thought,
            "score": score,
            "prints": stdout_buf.getvalue(),
        }, ensure_ascii=False), flush=True)

if __name__ == "__main__":
    main()
"""


def detect_bot_protocol(code: str) -> str:
    """Returns 'function' if top-level `def choose_move` exists, else 'uci'."""
    tree = ast.parse(code)
    for node in tree.body:
        if isinstance(node, ast.FunctionDef) and node.name == "choose_move":
            return "function"
    return "uci"


@dataclass
class BotEntry:
    id: str
    filename: str
    label: str
    protocol: str  # "function" | "uci"
    path: Path
    description: str
    lines: int
    builtin: bool = False

    def to_public_dict(self) -> dict:
        return {
            "id": self.id,
            "filename": self.filename,
            "label": self.label,
            "protocol": self.protocol,
            "description": self.description,
            "lines": self.lines,
            "builtin": self.builtin,
        }


class UciWorker:
    """Manages one persistent UCI/UCCI Python subprocess for fast step-by-step moves."""

    def __init__(self, script_path: Path, protocol_cmd: str) -> None:
        self.script_path = script_path
        self.protocol_cmd = protocol_cmd  # "uci" or "ucci"
        self.ok_token = "ucciok" if protocol_cmd == "ucci" else "uciok"
        self.needs_legal_moves = False
        self.engine_name = script_path.name
        self._lock = threading.Lock()
        self._lines: "queue.Queue[Optional[str]]" = queue.Queue()
        self.proc = subprocess.Popen(
            [sys.executable, "-u", str(script_path)],
            cwd=str(REPO_ROOT),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            bufsize=1,
        )
        self._reader = threading.Thread(target=self._read_loop, daemon=True)
        self._reader.start()

    def _read_loop(self) -> None:
        assert self.proc.stdout is not None
        try:
            for line in self.proc.stdout:
                self._lines.put(line.rstrip("\r\n"))
        finally:
            self._lines.put(None)

    def is_alive(self) -> bool:
        return self.proc.poll() is None

    def _send(self, line: str, io_log: List[str], redact_label: Optional[str] = None) -> None:
        if self.proc.poll() is not None or self.proc.stdin is None:
            raise RuntimeError("Python bot process exited unexpectedly")
        self.proc.stdin.write(line + "\n")
        self.proc.stdin.flush()
        io_log.append(f">> {redact_label if redact_label is not None else line}")

    def _read_until(
        self, targets: Tuple[str, ...], timeout_s: float, io_log: List[str]
    ) -> List[str]:
        collected: List[str] = []
        deadline = time.monotonic() + timeout_s
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0:
                raise TimeoutError(f"Bot timed out after {timeout_s:.1f}s waiting for {targets}")
            try:
                line = self._lines.get(timeout=rem)
            except queue.Empty:
                raise TimeoutError(f"Bot timed out after {timeout_s:.1f}s waiting for {targets}")
            if line is None:
                err = self.proc.stderr.read() if self.proc.stderr else ""
                raise RuntimeError(f"Bot closed stdout unexpectedly. stderr={err.strip()}")
            collected.append(line)
            io_log.append(f"<< {line}")
            stripped = line.strip()
            if stripped in targets or any(stripped.startswith(t + " ") for t in targets):
                return collected

    def handshake(self, timeout_s: float = 6.0) -> List[str]:
        io_log: List[str] = []
        self._send(self.protocol_cmd, io_log)
        lines = self._read_until((self.ok_token,), timeout_s, io_log)
        for ln in lines:
            low = ln.lower()
            if "needslegalmoves" in low:
                self.needs_legal_moves = True
            if ln.startswith("id name "):
                self.engine_name = ln[len("id name "):].strip()
        self._send("isready", io_log)
        self._read_until(("readyok",), timeout_s, io_log)
        return io_log

    def request_move(
        self,
        start_fen: str,
        fen: str,
        moves: List[str],
        legal_moves: List[str],
        depth: int,
        timeout_s: float = 10.0,
    ) -> Tuple[str, float, List[str], str]:
        with self._lock:
            io_log: List[str] = []
            if start_fen:
                pos_cmd = f"position fen {start_fen}"
            else:
                pos_cmd = "position startpos"
            if moves:
                pos_cmd += " moves " + " ".join(moves)
            self._send(pos_cmd, io_log)

            if self.needs_legal_moves:
                if fen:
                    self._send(f"fen {fen}", io_log)
                sample = " ".join(legal_moves[:6]) + (" ..." if len(legal_moves) > 6 else "")
                self._send(
                    "legalmoves " + " ".join(legal_moves),
                    io_log,
                    redact_label=f"legalmoves ({len(legal_moves)} moves: {sample})",
                )

            go_cmd = f"go depth {max(1, min(depth, 8))}"
            t0 = time.perf_counter()
            self._send(go_cmd, io_log)
            lines = self._read_until(("bestmove", "nobestmove"), timeout_s, io_log)
            elapsed_ms = (time.perf_counter() - t0) * 1000.0

            thought_lines = [ln for ln in lines if ln.startswith("info ")]
            thought = thought_lines[-1] if thought_lines else ""

            last = lines[-1].strip()
            if last == "nobestmove":
                return "", elapsed_ms, io_log, thought
            parts = last.split()
            mv = parts[1] if len(parts) >= 2 else ""
            if mv in ("(none)", "0000", "none"):
                mv = ""
            return mv, elapsed_ms, io_log, thought

    def close(self) -> None:
        if self.proc.poll() is None:
            try:
                if self.proc.stdin:
                    self.proc.stdin.write("quit\n")
                    self.proc.stdin.flush()
                self.proc.wait(timeout=1.0)
            except Exception:
                self.proc.kill()


class FunctionWorker:
    """Warm persistent subprocess for `def choose_move(state)` bots (keeps TT hot across moves)."""

    def __init__(self, runner_path: Path, script_path: Path) -> None:
        self.script_path = script_path
        self._lock = threading.Lock()
        self._lines: "queue.Queue[Optional[str]]" = queue.Queue()
        self.proc = subprocess.Popen(
            [sys.executable, "-u", str(runner_path), str(script_path)],
            cwd=str(REPO_ROOT),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
            bufsize=1,
        )
        self._reader = threading.Thread(target=self._read_loop, daemon=True)
        self._reader.start()

        ready_raw = self._read_line(timeout_s=8.0)
        ready = json.loads(ready_raw)
        if not ready.get("ok"):
            self.close()
            raise RuntimeError(ready.get("error", "脚本初始化失败"))

    def _read_loop(self) -> None:
        assert self.proc.stdout is not None
        try:
            for line in self.proc.stdout:
                self._lines.put(line.rstrip("\r\n"))
        finally:
            self._lines.put(None)

    def _read_line(self, timeout_s: float) -> str:
        try:
            line = self._lines.get(timeout=timeout_s)
        except queue.Empty:
            raise TimeoutError(f"脚本 {self.script_path.name} 执行超时（> {timeout_s:.0f}s）")
        if line is None:
            err = self.proc.stderr.read() if self.proc.stderr else ""
            raise RuntimeError(f"脚本进程意外退出: {err.strip()}")
        return line

    def is_alive(self) -> bool:
        return self.proc.poll() is None

    def call(self, state: dict, timeout_s: float = 12.0) -> Tuple[dict, float]:
        with self._lock:
            if self.proc.poll() is not None or self.proc.stdin is None:
                raise RuntimeError("Python 脚本工作进程已退出")
            t0 = time.perf_counter()
            self.proc.stdin.write(json.dumps(state, ensure_ascii=False) + "\n")
            self.proc.stdin.flush()
            line = self._read_line(timeout_s=timeout_s)
            elapsed_ms = (time.perf_counter() - t0) * 1000.0
            return json.loads(line), elapsed_ms

    def close(self) -> None:
        if self.proc.poll() is None:
            try:
                if self.proc.stdin:
                    self.proc.stdin.write("__QUIT__\n")
                    self.proc.stdin.flush()
                self.proc.wait(timeout=1.0)
            except Exception:
                self.proc.kill()


DEFAULT_PRELOAD_IDS = (
    "builtin:gemini_4_neon_bot.py",
    "builtin:gemini_4_hydrogen_bot.py",
)
STUDIO_CACHE_DIR = REPO_ROOT / "tools" / ".studio_cache"
STUDIO_STATE_FILE = STUDIO_CACHE_DIR / "imported_state.json"


class BotRegistry:
    """Thread-safe registry for built-in and drag-and-drop imported Python bots."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        STUDIO_CACHE_DIR.mkdir(parents=True, exist_ok=True)
        self._temp_dir = STUDIO_CACHE_DIR
        self._runner_path = self._temp_dir / "_function_runner.py"
        self._runner_path.write_text(FUNCTION_BOT_RUNNER, encoding="utf-8")
        self._builtins: Dict[str, BotEntry] = {}
        self._imported: Dict[str, BotEntry] = {}
        self._workers: Dict[Tuple[str, str], UciWorker] = {}
        self._fn_workers: Dict[str, FunctionWorker] = {}
        self._load_builtins()
        self._restore_imported_state()
        atexit.register(self.cleanup)

    def _restore_imported_state(self) -> None:
        """Restores preloaded flagship bots and any persisted custom scripts across restarts."""
        if STUDIO_STATE_FILE.exists():
            try:
                saved = json.loads(STUDIO_STATE_FILE.read_text(encoding="utf-8"))
            except Exception:
                saved = {}
        else:
            saved = {"builtins": list(DEFAULT_PRELOAD_IDS), "customs": []}

        builtin_ids = saved.get("builtins", list(DEFAULT_PRELOAD_IDS))
        for bid in builtin_ids:
            if bid in self._builtins:
                self._imported[bid] = self._builtins[bid]

        for item in saved.get("customs", []):
            p = Path(item.get("path", ""))
            if not p.exists():
                continue
            try:
                code = p.read_text(encoding="utf-8")
                proto = detect_bot_protocol(code)
            except Exception:
                continue
            entry = BotEntry(
                id=item["id"],
                filename=item["filename"],
                label=item.get("label") or Path(item["filename"]).stem,
                protocol=proto,
                path=p,
                description=item.get("description") or "自定义 Python 脚本",
                lines=len(code.splitlines()),
                builtin=False,
            )
            self._imported[entry.id] = entry

        self._save_imported_state_locked()

    def _save_imported_state_locked(self) -> None:
        builtins_list = [b.id for b in self._imported.values() if b.builtin]
        customs_list = [
            {
                "id": b.id,
                "filename": b.filename,
                "label": b.label,
                "description": b.description,
                "path": str(b.path),
            }
            for b in self._imported.values()
            if not b.builtin
        ]
        STUDIO_STATE_FILE.write_text(
            json.dumps({"builtins": builtins_list, "customs": customs_list}, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )

    def _load_builtins(self) -> None:
        for item in BUILTIN_CATALOG:
            path = BOTS_DIR / item["filename"]
            if not path.exists():
                continue
            code = path.read_text(encoding="utf-8")
            proto = detect_bot_protocol(code)
            entry = BotEntry(
                id=item["id"],
                filename=item["filename"],
                label=item["label"],
                protocol=proto,
                path=path,
                description=item["description"],
                lines=len(code.splitlines()),
                builtin=True,
            )
            self._builtins[entry.id] = entry

    def list_builtins(self) -> List[dict]:
        with self._lock:
            return [b.to_public_dict() for b in self._builtins.values()]

    def list_imported(self) -> List[dict]:
        with self._lock:
            return [b.to_public_dict() for b in self._imported.values()]

    def get(self, bot_id: str) -> Optional[BotEntry]:
        with self._lock:
            return self._imported.get(bot_id) or self._builtins.get(bot_id)

    def get_source(self, bot_id: str) -> Optional[dict]:
        entry = self.get(bot_id)
        if not entry or not entry.path.exists():
            return None
        return {
            **entry.to_public_dict(),
            "code": entry.path.read_text(encoding="utf-8", errors="replace"),
        }

    def import_builtin(self, builtin_id: str) -> BotEntry:
        with self._lock:
            src = self._builtins.get(builtin_id)
            if not src:
                raise KeyError(f"Unknown built-in bot: {builtin_id}")
            if builtin_id not in self._imported:
                self._imported[builtin_id] = src
                self._save_imported_state_locked()
            return self._imported[builtin_id]

    def import_custom(self, filename: str, code: str) -> BotEntry:
        clean_name = Path(filename or "custom_bot.py").name
        if not clean_name.lower().endswith(".py"):
            raise ValueError("仅支持导入 .py 格式的 Python 脚本文件")
        if len(code.encode("utf-8")) > 512 * 1024:
            raise ValueError("脚本文件过大（上限 512 KB）")

        try:
            protocol = detect_bot_protocol(code)
        except SyntaxError as exc:
            raise ValueError(f"Python 语法错误 (第 {exc.lineno} 行): {exc.msg}")

        bot_id = f"py:{uuid.uuid4().hex[:8]}"
        safe_disk_name = f"{bot_id.replace(':', '_')}_{clean_name}"
        dest = self._temp_dir / safe_disk_name
        dest.write_text(code, encoding="utf-8")

        label = Path(clean_name).stem
        desc = (
            "函数式 Bot（检测到 def choose_move）"
            if protocol == "function"
            else "标准 UCI/UCCI Stdin/Stdout 协议 Bot"
        )
        entry = BotEntry(
            id=bot_id,
            filename=clean_name,
            label=label,
            protocol=protocol,
            path=dest,
            description=desc,
            lines=len(code.splitlines()),
            builtin=False,
        )
        with self._lock:
            self._imported[bot_id] = entry
            self._save_imported_state_locked()
        return entry

    def remove(self, bot_id: str) -> bool:
        with self._lock:
            existed = self._imported.pop(bot_id, None) is not None
            dead_keys = [k for k in self._workers if k[0] == bot_id]
            for k in dead_keys:
                w = self._workers.pop(k)
                w.close()
            fw = self._fn_workers.pop(bot_id, None)
            if fw is not None:
                fw.close()
            if existed:
                self._save_imported_state_locked()
            return existed

    def _get_or_spawn_fn_worker(self, entry: BotEntry) -> FunctionWorker:
        with self._lock:
            worker = self._fn_workers.get(entry.id)
            if worker is not None and not worker.is_alive():
                worker.close()
                worker = None
                self._fn_workers.pop(entry.id, None)
            if worker is None:
                worker = FunctionWorker(self._runner_path, entry.path)
                self._fn_workers[entry.id] = worker
        return worker

    def _get_or_spawn_worker(self, entry: BotEntry, game: str) -> Tuple[UciWorker, List[str]]:
        proto_cmd = "ucci" if game == "xiangqi" else "uci"
        key = (entry.id, proto_cmd)
        handshake_log: List[str] = []
        with self._lock:
            worker = self._workers.get(key)
            if worker is not None and not worker.is_alive():
                worker.close()
                worker = None
                self._workers.pop(key, None)
            if worker is None:
                worker = UciWorker(entry.path, proto_cmd)
                try:
                    handshake_log = worker.handshake(timeout_s=6.0)
                except Exception:
                    worker.close()
                    raise
                self._workers[key] = worker
        return worker, handshake_log

    def compute_move(self, payload: dict) -> dict:
        bot_id = str(payload.get("bot_id", ""))
        entry = self.get(bot_id)
        if not entry:
            raise KeyError(f"未找到已导入的 Python 脚本: {bot_id}")

        game = str(payload.get("game", "chess"))
        legal_moves = list(payload.get("legal_moves") or [])
        if not legal_moves:
            return {
                "ok": True,
                "move": "",
                "time_ms": 0,
                "bot_name": entry.label,
                "protocol": entry.protocol,
                "thought": "当前局面无合法走法",
                "score": None,
                "io_log": [],
            }

        if entry.protocol == "function":
            return self._run_function_move(entry, payload)
        return self._run_uci_move(entry, payload)

    def _run_function_move(self, entry: BotEntry, payload: dict) -> dict:
        state = {
            "game": payload.get("game", "chess"),
            "fen": payload.get("fen", ""),
            "moves": payload.get("moves", []),
            "legal_moves": payload.get("legal_moves", []),
            "cells": payload.get("cells", []),
            "rows": payload.get("rows", 8),
            "cols": payload.get("cols", 8),
            "turn": payload.get("turn", "First"),
            "ply": payload.get("ply", 0),
        }
        worker = self._get_or_spawn_fn_worker(entry)
        try:
            data, elapsed_raw = worker.call(state, timeout_s=12.0)
        except Exception:
            with self._lock:
                if self._fn_workers.get(entry.id) is worker:
                    self._fn_workers.pop(entry.id, None)
                worker.close()
            raise

        elapsed_ms = round(elapsed_raw, 1)
        if not data.get("ok"):
            raise RuntimeError(data.get("error", "脚本执行失败"))

        io_log = [
            f">> choose_move(game={state['game']!r}, ply={state['ply']}, legal_moves={len(state['legal_moves'])})",
        ]
        prints = (data.get("prints") or "").strip()
        if prints:
            for ln in prints.splitlines()[:8]:
                io_log.append(f"print | {ln}")
        mv = data.get("move", "")
        thought = data.get("thought", "")
        sc = data.get("score", None)
        io_log.append(f"<< return move={mv!r}" + (f", score={sc}" if sc is not None else ""))
        if thought:
            io_log.append(f"<< thought: {thought}")

        return {
            "ok": True,
            "move": mv,
            "time_ms": elapsed_ms,
            "bot_name": entry.label,
            "protocol": "function",
            "thought": thought,
            "score": sc,
            "io_log": io_log,
            "stderr": "",
        }

    def _run_uci_move(self, entry: BotEntry, payload: dict) -> dict:
        game = str(payload.get("game", "chess"))
        start_fen = str(payload.get("start_fen", ""))
        fen = str(payload.get("fen", ""))
        moves = list(payload.get("moves") or [])
        legal_moves = list(payload.get("legal_moves") or [])
        depth = int(payload.get("depth") or 2)

        worker, hs_log = self._get_or_spawn_worker(entry, game)
        try:
            mv, elapsed_ms, io_log, thought = worker.request_move(
                start_fen=start_fen,
                fen=fen,
                moves=moves,
                legal_moves=legal_moves,
                depth=depth,
                timeout_s=10.0,
            )
        except Exception:
            # Drop unhealthy worker so next request respawns cleanly
            with self._lock:
                for k, w in list(self._workers.items()):
                    if w is worker:
                        self._workers.pop(k, None)
                        w.close()
            raise

        full_log = hs_log + io_log
        return {
            "ok": True,
            "move": mv,
            "time_ms": round(elapsed_ms, 1),
            "bot_name": worker.engine_name,
            "protocol": worker.protocol_cmd,
            "thought": thought or f"{worker.engine_name} 通过 {worker.protocol_cmd.upper()} 返回 bestmove {mv}",
            "score": None,
            "io_log": full_log,
            "stderr": "",
        }

    def cleanup(self) -> None:
        with self._lock:
            for w in self._workers.values():
                w.close()
            self._workers.clear()
            for fw in self._fn_workers.values():
                fw.close()
            self._fn_workers.clear()


def make_handler(registry: BotRegistry):
    class StudioRequestHandler(SimpleHTTPRequestHandler):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=str(WEB_DIR), **kwargs)

        def log_message(self, format: str, *args) -> None:
            # Keep terminal tidy while surfacing API errors
            if args and len(args) >= 2 and str(args[1]).startswith(("4", "5")):
                super().log_message(format, *args)

        def _send_json(self, payload: dict, status: int = 200) -> None:
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def _read_json_body(self) -> dict:
            length = int(self.headers.get("Content-Length") or 0)
            raw = self.rfile.read(length) if length > 0 else b"{}"
            return json.loads(raw.decode("utf-8"))

        def end_headers(self) -> None:
            self.send_header("Cache-Control", "no-store, no-cache, must-revalidate")
            self.send_header("Pragma", "no-cache")
            super().end_headers()

        def do_GET(self) -> None:
            parsed = urllib.parse.urlsplit(self.path)
            if parsed.path == "/api/health":
                self._send_json(
                    {
                        "ok": True,
                        "mode": "python-studio",
                        "python_version": sys.version.split()[0],
                        "builtin_bots": registry.list_builtins(),
                        "imported_bots": registry.list_imported(),
                    }
                )
                return

            if parsed.path == "/api/bots/source":
                qs = urllib.parse.parse_qs(parsed.query)
                bot_id = (qs.get("id") or [""])[0]
                data = registry.get_source(bot_id)
                if not data:
                    self._send_json({"ok": False, "error": "未找到该脚本"}, status=404)
                    return
                self._send_json({"ok": True, **data})
                return

            super().do_GET()

        def do_POST(self) -> None:
            parsed = urllib.parse.urlsplit(self.path)
            try:
                body = self._read_json_body()
            except Exception as exc:
                self._send_json({"ok": False, "error": f"无效 JSON 请求体: {exc}"}, status=400)
                return

            if parsed.path == "/api/bots/import":
                try:
                    builtin_id = body.get("builtin_id")
                    if builtin_id:
                        entry = registry.import_builtin(str(builtin_id))
                    else:
                        entry = registry.import_custom(
                            str(body.get("filename", "")),
                            str(body.get("code", "")),
                        )
                    self._send_json(
                        {
                            "ok": True,
                            "bot": entry.to_public_dict(),
                            "imported_bots": registry.list_imported(),
                        }
                    )
                except Exception as exc:
                    self._send_json({"ok": False, "error": str(exc)}, status=400)
                return

            if parsed.path == "/api/bots/remove":
                bot_id = str(body.get("bot_id", ""))
                registry.remove(bot_id)
                self._send_json(
                    {
                        "ok": True,
                        "imported_bots": registry.list_imported(),
                    }
                )
                return

            if parsed.path == "/api/bots/move":
                try:
                    res = registry.compute_move(body)
                    self._send_json(res)
                except Exception as exc:
                    self._send_json({"ok": False, "error": str(exc)}, status=400)
                return

            self._send_json({"ok": False, "error": "Not found"}, status=HTTPStatus.NOT_FOUND)

    return StudioRequestHandler


def main() -> None:
    parser = argparse.ArgumentParser(description="moon-board-ai Interactive Visual Python Bot Studio")
    parser.add_argument("--host", default="127.0.0.1", help="Bind host (default: 127.0.0.1)")
    parser.add_argument("--port", type=int, default=8080, help="Port number (default: 8080)")
    args = parser.parse_args()

    mimetypes.add_type("application/javascript", ".js")
    mimetypes.add_type("application/javascript", ".mjs")
    mimetypes.add_type("audio/mp4", ".m4a")

    registry = BotRegistry()
    server = ThreadingHTTPServer((args.host, args.port), make_handler(registry))
    print(f"moon-board-ai Visual Studio listening on http://{args.host}:{args.port}/", flush=True)
    print(f"  Static web root : {WEB_DIR}", flush=True)
    print(f"  Built-in bots   : {len(registry.list_builtins())} ready for 1-click import", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        registry.cleanup()


if __name__ == "__main__":
    main()
