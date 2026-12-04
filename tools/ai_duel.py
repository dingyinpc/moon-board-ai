#!/usr/bin/env python3
"""
moon-board-ai | Python AI-vs-AI Match Referee (Zero Third-Party Dependencies)

Pits any two external AI scripts/engines (Python vs Python, Python vs MoonBit UCI/UCCI,
or any standard UCI/UCCI engine) against each other under strict MoonBit rule adjudication.

Examples:
  # 1. Gemini 4 Neon Flagship Bot vs Python Greedy Demo Bot (International Chess, 4 games)
  python tools/ai_duel.py --game chess --bot-a "python tools/bots/gemini_4_neon_bot.py" --bot-b "python tools/bots/py_greedy_bot.py" --games 4

  # 2. MoonBit Alpha-Beta UCI Engine vs Gemini 4 Neon Flagship Bot (International Chess)
  python tools/ai_duel.py --game chess --bot-a "node bin/moon-uci.mjs" --bot-b "python tools/bots/gemini_4_neon_bot.py" --games 2 --depth 3

  # 3. MoonBit UCCI Engine vs Gemini 4 Neon Flagship Bot (Chinese Chess / Xiangqi)
  python tools/ai_duel.py --game xiangqi --bot-a "node bin/moon-ucci.mjs" --bot-b "python tools/bots/gemini_4_neon_bot.py" --games 2 --depth 3
"""

from __future__ import annotations

import argparse
import json
import math
import os
import queue
import shlex
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional, Tuple


REPO_ROOT = Path(__file__).resolve().parent.parent
REFEREE_JS = REPO_ROOT / "bin" / "moon-referee.mjs"


class MoonReferee:
    """Persistent subprocess wrapper around bin/moon-referee.mjs."""

    def __init__(self) -> None:
        if not REFEREE_JS.exists():
            raise FileNotFoundError(f"Missing referee script: {REFEREE_JS}")
        self.proc = subprocess.Popen(
            ["node", str(REFEREE_JS)],
            cwd=str(REPO_ROOT),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )

    def _call(self, payload: dict) -> dict:
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.proc.stdin.write(json.dumps(payload, ensure_ascii=False) + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        if not line:
            err = self.proc.stderr.read() if self.proc.stderr else ""
            raise RuntimeError(f"MoonBit referee exited unexpectedly: {err}")
        return json.loads(line)

    def new_game(self, game: str, fen: str = "") -> dict:
        res = self._call({"cmd": "new", "game": game, "fen": fen})
        if not res.get("ok"):
            raise ValueError(res.get("error", "Failed to initialize game"))
        return res

    def step(self, move: str) -> dict:
        return self._call({"cmd": "step", "move": move})

    def close(self) -> None:
        if self.proc.poll() is None:
            try:
                if self.proc.stdin:
                    self.proc.stdin.write('{"cmd":"quit"}\n')
                    self.proc.stdin.flush()
                self.proc.wait(timeout=2)
            except Exception:
                self.proc.kill()


class BotProcess:
    """Manages one external AI engine/script over stdin/stdout."""

    def __init__(self, name: str, cmd: str, protocol: str, force_legal_hint: bool) -> None:
        self.name = name
        self.cmd = cmd
        self.protocol = protocol  # "uci" or "ucci"
        self.force_legal_hint = force_legal_hint
        self.needs_legal_moves = force_legal_hint
        self._lines: "queue.Queue[Optional[str]]" = queue.Queue()
        argv = shlex.split(cmd, posix=(os.name != "nt"))
        self.proc = subprocess.Popen(
            argv,
            cwd=str(REPO_ROOT),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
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

    def send(self, line: str) -> None:
        if self.proc.poll() is not None or self.proc.stdin is None:
            raise RuntimeError(f"Bot '{self.name}' process terminated")
        self.proc.stdin.write(line + "\n")
        self.proc.stdin.flush()

    def read_until(self, target_tokens: Tuple[str, ...], timeout_s: float) -> List[str]:
        collected: List[str] = []
        deadline = time.monotonic() + timeout_s
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0:
                raise TimeoutError(f"Bot '{self.name}' timed out waiting for {target_tokens}")
            try:
                line = self._lines.get(timeout=rem)
            except queue.Empty:
                raise TimeoutError(f"Bot '{self.name}' timed out waiting for {target_tokens}")
            if line is None:
                err = self.proc.stderr.read() if self.proc.stderr else ""
                raise RuntimeError(f"Bot '{self.name}' closed stdout prematurely. stderr={err}")
            collected.append(line)
            stripped = line.strip()
            if stripped in target_tokens or any(stripped.startswith(t + " ") for t in target_tokens):
                return collected

    def handshake(self, timeout_s: float = 10.0) -> None:
        init_cmd = "ucci" if self.protocol == "ucci" else "uci"
        ok_tok = "ucciok" if self.protocol == "ucci" else "uciok"
        self.send(init_cmd)
        lines = self.read_until((ok_tok,), timeout_s)
        for line in lines:
            if "needslegalmoves" in line.lower():
                self.needs_legal_moves = True
        self.send("isready")
        self.read_until(("readyok",), timeout_s)

    def new_game(self) -> None:
        if self.protocol == "ucci":
            self.send("setoption newgame")
        else:
            self.send("ucinewgame")
        self.send("isready")
        self.read_until(("readyok",), 5.0)

    def choose_move(
        self,
        start_fen: str,
        moves: List[str],
        state: dict,
        depth: Optional[int],
        movetime_ms: Optional[int],
        timeout_s: float,
    ) -> Tuple[str, float]:
        if start_fen:
            pos_cmd = f"position fen {start_fen}"
        else:
            pos_cmd = "position startpos"
        if moves:
            pos_cmd += " moves " + " ".join(moves)
        self.send(pos_cmd)

        if self.needs_legal_moves:
            if state.get("fen"):
                self.send(f"fen {state['fen']}")
            legal = state.get("legal_moves", [])
            self.send("legalmoves " + " ".join(legal))

        if depth is not None:
            go_cmd = f"go depth {depth}"
        elif movetime_ms is not None:
            go_cmd = f"go movetime {movetime_ms}"
        else:
            go_cmd = "go depth 2"

        t0 = time.perf_counter()
        self.send(go_cmd)
        lines = self.read_until(("bestmove", "nobestmove"), timeout_s)
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        last = lines[-1].strip()
        if last == "nobestmove":
            return ("", elapsed_ms)
        parts = last.split()
        mv = parts[1] if len(parts) >= 2 else ""
        return (mv, elapsed_ms)

    def close(self) -> None:
        if self.proc.poll() is None:
            try:
                self.send("quit")
                self.proc.wait(timeout=2)
            except Exception:
                self.proc.kill()


@dataclass
class DuelStats:
    game: str
    bot_a_name: str
    bot_b_name: str
    a_wins: int = 0
    b_wins: int = 0
    draws: int = 0
    first_wins: int = 0
    second_wins: int = 0
    a_forfeits: int = 0
    b_forfeits: int = 0
    total_plies: int = 0
    a_time_ms: float = 0.0
    b_time_ms: float = 0.0
    a_moves: int = 0
    b_moves: int = 0
    game_logs: List[dict] = field(default_factory=list)

    @property
    def total_games(self) -> int:
        return self.a_wins + self.b_wins + self.draws

    @property
    def a_score_rate(self) -> float:
        if self.total_games == 0:
            return 0.5
        return (self.a_wins + 0.5 * self.draws) / self.total_games

    @property
    def elo_diff(self) -> int:
        s = self.a_score_rate
        if s >= 0.999:
            return 400
        if s <= 0.001:
            return -400
        return int(round(-400.0 * math.log10(1.0 / s - 1.0)))


def play_single_game(
    referee: MoonReferee,
    bot_a: BotProcess,
    bot_b: BotProcess,
    game_kind: str,
    start_fen: str,
    a_is_first: bool,
    depth: Optional[int],
    movetime_ms: Optional[int],
    max_plies: int,
    timeout_s: float,
    verbose: bool,
) -> dict:
    state = referee.new_game(game_kind, start_fen)
    bot_a.new_game()
    bot_b.new_game()
    moves: List[str] = []
    a_time = 0.0
    b_time = 0.0
    a_cnt = 0
    b_cnt = 0
    forfeit_side: Optional[str] = None
    reason = ""

    while state["outcome"] == "Ongoing" and len(moves) < max_plies:
        turn = state["turn"]  # "First" or "Second"
        is_a_turn = (turn == "First" and a_is_first) or (turn == "Second" and not a_is_first)
        mover = bot_a if is_a_turn else bot_b
        try:
            mv, dt_ms = mover.choose_move(start_fen, moves, state, depth, movetime_ms, timeout_s)
        except Exception as exc:
            forfeit_side = "A" if is_a_turn else "B"
            reason = f"{mover.name} error/timeout: {exc}"
            break

        if is_a_turn:
            a_time += dt_ms
            a_cnt += 1
        else:
            b_time += dt_ms
            b_cnt += 1

        if not mv or mv == "0000":
            forfeit_side = "A" if is_a_turn else "B"
            reason = f"{mover.name} returned empty/0000 move"
            break

        step_res = referee.step(mv)
        if not step_res.get("ok"):
            forfeit_side = "A" if is_a_turn else "B"
            reason = f"{mover.name} played illegal move '{mv}': {step_res.get('error')}"
            break

        moves.append(step_res["played"])
        state = step_res
        if verbose:
            print(f"  [{len(moves):03d}] {mover.name} -> {step_res['played']} ({dt_ms:.1f} ms)")

    outcome = state["outcome"]
    if forfeit_side == "A":
        winner = "B"
    elif forfeit_side == "B":
        winner = "A"
    elif outcome == "WinFirst":
        winner = "A" if a_is_first else "B"
        reason = "checkmate/win"
    elif outcome == "WinSecond":
        winner = "B" if a_is_first else "A"
        reason = "checkmate/win"
    else:
        winner = "Draw"
        reason = "draw" if outcome == "Draw" else f"max_plies({max_plies})"

    return {
        "a_is_first": a_is_first,
        "winner": winner,
        "reason": reason,
        "forfeit": forfeit_side,
        "plies": len(moves),
        "a_time_ms": a_time,
        "b_time_ms": b_time,
        "a_moves": a_cnt,
        "b_moves": b_cnt,
        "moves": moves,
    }


def run_duel(args: argparse.Namespace) -> DuelStats:
    protocol = "ucci" if args.game == "xiangqi" else "uci"
    referee = MoonReferee()
    bot_a = BotProcess(args.name_a, args.bot_a, protocol, args.bot_a_legal)
    bot_b = BotProcess(args.name_b, args.bot_b, protocol, args.bot_b_legal)
    stats = DuelStats(game=args.game, bot_a_name=args.name_a, bot_b_name=args.name_b)

    try:
        bot_a.handshake()
        bot_b.handshake()

        for g_idx in range(args.games):
            a_is_first = True if args.no_swap else (g_idx % 2 == 0)
            first_name = bot_a.name if a_is_first else bot_b.name
            second_name = bot_b.name if a_is_first else bot_a.name
            print(f"Game {g_idx + 1}/{args.games}: {first_name} (First) vs {second_name} (Second) ...")

            res = play_single_game(
                referee=referee,
                bot_a=bot_a,
                bot_b=bot_b,
                game_kind=args.game,
                start_fen=args.fen,
                a_is_first=a_is_first,
                depth=args.depth,
                movetime_ms=args.movetime,
                max_plies=args.max_plies,
                timeout_s=args.timeout,
                verbose=args.verbose,
            )
            stats.game_logs.append(res)
            stats.total_plies += res["plies"]
            stats.a_time_ms += res["a_time_ms"]
            stats.b_time_ms += res["b_time_ms"]
            stats.a_moves += res["a_moves"]
            stats.b_moves += res["b_moves"]

            if res["forfeit"] == "A":
                stats.a_forfeits += 1
            elif res["forfeit"] == "B":
                stats.b_forfeits += 1

            w = res["winner"]
            if w == "A":
                stats.a_wins += 1
                if a_is_first:
                    stats.first_wins += 1
                else:
                    stats.second_wins += 1
            elif w == "B":
                stats.b_wins += 1
                if not a_is_first:
                    stats.first_wins += 1
                else:
                    stats.second_wins += 1
            else:
                stats.draws += 1

            winner_label = bot_a.name if w == "A" else (bot_b.name if w == "B" else "Draw")
            print(f"  => Result: {winner_label} in {res['plies']} plies ({res['reason']})")
    finally:
        bot_a.close()
        bot_b.close()
        referee.close()

    return stats


def print_summary(stats: DuelStats) -> None:
    a_avg = stats.a_time_ms / stats.a_moves if stats.a_moves else 0.0
    b_avg = stats.b_time_ms / stats.b_moves if stats.b_moves else 0.0
    avg_plies = stats.total_plies / stats.total_games if stats.total_games else 0.0
    elo_str = f"+{stats.elo_diff}" if stats.elo_diff >= 0 else str(stats.elo_diff)

    print("\n=== moon-board-ai | External AI Duel Summary ===")
    print(f"Game         : {stats.game}")
    print(f"Matchup      : {stats.bot_a_name} vs {stats.bot_b_name}")
    print(f"Score (A-D-B): {stats.a_wins} - {stats.draws} - {stats.b_wins} ({stats.a_score_rate * 100:.1f}% for {stats.bot_a_name})")
    print(f"Est. Elo Δ   : {elo_str} ({stats.bot_a_name} minus {stats.bot_b_name})")
    print(f"First/Second : First won {stats.first_wins}, Second won {stats.second_wins}, Draws {stats.draws}")
    print(f"Avg Plies    : {avg_plies:.1f}")
    print(f"Avg Move Time: {stats.bot_a_name} = {a_avg:.1f} ms | {stats.bot_b_name} = {b_avg:.1f} ms")
    if stats.a_forfeits or stats.b_forfeits:
        print(f"Forfeits     : {stats.bot_a_name}={stats.a_forfeits}, {stats.bot_b_name}={stats.b_forfeits}")


def main() -> int:
    parser = argparse.ArgumentParser(description="moon-board-ai External AI-vs-AI Match Referee")
    parser.add_argument("--game", choices=["chess", "xiangqi", "gomoku", "gomoku9"], default="chess")
    parser.add_argument("--bot-a", required=True, help="Command to launch Bot A (e.g. 'python tools/bots/gemini_4_neon_bot.py')")
    parser.add_argument("--bot-b", required=True, help="Command to launch Bot B (e.g. 'python tools/bots/py_random_bot.py')")
    parser.add_argument("--name-a", default="Bot-A", help="Display name for Bot A")
    parser.add_argument("--name-b", default="Bot-B", help="Display name for Bot B")
    parser.add_argument("--games", type=int, default=2, help="Number of games to play")
    parser.add_argument("--no-swap", action="store_true", help="Keep Bot A always moving first")
    parser.add_argument("--fen", default="", help="Optional starting FEN / XiangqiFEN")
    parser.add_argument("--depth", type=int, default=2, help="Search depth passed to 'go depth N'")
    parser.add_argument("--movetime", type=int, default=None, help="If set, sends 'go movetime MS' instead of depth")
    parser.add_argument("--max-plies", type=int, default=100, help="Adjudicate draw after max plies")
    parser.add_argument("--timeout", type=float, default=15.0, help="Per-move timeout in seconds")
    parser.add_argument("--bot-a-legal", action="store_true", help="Force sending legalmoves list to Bot A")
    parser.add_argument("--bot-b-legal", action="store_true", help="Force sending legalmoves list to Bot B")
    parser.add_argument("--verbose", action="store_true", help="Print every move")
    parser.add_argument("--report-json", default="", help="Optional path to save detailed JSON report")
    args = parser.parse_args()

    if args.movetime is not None:
        args.depth = None

    stats = run_duel(args)
    print_summary(stats)

    if args.report_json:
        Path(args.report_json).write_text(
            json.dumps(
                {
                    "game": stats.game,
                    "bot_a": stats.bot_a_name,
                    "bot_b": stats.bot_b_name,
                    "a_wins": stats.a_wins,
                    "draws": stats.draws,
                    "b_wins": stats.b_wins,
                    "elo_diff": stats.elo_diff,
                    "games": stats.game_logs,
                },
                indent=2,
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
