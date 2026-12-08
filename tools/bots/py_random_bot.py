#!/usr/bin/env python3
"""
Minimal zero-dependency Python random bot for moon-board-ai's `bin/moon-duel.mjs` & `bin/moon-studio.mjs`.
Works on International Chess, Chinese Chess (Xiangqi), and Gomoku!
"""

import random
import sys


def main() -> None:
    rng = random.Random(202612)
    legal_moves = []

    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        parts = line.split()
        cmd = parts[0]

        if cmd == "uci":
            print("id name py-random-bot 0.1")
            print("id author dingyinpc")
            print("option name NeedsLegalMoves type check default true")
            print("uciok", flush=True)
        elif cmd == "ucci":
            print("id name py-random-bot 0.1")
            print("id author dingyinpc")
            print("option name NeedsLegalMoves type check default true")
            print("ucciok", flush=True)
        elif cmd == "isready":
            print("readyok", flush=True)
        elif cmd == "legalmoves":
            legal_moves = parts[1:]
        elif cmd == "go":
            if legal_moves:
                print(f"bestmove {rng.choice(legal_moves)}", flush=True)
            else:
                print("bestmove 0000", flush=True)
        elif cmd == "quit":
            break


if __name__ == "__main__":
    main()
