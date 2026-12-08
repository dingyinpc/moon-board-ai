#!/usr/bin/env python3
"""
moon-board-ai | MoonBit Neon 旗舰三棋引擎适配器 (MIT License)

核心棋规、位棋盘结构评估、开局库、PVS+Aspiration+LMR+History 搜索与五子棋 VCF 绝杀求解器
已全部迁移至纯 MoonBit 原生实现（`search/alphabeta/`、`games/chess/`、`games/xiangqi/`、`games/gomoku/`）。
本文件仅作为极薄的 Python 接入层（~105 行），同时兼容：
  - 浏览器工坊函数式接口：`choose_move(state: dict) -> dict`
  - 标准 UCI / UCCI 命令行接口（供 `bin/moon-duel.mjs` 直接调用）
"""

from __future__ import annotations

import atexit
import json
import re
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional

PROFILE = "neon"
ENGINE_NAME = "MoonBit-Neon-Flagship"
REPO_ROOT = Path(__file__).resolve().parent.parent.parent
ENGINE_JS = REPO_ROOT / "bin" / "moon-engine.mjs"

_WORKER: Optional[subprocess.Popen[str]] = None
_ICCS_RE = re.compile(r"\(([a-i][0-9][a-i][0-9])\)")


def _get_worker() -> subprocess.Popen[str]:
    global _WORKER
    if _WORKER is None or _WORKER.poll() is not None:
        _WORKER = subprocess.Popen(
            ["node", str(ENGINE_JS)],
            cwd=str(REPO_ROOT),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        atexit.register(_close_worker)
    return _WORKER


def _close_worker() -> None:
    global _WORKER
    if _WORKER is not None and _WORKER.poll() is None:
        try:
            if _WORKER.stdin:
                _WORKER.stdin.write('{"cmd":"quit"}\n')
                _WORKER.stdin.flush()
            _WORKER.wait(timeout=1.0)
        except Exception:
            _WORKER.kill()
    _WORKER = None


def _call_moonbit(payload: Dict[str, Any]) -> Dict[str, Any]:
    w = _get_worker()
    assert w.stdin is not None and w.stdout is not None
    w.stdin.write(json.dumps(payload, ensure_ascii=False) + "\n")
    w.stdin.flush()
    line = w.stdout.readline()
    if not line:
        err = w.stderr.read() if w.stderr else ""
        raise RuntimeError(f"MoonBit engine worker exited: {err.strip()}")
    return json.loads(line)


def _normalize_history(raw_hist: List[str]) -> List[str]:
    out: List[str] = []
    for item in raw_hist:
        m = _ICCS_RE.search(item)
        out.append(m.group(1) if m else item.strip())
    return out


def choose_move(state: dict) -> dict:
    """Web Studio entry point — delegates 100% of search & eval to compiled MoonBit."""
    game = str(state.get("game", "chess")).lower()
    if game == "gomoku" or game == "gomoku9":
        size = int(state.get("rows") or (9 if game == "gomoku9" else 15))
        res = _call_moonbit(
            {
                "cmd": "search",
                "game": "gomoku",
                "profile": PROFILE,
                "size": size,
                "cells": list(state.get("cells") or []),
                "turn": state.get("turn", "First"),
                "depth": 3,
                "max_nodes": 200000,
            }
        )
    else:
        res = _call_moonbit(
            {
                "cmd": "search",
                "game": game,
                "profile": PROFILE,
                "fen": str(state.get("fen") or ""),
                "history": _normalize_history(list(state.get("history") or [])),
                "apply_history": False,
                "depth": 4 if game == "chess" else 3,
                "max_nodes": 350000,
            }
        )
    return {
        "move": str(res.get("move", "")),
        "score": int(res.get("score", 0)),
        "thought": str(res.get("thought", "")),
    }


def _run_cli() -> None:
    """UCI / UCCI stdin-stdout loop backed directly by compiled MoonBit."""
    mode = "chess"
    pos_fen = ""
    pos_moves: List[str] = []
    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        toks = line.split()
        cmd = toks[0]
        if cmd == "uci":
            mode = "chess"
            print(f"id name {ENGINE_NAME}\nid author dingyinpc\nuciok", flush=True)
        elif cmd == "ucci":
            mode = "xiangqi"
            print(f"id name {ENGINE_NAME}-Xiangqi\nid author dingyinpc\nucciok", flush=True)
        elif cmd == "isready":
            print("readyok", flush=True)
        elif cmd in ("ucinewgame", "uccinewgame") or (cmd == "setoption" and "newgame" in toks):
            _call_moonbit({"cmd": "reset", "profile": PROFILE})
            pos_fen, pos_moves = "", []
        elif cmd == "position":
            pos_fen, pos_moves = "", []
            idx = 1
            if idx < len(toks) and toks[idx] == "startpos":
                idx += 1
            elif idx < len(toks) and toks[idx] == "fen":
                idx += 1
                fp = []
                while idx < len(toks) and toks[idx] != "moves":
                    fp.append(toks[idx])
                    idx += 1
                pos_fen = " ".join(fp)
            if idx < len(toks) and toks[idx] == "moves":
                pos_moves = toks[idx + 1 :]
        elif cmd == "go":
            depth = 4 if mode == "chess" else 3
            if "depth" in toks:
                di = toks.index("depth")
                if di + 1 < len(toks) and toks[di + 1].isdigit():
                    depth = int(toks[di + 1])
            res = _call_moonbit(
                {
                    "cmd": "search",
                    "game": mode,
                    "profile": PROFILE,
                    "fen": pos_fen,
                    "history": pos_moves,
                    "apply_history": True,
                    "depth": depth,
                    "max_nodes": 350000,
                }
            )
            mv = str(res.get("move") or "")
            sc = int(res.get("score") or 0)
            nd = int(res.get("nodes") or 1)
            dp = int(res.get("depth") or depth)
            pv = str(res.get("pv") or mv)
            if not mv:
                print("nobestmove" if mode == "xiangqi" else "bestmove 0000", flush=True)
            else:
                if mode == "xiangqi":
                    print(f"info depth {dp} score {sc} nodes {nd} pv {pv}\nbestmove {mv}", flush=True)
                else:
                    print(f"info depth {dp} score cp {sc} nodes {nd} pv {pv}\nbestmove {mv}", flush=True)
        elif cmd == "quit":
            if mode == "xiangqi":
                print("bye", flush=True)
            break
    _close_worker()


if __name__ == "__main__":
    _run_cli()
