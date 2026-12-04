#!/usr/bin/env python3
"""
moon-board-ai | Gemini 4 Neon 旗舰三棋博弈引擎 (MIT License)

由 Gemini 4 Neon 独立设计的零第三方依赖纯 Python 高强度棋类 AI 引擎，支持：
  1. 国际象棋 (Chess)：
     - 完整规则生成（含易位、吃过路兵、升变、将军合法性校验）
     - 开局定式库 + 迭代加深 Negamax Alpha-Beta + 静态搜索 (Quiescence Search)
     - 置换表 (TT) + MVV-LVA 吃子排序 + Killer 杀手启发 + 空着裁剪 (Null-Move Pruning)
     - 中残局平滑插值位置表 (Tapered PST) + 双象加分 + 通路兵 + 开放线车 + 王翼兵盾 + 避免长将/重复
  2. 中国象棋 (Xiangqi)：
     - 完整 9×10 规则（含蹩马腿、塞象眼、炮架、九宫、过河兵与将帅照面检测）
     - 经典开局库（中炮、屏风马、飞相、仙人指路）+ 迭代加深 Alpha-Beta + 静态吃子搜索 + 置换表
     - 9×10 子力位置表 + 过河兵激增评估 + 肋道车与中炮牵制加分
  3. 五子棋 (Gomoku)：
     - 瞬时战术反射（必胜连五 / 急防冲四活四 / 冲四活三与双活三绝杀识别）
     - 局部邻域候选剪枝 + 四方向精确棋型评估 + 迭代加深 Alpha-Beta 攻防博弈搜索

接口兼容：
  - 函数式接口 `choose_move(state: dict) -> dict`（拖入或一键导入浏览器工坊，实时展示思考主变与评分）
  - 标准 UCI / UCCI 协议 CLI（可直接用于 `tools/ai_duel.py` 跨模型/跨引擎对抗赛）
"""

from __future__ import annotations

import random
import sys
import time
from typing import Dict, List, Optional, Tuple

INF = 10_000_000
MATE_SCORE = 1_000_000
MATE_THRESHOLD = 900_000

# Default per-move thinking budget (seconds) for responsive live visual play
DEFAULT_TIME_BUDGET = 0.95

# TT bound flags
TT_EXACT = 0
TT_LOWER = 1
TT_UPPER = 2


class SearchTimeout(Exception):
  """Raised internally when iterative deepening exceeds time budget."""


# ==============================================================================
# 1. INTERNATIONAL CHESS ENGINE
# ==============================================================================

CHESS_MAT = {"P": 100, "N": 320, "B": 335, "R": 500, "Q": 920, "K": 20000}
CHESS_PHASE_W = {"P": 0, "N": 1, "B": 1, "R": 2, "Q": 4, "K": 0}

# Piece-square tables from White's perspective (index 0 = a8, index 63 = h1)
PST_P_MG = (
  0,0,0,0,0,0,0,0,75,85,85,95,95,85,85,75,25,30,35,45,45,35,30,25,8,10,16,28,28,16,10,8,2,4,10,24,24,10,
  4,2,4,-2,-4,4,4,-4,-2,4,6,10,10,-20,-20,10,10,6,0,0,0,0,0,0,0,0,
)
PST_P_EG = (
  0,0,0,0,0,0,0,0,130,130,130,135,135,130,130,130,75,75,75,80,80,75,75,75,40,40,42,45,45,42,40,40,20,20,
  22,24,24,22,20,20,8,8,8,10,10,8,8,8,4,4,4,4,4,4,4,4,0,0,0,0,0,0,0,0,
)
PST_N = (
  -45,-35,-25,-25,-25,-25,-35,-45,-35,-15,0,6,6,0,-15,-35,-25,5,16,20,20,16,5,-25,-25,6,18,26,26,18,6,
  -25,-25,5,18,26,26,18,5,-25,-25,6,14,20,20,14,6,-25,-35,-18,0,6,6,0,-18,-35,-45,-35,-25,-25,-25,-25,
  -35,-45,
)
PST_B = (
  -20,-10,-10,-10,-10,-10,-10,-20,-10,4,0,0,0,0,4,-10,-10,6,10,14,14,10,6,-10,-10,8,12,16,16,12,8,-10,
  -10,4,14,16,16,14,4,-10,-10,10,12,12,12,12,10,-10,-10,10,4,4,4,4,10,-10,-20,-10,-12,-10,-10,-12,-10,
  -20,
)
PST_R = (
  4,6,8,12,12,8,6,4,16,22,24,26,26,24,22,16,-4,0,2,4,4,2,0,-4,-4,0,2,4,4,2,0,-4,-4,0,2,4,4,2,0,-4,-4,0,
  2,4,4,2,0,-4,-4,0,2,6,6,2,0,-4,0,0,6,12,12,6,0,0,
)
PST_Q = (
  -20,-10,-10,-5,-5,-10,-10,-20,-10,0,4,2,2,4,0,-10,-10,4,6,6,6,6,4,-10,-5,2,6,8,8,6,2,-5,0,2,6,8,8,6,2,
  -5,-10,4,6,6,6,6,4,-10,-10,0,4,2,2,0,0,-10,-20,-10,-10,-5,-5,-10,-10,-20,
)
PST_K_MG = (
  -35,-45,-45,-55,-55,-45,-45,-35,-35,-45,-45,-55,-55,-45,-45,-35,-35,-45,-45,-55,-55,-45,-45,-35,-35,
  -45,-45,-55,-55,-45,-45,-35,-25,-35,-35,-45,-45,-35,-35,-25,-15,-25,-25,-25,-25,-25,-25,-15,16,18,0,
  -4,-4,0,18,16,22,34,12,0,0,10,34,22,
)
PST_K_EG = (
  -45,-30,-20,-15,-15,-20,-30,-45,-25,-10,0,6,6,0,-10,-25,-20,0,16,22,22,16,0,-20,-15,6,22,30,30,22,6,
  -15,-15,6,22,30,30,22,6,-15,-20,0,16,22,22,16,0,-20,-25,-10,0,6,6,0,-10,-25,-45,-30,-20,-15,-15,-20,
  -30,-45,
)

# Precompute mirrored Black PSTs (flip rank: row -> 7 - row)
def _mirror_64(tbl: Tuple[int, ...]) -> Tuple[int, ...]:
  out = [0] * 64
  for r in range(8):
    for c in range(8):
      out[(7 - r) * 8 + c] = tbl[r * 8 + c]
  return tuple(out)


CHESS_PST_MG = {
  "P": PST_P_MG, "N": PST_N, "B": PST_B, "R": PST_R, "Q": PST_Q, "K": PST_K_MG,
  "p": _mirror_64(PST_P_MG), "n": _mirror_64(PST_N), "b": _mirror_64(PST_B),
  "r": _mirror_64(PST_R), "q": _mirror_64(PST_Q), "k": _mirror_64(PST_K_MG),
}
CHESS_PST_EG = {
  "P": PST_P_EG, "N": PST_N, "B": PST_B, "R": PST_R, "Q": PST_Q, "K": PST_K_EG,
  "p": _mirror_64(PST_P_EG), "n": _mirror_64(PST_N), "b": _mirror_64(PST_B),
  "r": _mirror_64(PST_R), "q": _mirror_64(PST_Q), "k": _mirror_64(PST_K_EG),
}

# Verified classical Grandmaster Chess opening book (move-prefix -> weighted responses)
CHESS_BOOK: Dict[Tuple[str, ...], List[Tuple[str, str]]] = {
  (): [("e2e4", "王兵开局 · 抢占中心"), ("d2d4", "后兵开局 · 稳健控场"), ("g1f3", "雷蒂开局 · 灵活出马")],
  ("e2e4",): [("c7c5", "西西里防御 · 反击中心"), ("e7e5", "开放性对称中心"), ("e7e6", "法兰西防御"), ("c7c6", "卡罗-康防御")],
  ("d2d4",): [("d7d5", "对称后兵中心"), ("g8f6", "印度防御 · 灵活控制 e4")],
  ("g1f3",): [("d7d5", "占据中心"), ("g8f6", "对称发展")],
  ("c2c4",): [("e7e5", "反西西里中心"), ("g8f6", "控制中心")],
  ("e2e4", "e7e5"): [("g1f3", "王马出击威胁 e5")],
  ("e2e4", "e7e5", "g1f3"): [("b8c6", "护兵发展")],
  ("e2e4", "e7e5", "g1f3", "b8c6"): [("f1b5", "西班牙开局 (Ruy Lopez)"), ("f1c4", "意大利开局")],
  ("e2e4", "e7e5", "g1f3", "b8c6", "f1b5"): [("a7a6", "墨菲防御"), ("g8f6", "柏林防御")],
  ("e2e4", "e7e5", "g1f3", "b8c6", "f1c4"): [("f8c5", "意大利静局"), ("g8f6", "双马防御")],
  ("e2e4", "c7c5"): [("g1f3", "开放西西里准备 d4")],
  ("e2e4", "c7c5", "g1f3"): [("d7d6", "纳道尔夫/龙式架构"), ("b8c6", "古典西西里"), ("e7e6", "保尔森/谢维宁根")],
  ("e2e4", "c7c5", "g1f3", "d7d6"): [("d2d4", "开放西西里突破中心")],
  ("e2e4", "c7c5", "g1f3", "b8c6"): [("d2d4", "开放西西里突破中心")],
  ("e2e4", "e7e6"): [("d2d4", "建立双兵中心")],
  ("e2e4", "c7c6"): [("d2d4", "建立双兵中心")],
  ("d2d4", "d7d5"): [("c2c4", "后翼弃兵 (Queen's Gambit)")],
  ("d2d4", "d7d5", "c2c4"): [("e7e6", "拒后翼弃兵 (QGD)"), ("c7c6", "斯拉夫防御")],
  ("d2d4", "g8f6"): [("c2c4", "扩展后翼空间")],
  ("d2d4", "g8f6", "c2c4"): [("e7e6", "尼姆佐/后翼印度"), ("g7g6", "王翼印度防御")],
}

KNIGHT_OFFSETS = ((-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1))
KING_OFFSETS = ((-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1))
BISHOP_DIRS = ((-1, -1), (-1, 1), (1, -1), (1, 1))
ROOK_DIRS = ((-1, 0), (1, 0), (0, -1), (0, 1))
QUEEN_DIRS = BISHOP_DIRS + ROOK_DIRS

SQ_NAMES_64 = tuple(chr(97 + (i & 7)) + str(8 - (i >> 3)) for i in range(64))
NAME_TO_SQ_64 = {name: i for i, name in enumerate(SQ_NAMES_64)}

# Precomputed neighbor tables for zero-overhead chess move generation
KNIGHT_TABLE = tuple(
  tuple((r + dr) * 8 + (c + dc) for dr, dc in KNIGHT_OFFSETS if 0 <= r + dr < 8 and 0 <= c + dc < 8)
  for r in range(8) for c in range(8)
)
KING_TABLE = tuple(
  tuple((r + dr) * 8 + (c + dc) for dr, dc in KING_OFFSETS if 0 <= r + dr < 8 and 0 <= c + dc < 8)
  for r in range(8) for c in range(8)
)


def _ray_table(dirs: Tuple[Tuple[int, int], ...]) -> Tuple[Tuple[Tuple[int, ...], ...], ...]:
  res = []
  for sq in range(64):
    r0, c0 = divmod(sq, 8)
    rays = []
    for dr, dc in dirs:
      ray = []
      r, c = r0 + dr, c0 + dc
      while 0 <= r < 8 and 0 <= c < 8:
        ray.append(r * 8 + c)
        r += dr
        c += dc
      if ray:
        rays.append(tuple(ray))
    res.append(tuple(rays))
  return tuple(res)


ROOK_RAYS = _ray_table(ROOK_DIRS)
BISHOP_RAYS = _ray_table(BISHOP_DIRS)
QUEEN_RAYS = _ray_table(QUEEN_DIRS)


class ChessEngine:
  """High-strength pure-Python Chess engine with TT, Quiescence, NMP & Tapered PST."""

  def __init__(self) -> None:
    self.tt: Dict[Tuple, Tuple[int, int, int, Optional[Tuple[int, int, str]]]] = {}
    self.killers: Dict[int, List[Tuple[int, int, str]]] = {}
    self.nodes = 0
    self.qnodes = 0
    self.deadline = 0.0
    self.check_counter = 0

  def parse_state(self, state: dict) -> Tuple[List[str], bool, int, int]:
    """Returns (board[64], white_to_move, castling_mask, ep_sq)."""
    fen = (state.get("fen") or "").strip()
    if fen:
      parts = fen.split()
      rows = parts[0].split("/")
      board = [""] * 64
      idx = 0
      for row in rows:
        for ch in row:
          if ch.isdigit():
            idx += int(ch)
          else:
            board[idx] = ch
            idx += 1
      wtm = (parts[1] == "w") if len(parts) > 1 else (state.get("turn") == "First")
      castle_str = parts[2] if len(parts) > 2 else "-"
      cmask = 0
      if "K" in castle_str:
        cmask |= 1
      if "Q" in castle_str:
        cmask |= 2
      if "k" in castle_str:
        cmask |= 4
      if "q" in castle_str:
        cmask |= 8
      ep_str = parts[3] if len(parts) > 3 else "-"
      ep_sq = NAME_TO_SQ_64.get(ep_str, -1)
      return board, wtm, cmask, ep_sq

    cells = list(state.get("cells") or [""] * 64)
    wtm = state.get("turn", "First") == "First"
    return cells, wtm, 0, -1

  @staticmethod
  def is_attacked(board: List[str], sq: int, by_white: bool) -> bool:
    r, c = divmod(sq, 8)
    # Pawn attacks
    if by_white:
      if r < 7:
        if c > 0 and board[(r + 1) * 8 + c - 1] == "P":
          return True
        if c < 7 and board[(r + 1) * 8 + c + 1] == "P":
          return True
      wn, wk, wr, wb, wq = "N", "K", "R", "B", "Q"
    else:
      if r > 0:
        if c > 0 and board[(r - 1) * 8 + c - 1] == "p":
          return True
        if c < 7 and board[(r - 1) * 8 + c + 1] == "p":
          return True
      wn, wk, wr, wb, wq = "n", "k", "r", "b", "q"

    for nsq in KNIGHT_TABLE[sq]:
      if board[nsq] == wn:
        return True
    for ksq in KING_TABLE[sq]:
      if board[ksq] == wk:
        return True
    for ray in ROOK_RAYS[sq]:
      for t in ray:
        p = board[t]
        if p:
          if p == wr or p == wq:
            return True
          break
    for ray in BISHOP_RAYS[sq]:
      for t in ray:
        p = board[t]
        if p:
          if p == wb or p == wq:
            return True
          break
    return False

  @staticmethod
  def find_king(board: List[str], white: bool) -> int:
    k = "K" if white else "k"
    try:
      return board.index(k)
    except ValueError:
      return -1

  def generate_moves(
    self, board: List[str], wtm: bool, cmask: int, ep_sq: int, captures_only: bool = False
  ) -> List[Tuple[int, int, str]]:
    moves: List[Tuple[int, int, str]] = []
    for sq, p in enumerate(board):
      if not p:
        continue
      is_w = p.isupper()
      if is_w != wtm:
        continue
      kind = p.upper()
      r, c = divmod(sq, 8)

      if kind == "P":
        step = -8 if wtm else 8
        start_r = 6 if wtm else 1
        promo_r = 0 if wtm else 7
        fwd = sq + step
        if 0 <= fwd < 64 and not board[fwd]:
          if (fwd >> 3) == promo_r:
            moves.append((sq, fwd, "q"))
            if not captures_only:
              moves.append((sq, fwd, "n"))
          elif not captures_only:
            moves.append((sq, fwd, ""))
            if r == start_r:
              fwd2 = fwd + step
              if not board[fwd2]:
                moves.append((sq, fwd2, ""))
        for dc in (-1, 1):
          nc = c + dc
          if 0 <= nc < 8:
            cap = fwd + dc
            if 0 <= cap < 64:
              tp = board[cap]
              if tp and (tp.isupper() != wtm):
                if (cap >> 3) == promo_r:
                  moves.append((sq, cap, "q"))
                  moves.append((sq, cap, "n"))
                else:
                  moves.append((sq, cap, ""))
              elif cap == ep_sq:
                moves.append((sq, cap, ""))
      elif kind == "N":
        for t in KNIGHT_TABLE[sq]:
          tp = board[t]
          if not tp:
            if not captures_only:
              moves.append((sq, t, ""))
          elif tp.isupper() != wtm:
            moves.append((sq, t, ""))
      elif kind == "K":
        for t in KING_TABLE[sq]:
          tp = board[t]
          if not tp:
            if not captures_only:
              moves.append((sq, t, ""))
          elif tp.isupper() != wtm:
            moves.append((sq, t, ""))
        if not captures_only:
          if wtm and sq == 60:
            if (cmask & 1) and not board[61] and not board[62] and board[63] == "R":
              if (
                not self.is_attacked(board, 60, False)
                and not self.is_attacked(board, 61, False)
                and not self.is_attacked(board, 62, False)
              ):
                moves.append((60, 62, ""))
            if (
              (cmask & 2)
              and not board[59]
              and not board[58]
              and not board[57]
              and board[56] == "R"
            ):
              if (
                not self.is_attacked(board, 60, False)
                and not self.is_attacked(board, 59, False)
                and not self.is_attacked(board, 58, False)
              ):
                moves.append((60, 58, ""))
          elif (not wtm) and sq == 4:
            if (cmask & 4) and not board[5] and not board[6] and board[7] == "r":
              if (
                not self.is_attacked(board, 4, True)
                and not self.is_attacked(board, 5, True)
                and not self.is_attacked(board, 6, True)
              ):
                moves.append((4, 6, ""))
            if (
              (cmask & 8)
              and not board[3]
              and not board[2]
              and not board[1]
              and board[0] == "r"
            ):
              if (
                not self.is_attacked(board, 4, True)
                and not self.is_attacked(board, 3, True)
                and not self.is_attacked(board, 2, True)
              ):
                moves.append((4, 2, ""))
      else:
        rays = ROOK_RAYS[sq] if kind == "R" else (BISHOP_RAYS[sq] if kind == "B" else QUEEN_RAYS[sq])
        for ray in rays:
          for t in ray:
            tp = board[t]
            if not tp:
              if not captures_only:
                moves.append((sq, t, ""))
            else:
              if tp.isupper() != wtm:
                moves.append((sq, t, ""))
              break
    return moves

  @staticmethod
  def make_move(
    board: List[str], mv: Tuple[int, int, str], wtm: bool, cmask: int, ep_sq: int
  ) -> Tuple[str, int, int, int, str]:
    """Applies move in-place; returns undo info."""
    fr, to, promo = mv
    piece = board[fr]
    captured = board[to]
    ep_cap_sq = -1
    ep_cap_piece = ""

    # En passant capture
    if piece.upper() == "P" and to == ep_sq and not captured:
      ep_cap_sq = to + 8 if wtm else to - 8
      ep_cap_piece = board[ep_cap_sq]
      board[ep_cap_sq] = ""

    board[fr] = ""
    if promo:
      board[to] = promo.upper() if wtm else promo.lower()
    else:
      board[to] = piece

    # Castling rook movement
    if piece == "K" and fr == 60:
      if to == 62:
        board[63] = ""
        board[61] = "R"
      elif to == 58:
        board[56] = ""
        board[59] = "R"
    elif piece == "k" and fr == 4:
      if to == 6:
        board[7] = ""
        board[5] = "r"
      elif to == 2:
        board[0] = ""
        board[3] = "r"

    new_cmask = cmask
    if fr == 60 or to == 60:
      new_cmask &= ~3
    if fr == 4 or to == 4:
      new_cmask &= ~12
    if fr == 63 or to == 63:
      new_cmask &= ~1
    if fr == 56 or to == 56:
      new_cmask &= ~2
    if fr == 7 or to == 7:
      new_cmask &= ~4
    if fr == 0 or to == 0:
      new_cmask &= ~8

    new_ep = -1
    if piece == "P" and fr - to == 16:
      new_ep = fr - 8
    elif piece == "p" and to - fr == 16:
      new_ep = fr + 8

    return captured, new_cmask, new_ep, ep_cap_sq, ep_cap_piece

  @staticmethod
  def unmake_move(
    board: List[str],
    mv: Tuple[int, int, str],
    wtm: bool,
    captured: str,
    ep_cap_sq: int,
    ep_cap_piece: str,
  ) -> None:
    fr, to, promo = mv
    piece = ("P" if wtm else "p") if promo else board[to]
    board[fr] = piece
    board[to] = captured
    if ep_cap_sq >= 0:
      board[ep_cap_sq] = ep_cap_piece
    if piece == "K" and fr == 60:
      if to == 62:
        board[61] = ""
        board[63] = "R"
      elif to == 58:
        board[59] = ""
        board[56] = "R"
    elif piece == "k" and fr == 4:
      if to == 6:
        board[5] = ""
        board[7] = "r"
      elif to == 2:
        board[3] = ""
        board[0] = "r"

  def evaluate(self, board: List[str], wtm: bool) -> int:
    mg = 0
    eg = 0
    phase = 0
    wb = bb = 0
    w_pawns_file = [0] * 8
    b_pawns_file = [0] * 8
    w_pawns: List[int] = []
    b_pawns: List[int] = []
    w_rooks: List[int] = []
    b_rooks: List[int] = []
    wk_sq = bk_sq = -1

    for sq, p in enumerate(board):
      if not p:
        continue
      kind = p.upper()
      val = CHESS_MAT[kind]
      phase += CHESS_PHASE_W[kind]
      if p.isupper():
        mg += val + CHESS_PST_MG[p][sq]
        eg += val + CHESS_PST_EG[p][sq]
        if kind == "B":
          wb += 1
        elif kind == "P":
          w_pawns_file[sq & 7] += 1
          w_pawns.append(sq)
        elif kind == "R":
          w_rooks.append(sq)
        elif kind == "K":
          wk_sq = sq
      else:
        mg -= val + CHESS_PST_MG[p][sq]
        eg -= val + CHESS_PST_EG[p][sq]
        if kind == "B":
          bb += 1
        elif kind == "P":
          b_pawns_file[sq & 7] += 1
          b_pawns.append(sq)
        elif kind == "R":
          b_rooks.append(sq)
        elif kind == "K":
          bk_sq = sq

    # Bishop pair bonus
    if wb >= 2:
      mg += 32
      eg += 48
    if bb >= 2:
      mg -= 32
      eg -= 48

    # Pawn structure: doubled pawns & passed pawns
    for f in range(8):
      if w_pawns_file[f] > 1:
        mg -= 14 * (w_pawns_file[f] - 1)
        eg -= 18 * (w_pawns_file[f] - 1)
      if b_pawns_file[f] > 1:
        mg += 14 * (b_pawns_file[f] - 1)
        eg += 18 * (b_pawns_file[f] - 1)

    passed_bonus = (0, 10, 18, 32, 55, 95, 150, 0)
    for sq in w_pawns:
      r, f = divmod(sq, 8)
      blocked = False
      for bf in range(max(0, f - 1), min(7, f + 1) + 1):
        if b_pawns_file[bf]:
          for br in range(1, r):
            if board[br * 8 + bf] == "p":
              blocked = True
              break
          if blocked:
            break
      if not blocked:
        adv = 7 - r
        mg += passed_bonus[adv] // 2
        eg += passed_bonus[adv]

    for sq in b_pawns:
      r, f = divmod(sq, 8)
      blocked = False
      for wf in range(max(0, f - 1), min(7, f + 1) + 1):
        if w_pawns_file[wf]:
          for wr in range(r + 1, 7):
            if board[wr * 8 + wf] == "P":
              blocked = True
              break
          if blocked:
            break
      if not blocked:
        mg -= passed_bonus[r] // 2
        eg -= passed_bonus[r]

    # Rooks on open / semi-open files
    for sq in w_rooks:
      f = sq & 7
      if w_pawns_file[f] == 0:
        mg += 22 if b_pawns_file[f] == 0 else 11
        eg += 14 if b_pawns_file[f] == 0 else 7
    for sq in b_rooks:
      f = sq & 7
      if b_pawns_file[f] == 0:
        mg -= 22 if w_pawns_file[f] == 0 else 11
        eg -= 14 if w_pawns_file[f] == 0 else 7

    # Middlegame castled King pawn shield
    if phase > 10:
      if wk_sq in (62, 63):
        for s in (53, 54, 55):
          if board[s] == "P":
            mg += 10
      elif wk_sq in (57, 58):
        for s in (48, 49, 50):
          if board[s] == "P":
            mg += 10
      if bk_sq in (6, 7):
        for s in (13, 14, 15):
          if board[s] == "p":
            mg -= 10
      elif bk_sq in (1, 2):
        for s in (8, 9, 10):
          if board[s] == "p":
            mg -= 10

    mg_w = min(24, phase)
    score = (mg * mg_w + eg * (24 - mg_w)) // 24
    return score if wtm else -score

  def _score_move(
    self,
    board: List[str],
    mv: Tuple[int, int, str],
    tt_move: Optional[Tuple[int, int, str]],
    ply: int,
  ) -> int:
    if mv == tt_move:
      return 2_000_000
    fr, to, promo = mv
    cap = board[to]
    score = 0
    if cap:
      att = board[fr]
      score += 1_000_000 + CHESS_MAT.get(cap.upper(), 100) * 16 - CHESS_MAT.get(att.upper(), 100)
    if promo:
      score += 900_000 + CHESS_MAT.get(promo.upper(), 900)
    if not cap and not promo:
      ks = self.killers.get(ply)
      if ks and mv in ks:
        score += 500_000
      else:
        att = board[fr]
        if att:
          score += CHESS_PST_MG[att][to] - CHESS_PST_MG[att][fr]
    return score

  def _check_time(self) -> None:
    self.check_counter += 1
    if (self.check_counter & 511) == 0 and time.perf_counter() >= self.deadline:
      raise SearchTimeout()

  def quiesce(
    self, board: List[str], alpha: int, beta: int, wtm: bool, cmask: int, ep_sq: int, qply: int
  ) -> int:
    self._check_time()
    self.qnodes += 1
    stand_pat = self.evaluate(board, wtm)
    if stand_pat >= beta:
      return beta
    if stand_pat > alpha:
      alpha = stand_pat
    if qply >= 6:
      return alpha

    caps = self.generate_moves(board, wtm, cmask, ep_sq, captures_only=True)
    caps.sort(key=lambda m: self._score_move(board, m, None, 99), reverse=True)

    for mv in caps:
      # Delta pruning for hopeless minor captures
      cap = board[mv[1]]
      if cap and not mv[2] and stand_pat + CHESS_MAT.get(cap.upper(), 100) + 180 < alpha:
        continue
      captured, new_cmask, new_ep, ep_csq, ep_cp = self.make_move(board, mv, wtm, cmask, ep_sq)
      ksq = self.find_king(board, wtm)
      if ksq < 0 or self.is_attacked(board, ksq, not wtm):
        self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)
        continue
      sc = -self.quiesce(board, -beta, -alpha, not wtm, new_cmask, new_ep, qply + 1)
      self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)
      if sc >= beta:
        return beta
      if sc > alpha:
        alpha = sc
    return alpha

  def negamax(
    self,
    board: List[str],
    depth: int,
    alpha: int,
    beta: int,
    wtm: bool,
    cmask: int,
    ep_sq: int,
    ply: int,
    allow_null: bool = True,
  ) -> int:
    self._check_time()
    self.nodes += 1

    ksq = self.find_king(board, wtm)
    if ksq < 0:
      return -MATE_SCORE + ply
    in_check = self.is_attacked(board, ksq, not wtm)
    if in_check and depth == 0 and ply < 10:
      depth = 1

    if depth <= 0:
      return self.quiesce(board, alpha, beta, wtm, cmask, ep_sq, 0)

    key = (tuple(board), wtm, cmask, ep_sq)
    tt_entry = self.tt.get(key)
    tt_move: Optional[Tuple[int, int, str]] = None
    if tt_entry is not None:
      t_depth, t_flag, t_score, t_mv = tt_entry
      tt_move = t_mv
      if t_depth >= depth and ply > 0:
        if t_flag == TT_EXACT:
          return t_score
        if t_flag == TT_LOWER and t_score >= beta:
          return t_score
        if t_flag == TT_UPPER and t_score <= alpha:
          return t_score

    # Null-Move Pruning (safe only when not in check and non-pawn material exists)
    if allow_null and not in_check and depth >= 3 and ply > 0:
      has_major = any(
        (p in "NBRQ" if wtm else p in "nbrq") for p in board if p
      )
      if has_major:
        null_sc = -self.negamax(
          board, depth - 3, -beta, -beta + 1, not wtm, cmask, -1, ply + 1, allow_null=False
        )
        if null_sc >= beta:
          return beta

    pseudo = self.generate_moves(board, wtm, cmask, ep_sq, captures_only=False)
    pseudo.sort(key=lambda m: self._score_move(board, m, tt_move, ply), reverse=True)

    orig_alpha = alpha
    best_score = -INF
    best_mv: Optional[Tuple[int, int, str]] = None
    legal_count = 0

    for idx, mv in enumerate(pseudo):
      captured, new_cmask, new_ep, ep_csq, ep_cp = self.make_move(board, mv, wtm, cmask, ep_sq)
      my_king = self.find_king(board, wtm)
      if my_king < 0 or self.is_attacked(board, my_king, not wtm):
        self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)
        continue
      legal_count += 1

      # Late Move Reduction (LMR) for quiet late moves
      is_quiet = not captured and not mv[2] and ep_csq < 0
      if depth >= 3 and idx >= 4 and is_quiet and not in_check:
        sc = -self.negamax(
          board, depth - 2, -alpha - 1, -alpha, not wtm, new_cmask, new_ep, ply + 1
        )
        if sc > alpha:
          sc = -self.negamax(
            board, depth - 1, -beta, -alpha, not wtm, new_cmask, new_ep, ply + 1
          )
      else:
        sc = -self.negamax(
          board, depth - 1, -beta, -alpha, not wtm, new_cmask, new_ep, ply + 1
        )
      self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)

      if sc > best_score:
        best_score = sc
        best_mv = mv
      if sc > alpha:
        alpha = sc
      if alpha >= beta:
        if is_quiet:
          ks = self.killers.setdefault(ply, [])
          if mv not in ks:
            ks.insert(0, mv)
            if len(ks) > 2:
              ks.pop()
        break

    if legal_count == 0:
      return (-MATE_SCORE + ply) if in_check else 0

    flag = TT_EXACT
    if best_score <= orig_alpha:
      flag = TT_UPPER
    elif best_score >= beta:
      flag = TT_LOWER
    if len(self.tt) > 120_000:
      self.tt.clear()
    self.tt[key] = (depth, flag, best_score, best_mv)
    return best_score

  def extract_pv(
    self, board: List[str], wtm: bool, cmask: int, ep_sq: int, max_len: int = 6
  ) -> List[str]:
    pv: List[str] = []
    b = list(board)
    seen = set()
    for _ in range(max_len):
      key = (tuple(b), wtm, cmask, ep_sq)
      if key in seen:
        break
      seen.add(key)
      entry = self.tt.get(key)
      if not entry or not entry[3]:
        break
      mv = entry[3]
      pv.append(SQ_NAMES_64[mv[0]] + SQ_NAMES_64[mv[1]] + mv[2])
      _, cmask, ep_sq, _, _ = self.make_move(b, mv, wtm, cmask, ep_sq)
      wtm = not wtm
    return pv

  def search_best(self, state: dict, time_budget: float = DEFAULT_TIME_BUDGET, max_depth: int = 5) -> dict:
    legal_strs: List[str] = list(state.get("legal_moves") or [])
    if not legal_strs:
      return {"move": "", "score": 0, "thought": "无合法走法"}
    if len(legal_strs) == 1:
      return {"move": legal_strs[0], "score": 0, "thought": f"唯一合法走法 -> {legal_strs[0]}"}

    # Check opening book ONLY on standard opening (never on custom endgame FENs!)
    moves_hist = tuple(state.get("moves") or [])
    fen = (state.get("fen") or "").strip()
    is_std_chess_start = fen.startswith("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR")
    board, wtm, cmask, ep_sq = self.parse_state(state)
    piece_count = sum(1 for p in board if p)
    can_use_book = (len(moves_hist) == 0 and is_std_chess_start) or (
      0 < len(moves_hist) <= 6 and piece_count >= 30
    )
    if can_use_book and moves_hist in CHESS_BOOK:
      valid_book = [(mv, note) for mv, note in CHESS_BOOK[moves_hist] if mv in legal_strs]
      if valid_book:
        mv, note = random.choice(valid_book)
        return {
          "move": mv,
          "score": 25 if state.get("turn") == "First" else -15,
          "thought": f"特级大师开局库：{note} -> {mv}",
        }
    root_moves: List[Tuple[int, int, str]] = []
    for s in legal_strs:
      if len(s) >= 4 and s[:2] in NAME_TO_SQ_64 and s[2:4] in NAME_TO_SQ_64:
        root_moves.append((NAME_TO_SQ_64[s[:2]], NAME_TO_SQ_64[s[2:4]], s[4:].lower()))

    if not root_moves:
      return {"move": legal_strs[0], "score": 0, "thought": f"回退合法走法 {legal_strs[0]}"}

    # Detect recent move repetition pattern to avoid repeating when winning
    recent_back = ""
    if len(moves_hist) >= 2:
      prev = moves_hist[-2]
      if len(prev) == 4:
        recent_back = prev[2:4] + prev[:2]

    self.nodes = 0
    self.qnodes = 0
    self.check_counter = 0
    self.killers.clear()
    self.deadline = time.perf_counter() + time_budget

    best_mv = root_moves[0]
    best_score = 0
    completed_depth = 0

    for depth in range(1, max_depth + 1):
      try:
        key = (tuple(board), wtm, cmask, ep_sq)
        tt_entry = self.tt.get(key)
        tt_mv = tt_entry[3] if tt_entry else best_mv
        root_moves.sort(key=lambda m: self._score_move(board, m, tt_mv, 0), reverse=True)

        alpha = -INF
        beta = INF
        iter_best_mv = root_moves[0]
        iter_best_sc = -INF

        for mv in root_moves:
          captured, new_cmask, new_ep, ep_csq, ep_cp = self.make_move(board, mv, wtm, cmask, ep_sq)
          sc = -self.negamax(
            board, depth - 1, -beta, -alpha, not wtm, new_cmask, new_ep, 1
          )
          self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)

          # Mild anti-repetition nudge when holding an advantage
          mv_str = SQ_NAMES_64[mv[0]] + SQ_NAMES_64[mv[1]] + mv[2]
          if mv_str == recent_back and sc > 40 and sc < MATE_THRESHOLD:
            sc -= 25

          if sc > iter_best_sc:
            iter_best_sc = sc
            iter_best_mv = mv
          if sc > alpha:
            alpha = sc

        best_mv = iter_best_mv
        best_score = iter_best_sc
        completed_depth = depth
        self.tt[key] = (depth, TT_EXACT, best_score, best_mv)

        if abs(best_score) >= MATE_THRESHOLD:
          break
        if time.perf_counter() >= self.deadline - 0.08:
          break
      except SearchTimeout:
        break

    best_str = SQ_NAMES_64[best_mv[0]] + SQ_NAMES_64[best_mv[1]] + best_mv[2]
    if best_str not in legal_strs:
      best_str = legal_strs[0]

    pv = self.extract_pv(board, wtm, cmask, ep_sq, max_len=6)
    pv_text = " ".join(pv) if pv else best_str
    if best_score >= MATE_THRESHOLD:
      mate_in = max(1, (MATE_SCORE - best_score + 1) // 2)
      sc_desc = f"强制杀棋 Mate +{mate_in}"
    elif best_score <= -MATE_THRESHOLD:
      mate_in = max(1, (MATE_SCORE + best_score + 1) // 2)
      sc_desc = f"防守杀棋 Mate -{mate_in}"
    else:
      sc_desc = f"{best_score:+d} cp"

    return {
      "move": best_str,
      "score": max(-9999, min(9999, best_score)),
      "thought": (
        f"Gemini 4 Neon 国际象棋 · 深度 {completed_depth} · 节点 {self.nodes}+{self.qnodes}q · "
        f"评估 {sc_desc} · 主变: {pv_text}"
      ),
    }


# ==============================================================================
# 2. CHINESE CHESS (XIANGQI) ENGINE
# ==============================================================================

XQ_MAT = {"K": 20000, "R": 900, "C": 460, "N": 420, "B": 210, "A": 210, "P": 100}

# Red perspective 9x10 PSTs (row 0 = Black back rank, row 9 = Red back rank)
XQ_PST_P = (
  0,0,0,0,0,0,0,0,0,90,110,130,150,160,150,130,110,90,90,120,145,175,185,175,145,120,90,85,110,135,160,
  170,160,135,110,85,65,85,105,120,130,120,105,85,65,6,0,12,0,18,0,12,0,6,0,0,4,0,8,0,4,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
)
XQ_PST_R = (
  14,18,16,24,20,24,16,18,14,20,26,24,34,30,34,24,26,20,16,22,22,30,26,30,22,22,16,12,18,18,26,22,26,18,
  18,12,10,16,16,24,20,24,16,16,10,8,14,14,22,18,22,14,14,8,6,12,12,20,14,20,12,12,6,4,10,10,18,12,18,
  10,10,4,6,12,12,18,10,18,12,12,6,-6,6,8,16,10,16,8,6,-6,
)
XQ_PST_N = (
  -8,4,12,14,10,14,12,4,-8,2,14,22,28,20,28,22,14,2,4,18,28,34,36,34,28,18,4,2,16,26,30,32,30,26,16,2,0,
  14,22,26,28,26,22,14,0,-2,10,18,22,24,22,18,10,-2,-4,6,14,16,18,16,14,6,-4,-6,4,12,14,12,14,12,4,-6,
  -8,0,6,6,0,6,6,0,-8,-14,-6,0,0,-4,0,0,-6,-14,
)
XQ_PST_C = (
  6,8,6,4,2,4,6,8,6,8,10,10,12,16,12,10,10,8,6,10,12,16,22,16,12,10,6,4,8,10,14,20,14,10,8,4,4,6,8,12,
  18,12,8,6,4,2,6,8,12,20,12,8,6,2,4,8,10,14,24,14,10,8,4,6,12,12,16,30,16,12,12,6,2,6,6,8,16,8,6,6,2,0,
  2,4,6,8,6,4,2,0,
)
XQ_PST_K = (
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-4,-2,-4,0,0,0,0,0,0,2,6,2,0,0,0,0,0,0,8,14,8,0,0,0,
)
XQ_PST_GUARD = tuple(0 for _ in range(90))


def _mirror_90(tbl: Tuple[int, ...]) -> Tuple[int, ...]:
  out = [0] * 90
  for r in range(10):
    for c in range(9):
      out[(9 - r) * 9 + c] = tbl[r * 9 + c]
  return tuple(out)


XQ_PST = {
  "P": XQ_PST_P, "R": XQ_PST_R, "N": XQ_PST_N, "C": XQ_PST_C, "K": XQ_PST_K,
  "A": XQ_PST_GUARD, "B": XQ_PST_GUARD,
  "p": _mirror_90(XQ_PST_P), "r": _mirror_90(XQ_PST_R), "n": _mirror_90(XQ_PST_N),
  "c": _mirror_90(XQ_PST_C), "k": _mirror_90(XQ_PST_K),
  "a": XQ_PST_GUARD, "b": XQ_PST_GUARD,
}

XQ_SQ_NAMES = tuple(chr(97 + (i % 9)) + str(9 - (i // 9)) for i in range(90))
XQ_NAME_TO_SQ = {name: i for i, name in enumerate(XQ_SQ_NAMES)}

XQ_BOOK: Dict[Tuple[str, ...], List[Tuple[str, str]]] = {
  (): [("h2e2", "当头中炮 · 抢攻中路"), ("b2e2", "左翼中炮"), ("c3c4", "仙人指路"), ("c0e2", "飞相稳阵")],
  ("h2e2",): [("h9g7", "屏风马起右马"), ("b9c7", "屏风马起左马"), ("h7e7", "顺炮对攻")],
  ("b2e2",): [("b9c7", "屏风马起左马"), ("h9g7", "屏风马起右马"), ("b7e7", "顺炮对攻")],
  ("h2e2", "h9g7"): [("h0g2", "正马护中兵")],
  ("h2e2", "b9c7"): [("h0g2", "正马出击")],
  ("h2e2", "h9g7", "h0g2"): [("b9c7", "双正马屏风马成型"), ("i9h9", "直车抢占肋道")],
}

XQ_HORSE_STEPS = (
  (-2, -1, -1, 0), (-2, 1, -1, 0),
  (2, -1, 1, 0), (2, 1, 1, 0),
  (-1, -2, 0, -1), (1, -2, 0, -1),
  (-1, 2, 0, 1), (1, 2, 0, 1),
)
XQ_ELEPHANT_STEPS = ((-2, -2, -1, -1), (-2, 2, -1, 1), (2, -2, 1, -1), (2, 2, 1, 1))
XQ_ORTHO = ((-1, 0), (1, 0), (0, -1), (0, 1))
XQ_DIAG = ((-1, -1), (-1, 1), (1, -1), (1, 1))


class XiangqiEngine:
  """High-strength pure-Python Chinese Chess (Xiangqi) engine with Alpha-Beta + Quiescence + TT."""

  def __init__(self) -> None:
    self.tt: Dict[Tuple, Tuple[int, int, int, Optional[Tuple[int, int]]]] = {}
    self.killers: Dict[int, List[Tuple[int, int]]] = {}
    self.nodes = 0
    self.qnodes = 0
    self.deadline = 0.0
    self.check_counter = 0

  def parse_state(self, state: dict) -> Tuple[List[str], bool]:
    cells = state.get("cells")
    if cells and len(cells) == 90:
      # Normalize alternative FEN letters ('H'/'h' -> 'N'/'n', 'E'/'e' -> 'B'/'b')
      norm = []
      for ch in cells:
        if ch == "H":
          norm.append("N")
        elif ch == "h":
          norm.append("n")
        elif ch == "E":
          norm.append("B")
        elif ch == "e":
          norm.append("b")
        else:
          norm.append(ch)
      return norm, state.get("turn", "First") == "First"

    fen = (state.get("fen") or "").strip()
    board = [""] * 90
    if fen:
      parts = fen.split()
      idx = 0
      for row in parts[0].split("/"):
        for ch in row:
          if ch.isdigit():
            idx += int(ch)
          else:
            if ch == "H":
              ch = "N"
            elif ch == "h":
              ch = "n"
            elif ch == "E":
              ch = "B"
            elif ch == "e":
              ch = "b"
            board[idx] = ch
            idx += 1
      rtm = (parts[1] in ("w", "r")) if len(parts) > 1 else (state.get("turn") == "First")
      return board, rtm
    return board, True

  @staticmethod
  def kings_facing(board: List[str]) -> bool:
    rk = bk = -1
    for r in range(7, 10):
      for c in range(3, 6):
        if board[r * 9 + c] == "K":
          rk = r * 9 + c
          break
    for r in range(0, 3):
      for c in range(3, 6):
        if board[r * 9 + c] == "k":
          bk = r * 9 + c
          break
    if rk < 0 or bk < 0 or (rk % 9) != (bk % 9):
      return False
    col = rk % 9
    for r in range((bk // 9) + 1, rk // 9):
      if board[r * 9 + col]:
        return False
    return True

  def is_in_check(self, board: List[str], red: bool) -> bool:
    k_char = "K" if red else "k"
    ksq = -1
    r_range = range(7, 10) if red else range(0, 3)
    for r in r_range:
      for c in range(3, 6):
        if board[r * 9 + c] == k_char:
          ksq = r * 9 + c
          break
    if ksq < 0:
      return True
    kr, kc = divmod(ksq, 9)
    opp_r = "r" if red else "R"
    opp_c = "c" if red else "C"
    opp_n = "n" if red else "N"
    opp_p = "p" if red else "P"
    opp_k = "k" if red else "K"

    # Orthogonal rays: Rook, Cannon, Flying General
    for dr, dc in XQ_ORTHO:
      r, c = kr + dr, kc + dc
      screen = 0
      while 0 <= r < 10 and 0 <= c < 9:
        p = board[r * 9 + c]
        if p:
          if screen == 0:
            if p == opp_r or (dc == 0 and p == opp_k):
              return True
            screen = 1
          else:
            if p == opp_c:
              return True
            break
        r += dr
        c += dc

    # Horse attacks (check reverse leg square from attacking horse)
    for dr, dc, _, _ in XQ_HORSE_STEPS:
      nr, nc = kr + dr, kc + dc
      if 0 <= nr < 10 and 0 <= nc < 9 and board[nr * 9 + nc] == opp_n:
        leg_r = nr - (1 if dr > 1 else (-1 if dr < -1 else 0))
        leg_c = nc - (1 if dc > 1 else (-1 if dc < -1 else 0))
        if not board[leg_r * 9 + leg_c]:
          return True

    # Enemy Pawn attacks
    if red:
      if kr > 0 and board[(kr - 1) * 9 + kc] == opp_p:
        return True
    else:
      if kr < 9 and board[(kr + 1) * 9 + kc] == opp_p:
        return True
    if kc > 0 and board[kr * 9 + kc - 1] == opp_p:
      return True
    if kc < 8 and board[kr * 9 + kc + 1] == opp_p:
      return True

    return False

  def generate_moves(self, board: List[str], rtm: bool, captures_only: bool = False) -> List[Tuple[int, int]]:
    moves: List[Tuple[int, int]] = []
    for sq, p in enumerate(board):
      if not p or (p.isupper() != rtm):
        continue
      r, c = divmod(sq, 9)
      kind = p.upper()

      if kind == "R":
        for dr, dc in XQ_ORTHO:
          nr, nc = r + dr, c + dc
          while 0 <= nr < 10 and 0 <= nc < 9:
            t = nr * 9 + nc
            tp = board[t]
            if not tp:
              if not captures_only:
                moves.append((sq, t))
            else:
              if tp.isupper() != rtm:
                moves.append((sq, t))
              break
            nr += dr
            nc += dc
      elif kind == "C":
        for dr, dc in XQ_ORTHO:
          nr, nc = r + dr, c + dc
          jumped = False
          while 0 <= nr < 10 and 0 <= nc < 9:
            t = nr * 9 + nc
            tp = board[t]
            if not jumped:
              if not tp:
                if not captures_only:
                  moves.append((sq, t))
              else:
                jumped = True
            else:
              if tp:
                if tp.isupper() != rtm:
                  moves.append((sq, t))
                break
            nr += dr
            nc += dc
      elif kind == "N":
        for dr, dc, lr, lc in XQ_HORSE_STEPS:
          nr, nc = r + dr, c + dc
          if 0 <= nr < 10 and 0 <= nc < 9 and not board[(r + lr) * 9 + (c + lc)]:
            t = nr * 9 + nc
            tp = board[t]
            if not tp:
              if not captures_only:
                moves.append((sq, t))
            elif tp.isupper() != rtm:
              moves.append((sq, t))
      elif kind == "B":
        for dr, dc, er, ec in XQ_ELEPHANT_STEPS:
          nr, nc = r + dr, c + dc
          if 0 <= nr < 10 and 0 <= nc < 9:
            if (rtm and nr < 5) or ((not rtm) and nr > 4):
              continue
            if not board[(r + er) * 9 + (c + ec)]:
              t = nr * 9 + nc
              tp = board[t]
              if not tp:
                if not captures_only:
                  moves.append((sq, t))
              elif tp.isupper() != rtm:
                moves.append((sq, t))
      elif kind == "A":
        r_lo, r_hi = (7, 9) if rtm else (0, 2)
        for dr, dc in XQ_DIAG:
          nr, nc = r + dr, c + dc
          if r_lo <= nr <= r_hi and 3 <= nc <= 5:
            t = nr * 9 + nc
            tp = board[t]
            if not tp:
              if not captures_only:
                moves.append((sq, t))
            elif tp.isupper() != rtm:
              moves.append((sq, t))
      elif kind == "K":
        r_lo, r_hi = (7, 9) if rtm else (0, 2)
        for dr, dc in XQ_ORTHO:
          nr, nc = r + dr, c + dc
          if r_lo <= nr <= r_hi and 3 <= nc <= 5:
            t = nr * 9 + nc
            tp = board[t]
            if not tp:
              if not captures_only:
                moves.append((sq, t))
            elif tp.isupper() != rtm:
              moves.append((sq, t))
      elif kind == "P":
        fwd_r = r - 1 if rtm else r + 1
        crossed = (r <= 4) if rtm else (r >= 5)
        targets = []
        if 0 <= fwd_r < 10:
          targets.append((fwd_r, c))
        if crossed:
          if c > 0:
            targets.append((r, c - 1))
          if c < 8:
            targets.append((r, c + 1))
        for nr, nc in targets:
          t = nr * 9 + nc
          tp = board[t]
          if not tp:
            if not captures_only:
              moves.append((sq, t))
          elif tp.isupper() != rtm:
            moves.append((sq, t))
    return moves

  @staticmethod
  def evaluate(board: List[str], rtm: bool) -> int:
    score = 0
    for sq, p in enumerate(board):
      if not p:
        continue
      val = XQ_MAT[p.upper()] + XQ_PST[p][sq]
      if p.isupper():
        score += val
      else:
        score -= val
    return score if rtm else -score

  def _score_move(self, board: List[str], mv: Tuple[int, int], tt_mv: Optional[Tuple[int, int]], ply: int) -> int:
    if mv == tt_mv:
      return 2_000_000
    fr, to = mv
    cap = board[to]
    if cap:
      att = board[fr]
      return 1_000_000 + XQ_MAT.get(cap.upper(), 100) * 16 - XQ_MAT.get(att.upper(), 100)
    ks = self.killers.get(ply)
    if ks and mv in ks:
      return 500_000
    att = board[fr]
    return XQ_PST[att][to] - XQ_PST[att][fr] if att else 0

  def _check_time(self) -> None:
    self.check_counter += 1
    if (self.check_counter & 511) == 0 and time.perf_counter() >= self.deadline:
      raise SearchTimeout()

  def quiesce(self, board: List[str], alpha: int, beta: int, rtm: bool, qply: int) -> int:
    self._check_time()
    self.qnodes += 1
    stand_pat = self.evaluate(board, rtm)
    if stand_pat >= beta:
      return beta
    if stand_pat > alpha:
      alpha = stand_pat
    if qply >= 5:
      return alpha

    caps = self.generate_moves(board, rtm, captures_only=True)
    caps.sort(key=lambda m: self._score_move(board, m, None, 99), reverse=True)
    for fr, to in caps:
      cap = board[to]
      if stand_pat + XQ_MAT.get(cap.upper(), 100) + 180 < alpha:
        continue
      moved = board[fr]
      board[to] = moved
      board[fr] = ""
      if self.is_in_check(board, rtm):
        board[fr] = moved
        board[to] = cap
        continue
      sc = -self.quiesce(board, -beta, -alpha, not rtm, qply + 1)
      board[fr] = moved
      board[to] = cap
      if sc >= beta:
        return beta
      if sc > alpha:
        alpha = sc
    return alpha

  def negamax(self, board: List[str], depth: int, alpha: int, beta: int, rtm: bool, ply: int) -> int:
    self._check_time()
    self.nodes += 1

    in_check = self.is_in_check(board, rtm)
    if in_check and depth == 0 and ply < 8:
      depth = 1
    if depth <= 0:
      return self.quiesce(board, alpha, beta, rtm, 0)

    key = (tuple(board), rtm)
    tt_entry = self.tt.get(key)
    tt_mv: Optional[Tuple[int, int]] = None
    if tt_entry is not None:
      t_depth, t_flag, t_score, t_mv = tt_entry
      tt_mv = t_mv
      if t_depth >= depth and ply > 0:
        if t_flag == TT_EXACT:
          return t_score
        if t_flag == TT_LOWER and t_score >= beta:
          return t_score
        if t_flag == TT_UPPER and t_score <= alpha:
          return t_score

    moves = self.generate_moves(board, rtm, captures_only=False)
    moves.sort(key=lambda m: self._score_move(board, m, tt_mv, ply), reverse=True)

    orig_alpha = alpha
    best_score = -INF
    best_mv: Optional[Tuple[int, int]] = None
    legal_count = 0

    for idx, (fr, to) in enumerate(moves):
      moved = board[fr]
      cap = board[to]
      board[to] = moved
      board[fr] = ""
      if self.is_in_check(board, rtm):
        board[fr] = moved
        board[to] = cap
        continue
      legal_count += 1

      if depth >= 3 and idx >= 5 and not cap and not in_check:
        sc = -self.negamax(board, depth - 2, -alpha - 1, -alpha, not rtm, ply + 1)
        if sc > alpha:
          sc = -self.negamax(board, depth - 1, -beta, -alpha, not rtm, ply + 1)
      else:
        sc = -self.negamax(board, depth - 1, -beta, -alpha, not rtm, ply + 1)

      board[fr] = moved
      board[to] = cap

      if sc > best_score:
        best_score = sc
        best_mv = (fr, to)
      if sc > alpha:
        alpha = sc
      if alpha >= beta:
        if not cap:
          ks = self.killers.setdefault(ply, [])
          if (fr, to) not in ks:
            ks.insert(0, (fr, to))
            if len(ks) > 2:
              ks.pop()
        break

    if legal_count == 0:
      # In Xiangqi, both checkmate AND stalemate (困毙) lose!
      return -MATE_SCORE + ply

    flag = TT_EXACT
    if best_score <= orig_alpha:
      flag = TT_UPPER
    elif best_score >= beta:
      flag = TT_LOWER
    if len(self.tt) > 100_000:
      self.tt.clear()
    self.tt[key] = (depth, flag, best_score, best_mv)
    return best_score

  def extract_pv(self, board: List[str], rtm: bool, max_len: int = 6) -> List[str]:
    pv: List[str] = []
    b = list(board)
    seen = set()
    for _ in range(max_len):
      key = (tuple(b), rtm)
      if key in seen:
        break
      seen.add(key)
      entry = self.tt.get(key)
      if not entry or not entry[3]:
        break
      fr, to = entry[3]
      pv.append(XQ_SQ_NAMES[fr] + XQ_SQ_NAMES[to])
      b[to] = b[fr]
      b[fr] = ""
      rtm = not rtm
    return pv

  def search_best(self, state: dict, time_budget: float = DEFAULT_TIME_BUDGET, max_depth: int = 4) -> dict:
    legal_strs: List[str] = list(state.get("legal_moves") or [])
    if not legal_strs:
      return {"move": "", "score": 0, "thought": "无合法走法"}
    if len(legal_strs) == 1:
      return {"move": legal_strs[0], "score": 0, "thought": f"唯一合法走法 -> {legal_strs[0]}"}

    moves_hist = tuple(state.get("moves") or [])
    board, rtm = self.parse_state(state)
    fen = (state.get("fen") or "").strip().lower()
    is_std_xq_start = fen.startswith("rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/p1p1p1p1p/1c5c1/9/rnbakabnr") or fen.startswith(
      "rheakaehr/9/1c5c1/p1p1p1p1p/9/9/p1p1p1p1p/1c5c1/9/rheakaehr"
    )
    piece_count = sum(1 for p in board if p)
    can_use_book = (len(moves_hist) == 0 and is_std_xq_start) or (
      0 < len(moves_hist) <= 4 and piece_count >= 30
    )
    if can_use_book and moves_hist in XQ_BOOK:
      valid = [(mv, note) for mv, note in XQ_BOOK[moves_hist] if mv in legal_strs]
      if valid:
        mv, note = random.choice(valid)
        return {
          "move": mv,
          "score": 25 if state.get("turn") == "First" else -15,
          "thought": f"象棋布局定式库：{note} -> {mv}",
        }
    root_moves: List[Tuple[int, int]] = []
    for s in legal_strs:
      if len(s) == 4 and s[:2] in XQ_NAME_TO_SQ and s[2:4] in XQ_NAME_TO_SQ:
        root_moves.append((XQ_NAME_TO_SQ[s[:2]], XQ_NAME_TO_SQ[s[2:4]]))
    if not root_moves:
      return {"move": legal_strs[0], "score": 0, "thought": f"回退合法走法 {legal_strs[0]}"}

    recent_back = ""
    if len(moves_hist) >= 2 and len(moves_hist[-2]) == 4:
      recent_back = moves_hist[-2][2:4] + moves_hist[-2][:2]

    self.nodes = 0
    self.qnodes = 0
    self.check_counter = 0
    self.killers.clear()
    self.deadline = time.perf_counter() + time_budget

    best_mv = root_moves[0]
    best_score = 0
    completed_depth = 0

    for depth in range(1, max_depth + 1):
      try:
        key = (tuple(board), rtm)
        tt_entry = self.tt.get(key)
        tt_mv = tt_entry[3] if tt_entry else best_mv
        root_moves.sort(key=lambda m: self._score_move(board, m, tt_mv, 0), reverse=True)

        alpha = -INF
        beta = INF
        iter_best_mv = root_moves[0]
        iter_best_sc = -INF

        for fr, to in root_moves:
          moved = board[fr]
          cap = board[to]
          board[to] = moved
          board[fr] = ""
          sc = -self.negamax(board, depth - 1, -beta, -alpha, not rtm, 1)
          board[fr] = moved
          board[to] = cap

          mv_str = XQ_SQ_NAMES[fr] + XQ_SQ_NAMES[to]
          if mv_str == recent_back and sc > -200 and sc < MATE_THRESHOLD:
            sc -= 60  # Avoid perpetual-check / repetition penalties in Xiangqi

          if sc > iter_best_sc:
            iter_best_sc = sc
            iter_best_mv = (fr, to)
          if sc > alpha:
            alpha = sc

        best_mv = iter_best_mv
        best_score = iter_best_sc
        completed_depth = depth
        self.tt[key] = (depth, TT_EXACT, best_score, best_mv)

        if abs(best_score) >= MATE_THRESHOLD:
          break
        if time.perf_counter() >= self.deadline - 0.08:
          break
      except SearchTimeout:
        break

    best_str = XQ_SQ_NAMES[best_mv[0]] + XQ_SQ_NAMES[best_mv[1]]
    if best_str not in legal_strs:
      best_str = legal_strs[0]

    pv = self.extract_pv(board, rtm, max_len=6)
    pv_text = " ".join(pv) if pv else best_str
    if best_score >= MATE_THRESHOLD:
      mate_in = max(1, (MATE_SCORE - best_score + 1) // 2)
      sc_desc = f"强制绝杀 Mate +{mate_in}"
    elif best_score <= -MATE_THRESHOLD:
      mate_in = max(1, (MATE_SCORE + best_score + 1) // 2)
      sc_desc = f"危机防守 Mate -{mate_in}"
    else:
      sc_desc = f"{best_score:+d} cp"

    return {
      "move": best_str,
      "score": max(-9999, min(9999, best_score)),
      "thought": (
        f"Gemini 4 Neon 中国象棋 · 深度 {completed_depth} · 节点 {self.nodes}+{self.qnodes}q · "
        f"评估 {sc_desc} · 主变: {pv_text}"
      ),
    }


# ==============================================================================
# 3. GOMOKU ENGINE (THREAT-SPACE + ITERATIVE DEEPENING ALPHA-BETA)
# ==============================================================================

GM_DIRS = ((0, 1), (1, 0), (1, 1), (1, -1))


def _gm_sq_to_rc(sq: str, size: int) -> Tuple[int, int]:
  c = ord(sq[0].lower()) - ord("a")
  r = size - int(sq[1:])
  return r, c


def _gm_rc_to_sq(r: int, c: int, size: int) -> str:
  return chr(ord("a") + c) + str(size - r)


class GomokuEngine:
  """High-strength Gomoku engine with instant tactical reflexes + deep Alpha-Beta threat search."""

  def __init__(self) -> None:
    self.nodes = 0
    self.deadline = 0.0
    self.check_counter = 0

  @staticmethod
  def _line_pattern(board: List[str], size: int, r: int, c: int, dr: int, dc: int, me: str) -> Tuple[int, int]:
    """Counts contiguous stones of `me` through (r, c) and how many open ends (0, 1, 2)."""
    cnt = 1
    open_ends = 0
    nr, nc = r + dr, c + dc
    while 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == me:
      cnt += 1
      nr += dr
      nc += dc
    if 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == "":
      open_ends += 1

    nr, nc = r - dr, c - dc
    while 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == me:
      cnt += 1
      nr -= dr
      nc -= dc
    if 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == "":
      open_ends += 1
    return cnt, open_ends

  def point_threat_score(self, board: List[str], size: int, r: int, c: int, me: str) -> int:
    """Evaluates tactical strength of placing `me` at (r, c), including combo forks."""
    idx = r * size + c
    board[idx] = me
    fives = open4 = dead4 = open3 = dead3 = open2 = 0
    for dr, dc in GM_DIRS:
      cnt, oe = self._line_pattern(board, size, r, c, dr, dc, me)
      if cnt >= 5:
        fives += 1
      elif cnt == 4:
        if oe == 2:
          open4 += 1
        elif oe == 1:
          dead4 += 1
      elif cnt == 3:
        if oe == 2:
          open3 += 1
        elif oe == 1:
          dead3 += 1
      elif cnt == 2:
        if oe == 2:
          open2 += 1
    board[idx] = ""

    if fives:
      return 1_000_000
    if open4 or dead4 >= 2:
      return 250_000
    if dead4 >= 1 and open3 >= 1:
      return 180_000
    if open3 >= 2:
      return 140_000
    return dead4 * 16_000 + open3 * 12_000 + dead3 * 1_800 + open2 * 700

  def evaluate_board(self, board: List[str], size: int, me: str) -> int:
    """Full 4-direction line pattern evaluation from `me`'s perspective."""
    opp = "O" if me == "X" else "X"
    my_sc = self._eval_side(board, size, me)
    op_sc = self._eval_side(board, size, opp)
    # Slightly weight opponent's active threats since opponent moves next after our evaluation
    return my_sc - (op_sc * 115) // 100

  @staticmethod
  def _eval_side(board: List[str], size: int, stone: str) -> int:
    total = 0
    for dr, dc in GM_DIRS:
      for r in range(size):
        for c in range(size):
          if board[r * size + c] != stone:
            continue
          pr, pc = r - dr, c - dc
          if 0 <= pr < size and 0 <= pc < size and board[pr * size + pc] == stone:
            continue
          cnt = 1
          nr, nc = r + dr, c + dc
          while 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == stone:
            cnt += 1
            nr += dr
            nc += dc
          oe = 0
          if 0 <= pr < size and 0 <= pc < size and board[pr * size + pc] == "":
            oe += 1
          if 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == "":
            oe += 1
          if cnt >= 5:
            total += 1_000_000
          elif cnt == 4:
            total += 120_000 if oe == 2 else (14_000 if oe == 1 else 0)
          elif cnt == 3:
            total += 11_000 if oe == 2 else (1_400 if oe == 1 else 0)
          elif cnt == 2:
            total += 650 if oe == 2 else (120 if oe == 1 else 0)
          elif cnt == 1 and oe == 2:
            total += 15
    return total

  def get_candidates(self, board: List[str], size: int, me: str, limit: int = 14) -> List[Tuple[int, int, int]]:
    opp = "O" if me == "X" else "X"
    has_stone = False
    near = set()
    for idx, ch in enumerate(board):
      if ch:
        has_stone = True
        r, c = divmod(idx, size)
        for dr in range(-2, 3):
          nr = r + dr
          if 0 <= nr < size:
            for dc in range(-2, 3):
              nc = c + dc
              if 0 <= nc < size and not board[nr * size + nc]:
                near.add((nr, nc))
    if not has_stone:
      mid = size // 2
      return [(mid, mid, 100)]

    mid = (size - 1) / 2.0
    scored: List[Tuple[int, int, int]] = []
    for r, c in near:
      atk = self.point_threat_score(board, size, r, c, me)
      dfn = self.point_threat_score(board, size, r, c, opp)
      center = int(30 - (abs(r - mid) + abs(c - mid)) * 2)
      prio = max(atk, int(dfn * 0.96)) + (atk + dfn) // 6 + center
      scored.append((r, c, prio))
    scored.sort(key=lambda x: x[2], reverse=True)
    return scored[:limit]

  def _is_win_at(self, board: List[str], size: int, r: int, c: int, stone: str) -> bool:
    for dr, dc in GM_DIRS:
      cnt, _ = self._line_pattern(board, size, r, c, dr, dc, stone)
      if cnt >= 5:
        return True
    return False

  def negamax(self, board: List[str], size: int, depth: int, alpha: int, beta: int, me: str, ply: int) -> int:
    self.check_counter += 1
    if (self.check_counter & 127) == 0 and time.perf_counter() >= self.deadline:
      raise SearchTimeout()
    self.nodes += 1
    if depth <= 0:
      return self.evaluate_board(board, size, me)

    opp = "O" if me == "X" else "X"
    cands = self.get_candidates(board, size, me, limit=10 if depth >= 3 else 8)
    if not cands:
      return 0

    best = -INF
    for r, c, _ in cands:
      idx = r * size + c
      board[idx] = me
      if self._is_win_at(board, size, r, c, me):
        board[idx] = ""
        return MATE_SCORE - ply
      sc = -self.negamax(board, size, depth - 1, -beta, -alpha, opp, ply + 1)
      board[idx] = ""
      if sc > best:
        best = sc
      if sc > alpha:
        alpha = sc
      if alpha >= beta:
        break
    return best

  def search_best(self, state: dict, time_budget: float = DEFAULT_TIME_BUDGET) -> dict:
    size = int(state.get("rows") or 15)
    cells = list(state.get("cells") or [""] * (size * size))
    legal_strs: List[str] = list(state.get("legal_moves") or [])
    if not legal_strs:
      return {"move": "", "score": 0, "thought": "棋盘已满"}

    me = "X" if state.get("turn", "First") == "First" else "O"
    opp = "O" if me == "X" else "X"
    legal_set = set(legal_strs)

    # First stone -> Tian Yuan (center)
    if not any(cells):
      mid = size // 2
      sq = _gm_rc_to_sq(mid, mid, size)
      if sq in legal_set:
        return {"move": sq, "score": 30, "thought": f"开局抢占天元 ({sq})"}

    cands = self.get_candidates(cells, size, me, limit=18)
    valid_cands = [(r, c, p) for r, c, p in cands if _gm_rc_to_sq(r, c, size) in legal_set]
    if not valid_cands:
      return {"move": legal_strs[0], "score": 0, "thought": f"落子 {legal_strs[0]}"}

    # Instant tactical reflexes:
    # 1) Immediate 5-in-a-row win
    for r, c, _ in valid_cands:
      if self.point_threat_score(cells, size, r, c, me) >= 1_000_000:
        sq = _gm_rc_to_sq(r, c, size)
        return {"move": sq, "score": 9999, "thought": f"发现连五绝杀！立即落子 {sq}"}
    # 2) Mandatory block against opponent's immediate 5-in-a-row
    for r, c, _ in valid_cands:
      if self.point_threat_score(cells, size, r, c, opp) >= 1_000_000:
        sq = _gm_rc_to_sq(r, c, size)
        return {"move": sq, "score": -200, "thought": f"急防对手连五必杀，立即堵截 {sq}"}
    # 3) Create unstoppable Open-4 / Double-4 / 4-3 winning fork
    for r, c, _ in valid_cands:
      atk = self.point_threat_score(cells, size, r, c, me)
      if atk >= 180_000:
        sq = _gm_rc_to_sq(r, c, size)
        return {"move": sq, "score": 4500, "thought": f"形成活四/冲四活三必胜杀招 -> {sq}"}
    # 4) Block opponent's unstoppable Open-4 / Double-3 threat
    for r, c, _ in valid_cands:
      dfn = self.point_threat_score(cells, size, r, c, opp)
      if dfn >= 140_000:
        sq = _gm_rc_to_sq(r, c, size)
        return {"move": sq, "score": -120, "thought": f"拦截对手活四/双活三绝杀点 -> {sq}"}

    # Iterative Deepening Alpha-Beta on top tactical candidates
    self.nodes = 0
    self.check_counter = 0
    self.deadline = time.perf_counter() + time_budget

    top_cands = valid_cands[:12]
    best_rc = (top_cands[0][0], top_cands[0][1])
    best_score = 0
    completed_depth = 0

    for depth in range(1, 5):
      try:
        alpha = -INF
        beta = INF
        iter_best_rc = best_rc
        iter_best_sc = -INF

        # Put previous iteration best first
        ordered = [x for x in top_cands if (x[0], x[1]) == best_rc] + [
          x for x in top_cands if (x[0], x[1]) != best_rc
        ]
        for r, c, _ in ordered:
          idx = r * size + c
          cells[idx] = me
          sc = -self.negamax(cells, size, depth - 1, -beta, -alpha, opp, 1)
          cells[idx] = ""
          if sc > iter_best_sc:
            iter_best_sc = sc
            iter_best_rc = (r, c)
          if sc > alpha:
            alpha = sc

        best_rc = iter_best_rc
        best_score = iter_best_sc
        completed_depth = depth
        if abs(best_score) >= MATE_THRESHOLD or time.perf_counter() >= self.deadline - 0.08:
          break
      except SearchTimeout:
        break

    sq = _gm_rc_to_sq(best_rc[0], best_rc[1], size)
    scaled_cp = max(-9999, min(9999, best_score // 40))
    return {
      "move": sq,
      "score": scaled_cp,
      "thought": (
        f"Gemini 4 Neon 五子棋 · 深度 {completed_depth} · 节点 {self.nodes} · "
        f"棋型攻防评估 {scaled_cp:+d} cp -> 落子 {sq}"
      ),
    }


# ==============================================================================
# PERSISTENT INSTANCES & ENTRYPOINTS (Web Studio + UCI/UCCI CLI)
# ==============================================================================

_CHESS = ChessEngine()
_XIANGQI = XiangqiEngine()
_GOMOKU = GomokuEngine()


def choose_move(state: dict) -> dict:
  """
    Main entrypoint invoked by moon-board-ai Web Studio (`tools/web_studio.py`).
    Supports Chess, Xiangqi, and Gomoku with real multi-ply search and Chinese reasoning.
    """
  game = state.get("game", "chess")
  if game == "xiangqi":
    return _XIANGQI.search_best(state, time_budget=DEFAULT_TIME_BUDGET, max_depth=4)
  if game == "gomoku":
    return _GOMOKU.search_best(state, time_budget=DEFAULT_TIME_BUDGET)
  return _CHESS.search_best(state, time_budget=DEFAULT_TIME_BUDGET, max_depth=5)


def _uci_cli_loop() -> None:
  """Allows running `python tools/bots/gemini_4_neon_bot.py` directly inside `tools/ai_duel.py`."""
  current_fen = ""
  legal_moves: List[str] = []
  move_history: List[str] = []
  game_kind = "chess"

  for raw in sys.stdin:
    line = raw.strip()
    if not line:
      continue
    parts = line.split()
    cmd = parts[0]

    if cmd == "uci":
      game_kind = "chess"
      print("id name Gemini 4 Neon Flagship 1.0")
      print("id author Gemini 4 Neon")
      print("option name NeedsLegalMoves type check default true")
      print("uciok", flush=True)
    elif cmd == "ucci":
      game_kind = "xiangqi"
      print("id name Gemini 4 Neon Flagship 1.0")
      print("id author Gemini 4 Neon")
      print("option name NeedsLegalMoves type check default true")
      print("ucciok", flush=True)
    elif cmd == "isready":
      print("readyok", flush=True)
    elif cmd == "position":
      if "moves" in parts:
        m_idx = parts.index("moves")
        move_history = parts[m_idx + 1:]
      else:
        move_history = []
    elif cmd == "fen":
      current_fen = line[4:].strip()
      if current_fen and len(current_fen.split()[0].split("/")) == 10:
        game_kind = "xiangqi"
      elif current_fen:
        game_kind = "chess"
    elif cmd == "legalmoves":
      legal_moves = parts[1:]
    elif cmd == "go":
      if not legal_moves:
        print("bestmove 0000", flush=True)
        continue
      turn = "First"
      if current_fen:
        fparts = current_fen.split()
        if len(fparts) > 1 and fparts[1] == "b":
          turn = "Second"
      state = {
        "game": game_kind,
        "fen": current_fen,
        "moves": move_history,
        "legal_moves": legal_moves,
        "turn": turn,
      }
      res = choose_move(state)
      mv = res.get("move") or legal_moves[0]
      if res.get("thought"):
        print(f"info string {res['thought']}")
      print(f"bestmove {mv}", flush=True)
    elif cmd == "quit":
      break


if __name__ == "__main__":
  _uci_cli_loop()
