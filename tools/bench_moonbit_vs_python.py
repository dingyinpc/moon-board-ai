#!/usr/bin/env python3
"""
moon-board-ai | Reproducible MoonBit vs Pure-Python Speed & NPS Benchmark

Measures wall-clock latency & nodes-per-second (NPS) on identical Chess positions
at depth 3 and depth 4 comparing:
  1. Compiled MoonBit Engine (`node bin/moon-uci.mjs`, PVS+Aspiration+LMR+History + bitboards)
  2. Pure-Python Alpha-Beta Baseline (`tools/bots/py_ab_baseline.py`)

Usage:
  python tools/bench_moonbit_vs_python.py
"""

from __future__ import annotations

import re
import subprocess
import sys
import time
from pathlib import Path
from typing import List, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent

POSITIONS: List[Tuple[str, str, int]] = [
    (
        "Sicilian Defense (d=3)",
        "r1bqkbnr/pp1ppppp/2n5/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3",
        3,
    ),
    (
        "Queen's Gambit Middlegame (d=3)",
        "r1bqk2r/pp2bppp/2n1pn2/2pp4/3P4/2NBPN2/PPP2PPP/R1BQK2R w KQkq - 2 7",
        3,
    ),
    (
        "Tactical Mate-in-2 (d=4)",
        "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1",
        4,
    ),
]


def run_uci_bench(cmd: List[str], positions: List[Tuple[str, str, int]]) -> List[Tuple[str, int, float]]:
    proc = subprocess.Popen(
        cmd,
        cwd=str(REPO_ROOT),
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        bufsize=1,
    )
    assert proc.stdin is not None and proc.stdout is not None
    proc.stdin.write("uci\nisready\n")
    proc.stdin.flush()
    while True:
        ln = proc.stdout.readline().strip()
        if ln == "readyok":
            break

    results: List[Tuple[str, int, float]] = []
    nodes_re = re.compile(r"\bnodes\s+(\d+)")
    for _, fen, depth in positions:
        proc.stdin.write("ucinewgame\nisready\n")
        proc.stdin.flush()
        while proc.stdout.readline().strip() != "readyok":
            pass
        t0 = time.perf_counter()
        proc.stdin.write(f"position fen {fen}\ngo depth {depth}\n")
        proc.stdin.flush()
        nodes = 0
        best = ""
        while True:
            ln = proc.stdout.readline().strip()
            m = nodes_re.search(ln)
            if m:
                nodes = int(m.group(1))
            if ln.startswith("bestmove "):
                best = ln.split()[1]
                break
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        results.append((best, nodes, elapsed_ms))

    proc.stdin.write("quit\n")
    proc.stdin.flush()
    proc.wait(timeout=5)
    return results


def main() -> int:
    mb_res = run_uci_bench(["node", "bin/moon-uci.mjs"], POSITIONS)
    py_res = run_uci_bench([sys.executable, "tools/bots/py_ab_baseline.py"], POSITIONS)

    print("=== moon-board-ai | Compiled MoonBit (PVS+LMR+Bitboard) vs Pure Python Benchmark ===\n")
    print("| Position | MoonBit Time | MoonBit Nodes | Python Time | Python Nodes | Speedup |")
    print("| :--- | ---: | ---: | ---: | ---: | ---: |")
    mb_total = 0.0
    py_total = 0.0
    for (name, _, _), (m_mv, m_n, m_ms), (p_mv, p_n, p_ms) in zip(POSITIONS, mb_res, py_res):
        mb_total += m_ms
        py_total += p_ms
        speedup = p_ms / m_ms if m_ms > 0 else 0.0
        print(
            f"| {name} | {m_ms:.1f} ms (`{m_mv}`) | {m_n} | {p_ms:.1f} ms (`{p_mv}`) | {p_n} | **{speedup:.1f}x** |"
        )
    overall = py_total / mb_total if mb_total > 0 else 0.0
    print(f"\nTotal time: MoonBit = {mb_total:.1f} ms vs Pure Python = {py_total:.1f} ms -> **{overall:.1f}x faster**")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
