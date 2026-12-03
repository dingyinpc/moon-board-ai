#!/usr/bin/env python3
"""
Zero-dependency Python 1-ply tactical Greedy bot for moon-board-ai's `tools/ai_duel.py`.
Demonstrates how a pure-stdlib Python AI script can parse FEN + legalmoves and defeat
random baselines in Chess, Xiangqi, and Gomoku.
"""

import random
import sys
from typing import Dict, List, Tuple


CHESS_VALUES = {"p": 100, "n": 320, "b": 330, "r": 500, "q": 900, "k": 20000}
XIANGQI_VALUES = {"p": 100, "a": 120, "b": 120, "e": 120, "n": 400, "h": 400, "c": 450, "r": 900, "k": 20000}


def parse_fen_board(fen: str) -> Tuple[Dict[str, str], int, int]:
    """Parses FEN/XiangqiFEN placement into { 'e2': 'P', ... } plus (files, ranks)."""
    board: Dict[str, str] = {}
    if not fen:
        return board, 0, 0
    rows = fen.split()[0].split("/")
    num_ranks = len(rows)
    num_files = 9 if num_ranks == 10 else 8
    for r_idx, row_str in enumerate(rows):
        rank_num = num_ranks - 1 - r_idx if num_ranks == 10 else num_ranks - r_idx
        file_idx = 0
        for ch in row_str:
            if ch.isdigit():
                file_idx += int(ch)
            else:
                sq = chr(ord("a") + file_idx) + str(rank_num)
                board[sq] = ch
                file_idx += 1
    return board, num_files, num_ranks


def score_move(mv: str, board: Dict[str, str], num_files: int, num_ranks: int) -> int:
    if num_files == 0 or len(mv) < 4:
        # Gomoku coordinate like "h8" -> prefer center
        if len(mv) >= 2 and mv[0].isalpha() and mv[1:].isdigit():
            c = ord(mv[0].lower()) - ord("a")
            r = int(mv[1:]) - 1
            return 100 - abs(c - 4) - abs(r - 4)
        return 0

    from_sq = mv[:2]
    to_sq = mv[2:4]
    promo = mv[4] if len(mv) >= 5 else ""
    values = XIANGQI_VALUES if num_ranks == 10 else CHESS_VALUES

    score = 0
    victim = board.get(to_sq)
    attacker = board.get(from_sq)
    if victim:
        v_val = values.get(victim.lower(), 100)
        a_val = values.get(attacker.lower(), 100) if attacker else 100
        # MVV-LVA capture preference
        score += 10000 + v_val * 10 - a_val
    if promo:
        score += 8000 + values.get(promo.lower(), 0)

    # Center advancement bonus
    to_file = ord(to_sq[0]) - ord("a")
    center_file = (num_files - 1) / 2.0
    score += int(20 - abs(to_file - center_file) * 4)
    return score


def main() -> None:
    rng = random.Random(42)
    current_fen = ""
    legal_moves: List[str] = []

    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        parts = line.split()
        cmd = parts[0]

        if cmd == "uci":
            print("id name py-greedy-bot 0.1")
            print("id author dingyinpc")
            print("option name NeedsLegalMoves type check default true")
            print("uciok", flush=True)
        elif cmd == "ucci":
            print("id name py-greedy-bot 0.1")
            print("id author dingyinpc")
            print("option name NeedsLegalMoves type check default true")
            print("ucciok", flush=True)
        elif cmd == "isready":
            print("readyok", flush=True)
        elif cmd == "fen":
            current_fen = line[4:].strip()
        elif cmd == "legalmoves":
            legal_moves = parts[1:]
        elif cmd == "go":
            if not legal_moves:
                print("bestmove 0000", flush=True)
                continue
            board, nf, nr = parse_fen_board(current_fen)
            best_score = None
            best_moves: List[str] = []
            for mv in legal_moves:
                sc = score_move(mv, board, nf, nr)
                if best_score is None or sc > best_score:
                    best_score = sc
                    best_moves = [mv]
                elif sc == best_score:
                    best_moves.append(mv)
            print(f"bestmove {rng.choice(best_moves)}", flush=True)
        elif cmd == "quit":
            break


if __name__ == "__main__":
    main()
