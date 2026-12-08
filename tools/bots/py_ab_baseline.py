#!/usr/bin/env python3
"""
moon-board-ai | Pure-Python Alpha-Beta Chess Baseline (MIT License)

Compact (~190 lines) zero-dependency pure-Python Alpha-Beta Chess engine kept
strictly as an apples-to-apples performance & strength benchmark against our
compiled MoonBit engine (`search/alphabeta/` + `games/chess/`).
"""

from __future__ import annotations

import sys
from typing import List, Optional, Tuple

MAT = {"P": 100, "N": 320, "B": 330, "R": 500, "Q": 900, "K": 20000}
SQ_NAMES = tuple(chr(97 + (i & 7)) + str(8 - (i >> 3)) for i in range(64))
NAME_SQ = {n: i for i, n in enumerate(SQ_NAMES)}
N_OFF = ((-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1))
K_OFF = ((-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1))
B_DIR = ((-1, -1), (-1, 1), (1, -1), (1, 1))
R_DIR = ((-1, 0), (1, 0), (0, -1), (0, 1))


def parse_fen(fen: str) -> Tuple[List[str], bool]:
    parts = fen.split()
    board = [""] * 64
    r = c = 0
    for ch in parts[0]:
        if ch == "/":
            r += 1
            c = 0
        elif ch.isdigit():
            c += int(ch)
        else:
            board[r * 8 + c] = ch
            c += 1
    return board, (len(parts) < 2 or parts[1] == "w")


def attacked(b: List[str], sq: int, by_white: bool) -> bool:
    r, c = divmod(sq, 8)
    pr = r + (1 if by_white else -1)
    p = "P" if by_white else "p"
    if 0 <= pr < 8:
        if c > 0 and b[pr * 8 + c - 1] == p:
            return True
        if c < 7 and b[pr * 8 + c + 1] == p:
            return True
    kn = "N" if by_white else "n"
    for dr, dc in N_OFF:
        nr, nc = r + dr, c + dc
        if 0 <= nr < 8 and 0 <= nc < 8 and b[nr * 8 + nc] == kn:
            return True
    kg = "K" if by_white else "k"
    for dr, dc in K_OFF:
        nr, nc = r + dr, c + dc
        if 0 <= nr < 8 and 0 <= nc < 8 and b[nr * 8 + nc] == kg:
            return True
    rq = ("R", "Q") if by_white else ("r", "q")
    for dr, dc in R_DIR:
        nr, nc = r + dr, c + dc
        while 0 <= nr < 8 and 0 <= nc < 8:
            pc = b[nr * 8 + nc]
            if pc:
                if pc in rq:
                    return True
                break
            nr += dr
            nc += dc
    bq = ("B", "Q") if by_white else ("b", "q")
    for dr, dc in B_DIR:
        nr, nc = r + dr, c + dc
        while 0 <= nr < 8 and 0 <= nc < 8:
            pc = b[nr * 8 + nc]
            if pc:
                if pc in bq:
                    return True
                break
            nr += dr
            nc += dc
    return False


def legal_moves(b: List[str], wtm: bool) -> List[Tuple[int, int, str]]:
    out: List[Tuple[int, int, str]] = []
    king = "K" if wtm else "k"
    for sq, pc in enumerate(b):
        if not pc or pc.isupper() != wtm:
            continue
        r, c = divmod(sq, 8)
        k = pc.upper()
        cands: List[Tuple[int, int, str]] = []
        if k == "P":
            step = -1 if wtm else 1
            nr = r + step
            if 0 <= nr < 8:
                if not b[nr * 8 + c]:
                    if nr in (0, 7):
                        cands.append((sq, nr * 8 + c, "q"))
                    else:
                        cands.append((sq, nr * 8 + c, ""))
                        sr = 6 if wtm else 1
                        if r == sr and not b[(r + 2 * step) * 8 + c]:
                            cands.append((sq, (r + 2 * step) * 8 + c, ""))
                for dc in (-1, 1):
                    nc = c + dc
                    if 0 <= nc < 8:
                        t = b[nr * 8 + nc]
                        if t and t.isupper() != wtm:
                            cands.append((sq, nr * 8 + nc, "q" if nr in (0, 7) else ""))
        elif k == "N":
            for dr, dc in N_OFF:
                nr, nc = r + dr, c + dc
                if 0 <= nr < 8 and 0 <= nc < 8:
                    t = b[nr * 8 + nc]
                    if not t or t.isupper() != wtm:
                        cands.append((sq, nr * 8 + nc, ""))
        elif k == "K":
            for dr, dc in K_OFF:
                nr, nc = r + dr, c + dc
                if 0 <= nr < 8 and 0 <= nc < 8:
                    t = b[nr * 8 + nc]
                    if not t or t.isupper() != wtm:
                        cands.append((sq, nr * 8 + nc, ""))
        else:
            dirs = B_DIR if k == "B" else (R_DIR if k == "R" else B_DIR + R_DIR)
            for dr, dc in dirs:
                nr, nc = r + dr, c + dc
                while 0 <= nr < 8 and 0 <= nc < 8:
                    t = b[nr * 8 + nc]
                    if not t:
                        cands.append((sq, nr * 8 + nc, ""))
                    else:
                        if t.isupper() != wtm:
                            cands.append((sq, nr * 8 + nc, ""))
                        break
                    nr += dr
                    nc += dc
        for fr, to, pr in cands:
            sv = b[to]
            b[to] = (pr.upper() if wtm else pr) if pr else pc
            b[fr] = ""
            ksq = b.index(king) if king in b else -1
            if ksq >= 0 and not attacked(b, ksq, not wtm):
                out.append((fr, to, pr))
            b[fr] = pc
            b[to] = sv
    return out


def evaluate(b: List[str], wtm: bool) -> int:
    sc = 0
    for sq, pc in enumerate(b):
        if not pc:
            continue
        r, c = divmod(sq, 8)
        cd = 3 - c if c <= 3 else c - 4
        rd = 3 - r if r <= 3 else r - 4
        v = MAT[pc.upper()] + (6 - cd - rd) * 4
        sc += v if pc.isupper() else -v
    return (sc if wtm else -sc) + 10


class PyAlphaBeta:
    def __init__(self) -> None:
        self.nodes = 0

    def negamax(self, b: List[str], depth: int, alpha: int, beta: int, wtm: bool, ply: int) -> int:
        self.nodes += 1
        moves = legal_moves(b, wtm)
        if not moves:
            king = "K" if wtm else "k"
            ksq = b.index(king) if king in b else -1
            return (-100000 + ply) if (ksq >= 0 and attacked(b, ksq, not wtm)) else 0
        if depth <= 0:
            return evaluate(b, wtm)
        moves.sort(key=lambda m: (10000 + MAT.get(b[m[1]].upper(), 0) * 10 - MAT.get(b[m[0]].upper(), 0)) if b[m[1]] else 0, reverse=True)
        best = -10_000_000
        for fr, to, pr in moves:
            pc, sv = b[fr], b[to]
            b[to] = (pr.upper() if wtm else pr) if pr else pc
            b[fr] = ""
            sc = -self.negamax(b, depth - 1, -beta, -alpha, not wtm, ply + 1)
            b[fr], b[to] = pc, sv
            if sc > best:
                best = sc
            if sc > alpha:
                alpha = sc
            if alpha >= beta:
                break
        return best

    def search(self, fen: str, depth: int = 3) -> Tuple[str, int, int]:
        self.nodes = 0
        b, wtm = parse_fen(fen)
        moves = legal_moves(b, wtm)
        if not moves:
            return "0000", 0, self.nodes
        best_mv: Optional[Tuple[int, int, str]] = moves[0]
        best_sc = -10_000_000
        alpha, beta = -10_000_000, 10_000_000
        for fr, to, pr in moves:
            pc, sv = b[fr], b[to]
            b[to] = (pr.upper() if wtm else pr) if pr else pc
            b[fr] = ""
            sc = -self.negamax(b, depth - 1, -beta, -alpha, not wtm, 1)
            b[fr], b[to] = pc, sv
            if sc > best_sc:
                best_sc, best_mv = sc, (fr, to, pr)
            if sc > alpha:
                alpha = sc
        assert best_mv is not None
        return SQ_NAMES[best_mv[0]] + SQ_NAMES[best_mv[1]] + best_mv[2], best_sc, self.nodes


def _apply_uci(b: List[str], mv: str, wtm: bool) -> None:
    fr, to = NAME_SQ[mv[:2]], NAME_SQ[mv[2:4]]
    pc = b[fr]
    # Handle en-passant capture (diagonal pawn move onto empty square)
    if pc.upper() == "P" and (fr & 7) != (to & 7) and not b[to]:
        b[(fr & ~7) | (to & 7)] = ""
    b[to] = (mv[4].upper() if wtm else mv[4]) if len(mv) == 5 else pc
    b[fr] = ""
    if pc.upper() == "K" and abs((fr & 7) - (to & 7)) == 2:
        r = fr >> 3
        if (to & 7) == 6:
            b[r * 8 + 5], b[r * 8 + 7] = b[r * 8 + 7], ""
        else:
            b[r * 8 + 3], b[r * 8 + 0] = b[r * 8 + 0], ""


def main() -> None:
    eng = PyAlphaBeta()
    start_fen = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    cur_fen = start_fen
    for raw in sys.stdin:
        toks = raw.strip().split()
        if not toks:
            continue
        cmd = toks[0]
        if cmd == "uci":
            print("id name PyAlphaBeta-Baseline\nid author dingyinpc\nuciok", flush=True)
        elif cmd == "isready":
            print("readyok", flush=True)
        elif cmd == "position":
            idx = 1
            if idx < len(toks) and toks[idx] == "startpos":
                b, wtm = parse_fen(start_fen)
                idx += 1
            elif idx < len(toks) and toks[idx] == "fen":
                idx += 1
                fp = []
                while idx < len(toks) and toks[idx] != "moves":
                    fp.append(toks[idx])
                    idx += 1
                b, wtm = parse_fen(" ".join(fp))
            else:
                continue
            if idx < len(toks) and toks[idx] == "moves":
                for mv in toks[idx + 1 :]:
                    _apply_uci(b, mv, wtm)
                    wtm = not wtm
            # Re-encode minimal FEN for search()
            rows = []
            for r in range(8):
                empty = 0
                row = []
                for c in range(8):
                    pc = b[r * 8 + c]
                    if not pc:
                        empty += 1
                    else:
                        if empty:
                            row.append(str(empty))
                            empty = 0
                        row.append(pc)
                if empty:
                    row.append(str(empty))
                rows.append("".join(row))
            cur_fen = f"{'/'.join(rows)} {'w' if wtm else 'b'} - - 0 1"
        elif cmd == "go":
            d = 3
            if "depth" in toks:
                di = toks.index("depth")
                if di + 1 < len(toks) and toks[di + 1].isdigit():
                    d = min(4, int(toks[di + 1]))
            mv, sc, nodes = eng.search(cur_fen, depth=d)
            print(f"info depth {d} score cp {sc} nodes {nodes} pv {mv}\nbestmove {mv}", flush=True)
        elif cmd == "quit":
            break


if __name__ == "__main__":
    main()
