#!/usr/bin/env python3
"""
moon-board-ai | Gemini 4 Hydrogen 旗舰三棋博弈引擎 (MIT License)

由 Gemini 4 Hydrogen 独立设计与编写的零第三方依赖纯 Python 高强度三棋 AI 引擎：
  1. 国际象棋 (Chess)：
     - 整数 Zobrist 增量哈希置换表 (TT) + 主变搜索 (PVS) + 期望窗口 (Aspiration Windows)
     - 静态吃子搜索 (Quiescence + Delta Pruning) + 空着裁剪 (NMP) + 晚着缩减 (LMR) + 将军延伸
     - MVV-LVA + 杀手着法 (Killer) + 历史启发 (History Heuristic) + 中心与子力机动性评估 + 马哨兵/兵盾/通路兵
  2. 中国象棋 (Xiangqi)：
     - 完整 9×10 规则引擎（蹩马腿、塞象眼、炮架、九宫、过河兵、将帅照面与将军检测）
     - Zobrist 置换表 + PVS 迭代加深 + 静态吃子搜索 + 车机动性/士象全防线/双兵联动/中炮控制评估 + 布局库
  3. 五子棋 (Gomoku)：
     - 瞬时绝杀识别（连五 / 急防活四双四 / 造活四冲四活三 / 连续冲四 VCF 前瞻试探）
     - 局部候选剪枝 + Zobrist 缓存 + 四方向线型攻防评估 + 迭代加深 PVS 搜索

双接口兼容：
  - `choose_move(state: dict) -> dict`：一键/拖入浏览器工坊可视化逐步对弈
  - 标准 UCI / UCCI 协议 CLI：直接接入 `tools/ai_duel.py` 进行模型间对抗基准测试
"""

from __future__ import annotations

import random
import sys
import time
from typing import Dict, List, Optional, Tuple

INF = 10_000_000
MATE_SCORE = 1_000_000
MATE_BOUND = 900_000
DEFAULT_TIME_BUDGET = 0.95

TT_EXACT = 0
TT_LOWER = 1
TT_UPPER = 2


class _SearchTimeout(Exception):
  """Internal signal thrown when iterative deepening hits time budget."""


# Deterministic PRNG for Zobrist hashing keys (independent seed)
_Z_RNG = random.Random(20260404)


def _rand64() -> int:
  return _Z_RNG.getrandbits(64)


# ==============================================================================
# 1. INTERNATIONAL CHESS ENGINE (Zobrist + PVS + Aspiration + History + Eval)
# ==============================================================================

CH_VAL = {"P": 100, "N": 325, "B": 340, "R": 505, "Q": 930, "K": 20000}
CH_PHASE = {"P": 0, "N": 1, "B": 1, "R": 2, "Q": 4, "K": 0}

CH_SQ_NAMES = tuple(chr(97 + (i & 7)) + str(8 - (i >> 3)) for i in range(64))
CH_NAME_TO_SQ = {name: i for i, name in enumerate(CH_SQ_NAMES)}

CH_PIECES = ("P", "N", "B", "R", "Q", "K", "p", "n", "b", "r", "q", "k")
CH_Z_PIECE = {p: [_rand64() for _ in range(64)] for p in CH_PIECES}
CH_Z_TURN = _rand64()
CH_Z_CASTLE = [_rand64() for _ in range(16)]
CH_Z_EP = [_rand64() for _ in range(65)]  # index 64 => none

# White perspective tables (index 0 = a8 .. 63 = h1)
CH_PST_P_MG = (
  0,0,0,0,0,0,0,0,78,88,90,96,96,90,88,78,26,32,38,50,50,38,32,26,8,12,18,30,30,18,12,8,2,6,14,26,26,14,
  6,2,4,-2,-4,6,6,-4,-2,4,8,12,12,-22,-22,12,12,8,0,0,0,0,0,0,0,0,
)
CH_PST_P_EG = (
  0,0,0,0,0,0,0,0,135,135,135,140,140,135,135,135,78,78,80,85,85,80,78,78,42,42,44,48,48,44,42,42,20,20,
  22,25,25,22,20,20,8,8,8,10,10,8,8,8,4,4,4,4,4,4,4,4,0,0,0,0,0,0,0,0,
)
CH_PST_N = (
  -48,-36,-24,-22,-22,-24,-36,-48,-34,-14,2,8,8,2,-14,-34,-22,6,18,22,22,18,6,-22,-20,8,20,28,28,20,8,
  -20,-20,6,20,28,28,20,6,-20,-22,8,16,20,20,16,8,-22,-34,-18,0,8,8,0,-18,-34,-48,-36,-24,-22,-22,-24,
  -36,-48,
)
CH_PST_B = (
  -18,-10,-10,-10,-10,-10,-10,-18,-10,6,0,2,2,0,6,-10,-10,8,12,16,16,12,8,-10,-10,10,14,18,18,14,10,-10,
  -10,6,16,18,18,16,6,-10,-10,12,14,14,14,14,12,-10,-10,12,4,6,6,4,12,-10,-18,-10,-14,-10,-10,-14,-10,
  -18,
)
CH_PST_R = (
  4,6,10,14,14,10,6,4,18,24,26,28,28,26,24,18,-4,0,4,6,6,4,0,-4,-4,0,4,6,6,4,0,-4,-4,0,4,6,6,4,0,-4,-4,
  0,4,6,6,4,0,-4,-4,0,4,8,8,4,0,-4,0,2,8,14,14,8,2,0,
)
CH_PST_Q = (
  -20,-10,-10,-4,-4,-10,-10,-20,-10,2,6,4,4,6,2,-10,-10,4,8,8,8,8,4,-10,-4,2,6,10,10,6,2,-4,0,2,6,10,10,
  6,2,-4,-10,4,8,8,8,8,4,-10,-10,2,6,4,4,2,2,-10,-20,-10,-10,-4,-4,-10,-10,-20,
)
CH_PST_K_MG = (
  -35,-45,-45,-55,-55,-45,-45,-35,-35,-45,-45,-55,-55,-45,-45,-35,-35,-45,-45,-55,-55,-45,-45,-35,-35,
  -45,-45,-55,-55,-45,-45,-35,-25,-35,-35,-45,-45,-35,-35,-25,-14,-24,-24,-26,-26,-24,-24,-14,18,20,2,
  -4,-4,2,20,18,24,36,14,0,0,12,36,24,
)
CH_PST_K_EG = (
  -45,-30,-20,-14,-14,-20,-30,-45,-24,-10,2,8,8,2,-10,-24,-18,2,18,24,24,18,2,-18,-14,8,24,32,32,24,8,
  -14,-14,8,24,32,32,24,8,-14,-18,2,18,24,24,18,2,-18,-24,-10,2,8,8,2,-10,-24,-45,-30,-20,-14,-14,-20,
  -30,-45,
)


def _flip_64(tbl: Tuple[int, ...]) -> Tuple[int, ...]:
  res = [0] * 64
  for r in range(8):
    for c in range(8):
      res[(7 - r) * 8 + c] = tbl[r * 8 + c]
  return tuple(res)


CH_MG = {
  "P": CH_PST_P_MG, "N": CH_PST_N, "B": CH_PST_B, "R": CH_PST_R, "Q": CH_PST_Q, "K": CH_PST_K_MG,
  "p": _flip_64(CH_PST_P_MG), "n": _flip_64(CH_PST_N), "b": _flip_64(CH_PST_B),
  "r": _flip_64(CH_PST_R), "q": _flip_64(CH_PST_Q), "k": _flip_64(CH_PST_K_MG),
}
CH_EG = {
  "P": CH_PST_P_EG, "N": CH_PST_N, "B": CH_PST_B, "R": CH_PST_R, "Q": CH_PST_Q, "K": CH_PST_K_EG,
  "p": _flip_64(CH_PST_P_EG), "n": _flip_64(CH_PST_N), "b": _flip_64(CH_PST_B),
  "r": _flip_64(CH_PST_R), "q": _flip_64(CH_PST_Q), "k": _flip_64(CH_PST_K_EG),
}

# Hydrogen prefers dynamic tactical lines
CH_BOOK: Dict[Tuple[str, ...], List[Tuple[str, str]]] = {
  (): [("d2d4", "后翼兵控制中心 (Hydrogen 开局)"), ("e2e4", "王兵积极推进"), ("c2c4", "英国式侧翼施压")],
  ("e2e4",): [("c7c5", "西西里防御 · 积极反夺主动权"), ("e7e5", "开放对攻中心"), ("c7c6", "卡罗-康坚实反击")],
  ("d2d4",): [("g8f6", "印度防御 · 灵动控制中心"), ("d7d5", "对称稳固中心")],
  ("g1f3",): [("g8f6", "灵活对称出子"), ("d7d5", "抢占中心要点")],
  ("c2c4",): [("g8f6", "控制 e4 关键格"), ("e7e5", "反西西里主动反击")],
  ("e2e4", "e7e5"): [("g1f3", "王马攻兵先手")],
  ("e2e4", "e7e5", "g1f3"): [("b8c6", "固兵争先")],
  ("e2e4", "e7e5", "g1f3", "b8c6"): [("f1c4", "意大利锐利出象"), ("f1b5", "西班牙长线压制")],
  ("e2e4", "e7e5", "g1f3", "b8c6", "f1c4"): [("g8f6", "双马对攻"), ("f8c5", "经典意大利")],
  ("e2e4", "c7c5"): [("g1f3", "开放西西里准备反冲")],
  ("e2e4", "c7c5", "g1f3"): [("b8c6", "西西里加速争控 d4"), ("d7d6", "纳道尔夫基础")],
  ("d2d4", "d7d5"): [("c2c4", "后翼弃兵争控 c5/e4")],
  ("d2d4", "g8f6"): [("c2c4", "压制后翼并扩张空间")],
  ("d2d4", "g8f6", "c2c4"): [("g7g6", "王翼印度堡垒反击"), ("e7e6", "尼姆佐尼防架构")],
}

CH_N_OFF = ((-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1))
CH_K_OFF = ((-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1))
CH_B_DIRS = ((-1, -1), (-1, 1), (1, -1), (1, 1))
CH_R_DIRS = ((-1, 0), (1, 0), (0, -1), (0, 1))
CH_Q_DIRS = CH_B_DIRS + CH_R_DIRS

CH_N_TBL = tuple(
  tuple((r + dr) * 8 + (c + dc) for dr, dc in CH_N_OFF if 0 <= r + dr < 8 and 0 <= c + dc < 8)
  for r in range(8) for c in range(8)
)
CH_K_TBL = tuple(
  tuple((r + dr) * 8 + (c + dc) for dr, dc in CH_K_OFF if 0 <= r + dr < 8 and 0 <= c + dc < 8)
  for r in range(8) for c in range(8)
)


def _ch_rays(dirs: Tuple[Tuple[int, int], ...]) -> Tuple[Tuple[Tuple[int, ...], ...], ...]:
  table = []
  for sq in range(64):
    r0, c0 = divmod(sq, 8)
    sq_rays = []
    for dr, dc in dirs:
      ray = []
      r, c = r0 + dr, c0 + dc
      while 0 <= r < 8 and 0 <= c < 8:
        ray.append(r * 8 + c)
        r += dr
        c += dc
      if ray:
        sq_rays.append(tuple(ray))
    table.append(tuple(sq_rays))
  return tuple(table)


CH_R_RAYS = _ch_rays(CH_R_DIRS)
CH_B_RAYS = _ch_rays(CH_B_DIRS)
CH_Q_RAYS = _ch_rays(CH_Q_DIRS)


class HydrogenChessEngine:
  """Gemini 4 Hydrogen Chess Engine: Zobrist TT + PVS + Aspiration + History + Mobility Eval."""

  def __init__(self) -> None:
    self.tt: Dict[int, Tuple[int, int, int, Optional[Tuple[int, int, str]]]] = {}
    self.killers: Dict[int, List[Tuple[int, int, str]]] = {}
    self.history: Dict[Tuple[str, int], int] = {}
    self.nodes = 0
    self.qnodes = 0
    self.deadline = 0.0
    self.tick = 0

  @staticmethod
  def parse_state(state: dict) -> Tuple[List[str], bool, int, int]:
    fen = (state.get("fen") or "").strip()
    if fen:
      parts = fen.split()
      board = [""] * 64
      idx = 0
      for row in parts[0].split("/"):
        for ch in row:
          if ch.isdigit():
            idx += int(ch)
          else:
            board[idx] = ch
            idx += 1
      wtm = (parts[1] == "w") if len(parts) > 1 else (state.get("turn") == "First")
      castle_s = parts[2] if len(parts) > 2 else "-"
      cmask = (1 if "K" in castle_s else 0) | (2 if "Q" in castle_s else 0) | (4 if "k" in castle_s else 0) | (8 if "q" in castle_s else 0)
      ep_s = parts[3] if len(parts) > 3 else "-"
      return board, wtm, cmask, CH_NAME_TO_SQ.get(ep_s, -1)
    return list(state.get("cells") or [""] * 64), state.get("turn", "First") == "First", 0, -1

  @staticmethod
  def hash_board(board: List[str], wtm: bool, cmask: int, ep_sq: int) -> int:
    h = CH_Z_CASTLE[cmask & 15] ^ CH_Z_EP[ep_sq if 0 <= ep_sq < 64 else 64]
    if wtm:
      h ^= CH_Z_TURN
    for sq, p in enumerate(board):
      if p:
        h ^= CH_Z_PIECE[p][sq]
    return h

  @staticmethod
  def is_attacked(board: List[str], sq: int, by_white: bool) -> bool:
    r, c = divmod(sq, 8)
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

    for t in CH_N_TBL[sq]:
      if board[t] == wn:
        return True
    for t in CH_K_TBL[sq]:
      if board[t] == wk:
        return True
    for ray in CH_R_RAYS[sq]:
      for t in ray:
        p = board[t]
        if p:
          if p == wr or p == wq:
            return True
          break
    for ray in CH_B_RAYS[sq]:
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
    self, board: List[str], wtm: bool, cmask: int, ep_sq: int, caps_only: bool = False
  ) -> List[Tuple[int, int, str]]:
    moves: List[Tuple[int, int, str]] = []
    for sq, p in enumerate(board):
      if not p or (p.isupper() != wtm):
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
            if not caps_only:
              moves.append((sq, fwd, "n"))
          elif not caps_only:
            moves.append((sq, fwd, ""))
            if r == start_r and not board[fwd + step]:
              moves.append((sq, fwd + step, ""))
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
        for t in CH_N_TBL[sq]:
          tp = board[t]
          if not tp:
            if not caps_only:
              moves.append((sq, t, ""))
          elif tp.isupper() != wtm:
            moves.append((sq, t, ""))
      elif kind == "K":
        for t in CH_K_TBL[sq]:
          tp = board[t]
          if not tp:
            if not caps_only:
              moves.append((sq, t, ""))
          elif tp.isupper() != wtm:
            moves.append((sq, t, ""))
        if not caps_only:
          if wtm and sq == 60:
            if (cmask & 1) and not board[61] and not board[62] and board[63] == "R":
              if not (self.is_attacked(board, 60, False) or self.is_attacked(board, 61, False) or self.is_attacked(board, 62, False)):
                moves.append((60, 62, ""))
            if (cmask & 2) and not board[59] and not board[58] and not board[57] and board[56] == "R":
              if not (self.is_attacked(board, 60, False) or self.is_attacked(board, 59, False) or self.is_attacked(board, 58, False)):
                moves.append((60, 58, ""))
          elif (not wtm) and sq == 4:
            if (cmask & 4) and not board[5] and not board[6] and board[7] == "r":
              if not (self.is_attacked(board, 4, True) or self.is_attacked(board, 5, True) or self.is_attacked(board, 6, True)):
                moves.append((4, 6, ""))
            if (cmask & 8) and not board[3] and not board[2] and not board[1] and board[0] == "r":
              if not (self.is_attacked(board, 4, True) or self.is_attacked(board, 3, True) or self.is_attacked(board, 2, True)):
                moves.append((4, 2, ""))
      else:
        rays = CH_R_RAYS[sq] if kind == "R" else (CH_B_RAYS[sq] if kind == "B" else CH_Q_RAYS[sq])
        for ray in rays:
          for t in ray:
            tp = board[t]
            if not tp:
              if not caps_only:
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
    fr, to, promo = mv
    piece = board[fr]
    captured = board[to]
    ep_csq = -1
    ep_cp = ""
    if piece.upper() == "P" and to == ep_sq and not captured:
      ep_csq = to + 8 if wtm else to - 8
      ep_cp = board[ep_csq]
      board[ep_csq] = ""

    board[fr] = ""
    board[to] = (promo.upper() if wtm else promo.lower()) if promo else piece

    if piece == "K" and fr == 60:
      if to == 62:
        board[63], board[61] = "", "R"
      elif to == 58:
        board[56], board[59] = "", "R"
    elif piece == "k" and fr == 4:
      if to == 6:
        board[7], board[5] = "", "r"
      elif to == 2:
        board[0], board[3] = "", "r"

    new_cm = cmask
    if fr == 60 or to == 60:
      new_cm &= ~3
    if fr == 4 or to == 4:
      new_cm &= ~12
    if fr == 63 or to == 63:
      new_cm &= ~1
    if fr == 56 or to == 56:
      new_cm &= ~2
    if fr == 7 or to == 7:
      new_cm &= ~4
    if fr == 0 or to == 0:
      new_cm &= ~8

    new_ep = -1
    if piece == "P" and fr - to == 16:
      new_ep = fr - 8
    elif piece == "p" and to - fr == 16:
      new_ep = fr + 8

    return captured, new_cm, new_ep, ep_csq, ep_cp

  @staticmethod
  def unmake_move(
    board: List[str], mv: Tuple[int, int, str], wtm: bool, cap: str, ep_csq: int, ep_cp: str
  ) -> None:
    fr, to, promo = mv
    piece = ("P" if wtm else "p") if promo else board[to]
    board[fr] = piece
    board[to] = cap
    if ep_csq >= 0:
      board[ep_csq] = ep_cp
    if piece == "K" and fr == 60:
      if to == 62:
        board[61], board[63] = "", "R"
      elif to == 58:
        board[59], board[56] = "", "R"
    elif piece == "k" and fr == 4:
      if to == 6:
        board[5], board[7] = "", "r"
      elif to == 2:
        board[3], board[0] = "", "r"

  def evaluate(self, board: List[str], wtm: bool) -> int:
    mg = eg = phase = 0
    wb = bb = 0
    wp_f = [0] * 8
    bp_f = [0] * 8
    wps: List[int] = []
    bps: List[int] = []
    wrs: List[int] = []
    brs: List[int] = []
    wks = bks = -1

    for sq, p in enumerate(board):
      if not p:
        continue
      k = p.upper()
      v = CH_VAL[k]
      phase += CH_PHASE[k]
      if p.isupper():
        mg += v + CH_MG[p][sq]
        eg += v + CH_EG[p][sq]
        if k == "B":
          wb += 1
          # Light pseudo-mobility for bishops
          mob = 0
          for ray in CH_B_RAYS[sq]:
            for t in ray:
              mob += 1
              if board[t]:
                break
          mg += (mob - 6) * 4
          eg += (mob - 6) * 4
        elif k == "R":
          wrs.append(sq)
          if (sq >> 3) == 1:
            mg += 18
            eg += 28
        elif k == "P":
          wp_f[sq & 7] += 1
          wps.append(sq)
        elif k == "N":
          r, c = divmod(sq, 8)
          if r in (2, 3) and 2 <= c <= 5:
            mg += 16  # Centralized knight outpost bonus
        elif k == "K":
          wks = sq
      else:
        mg -= v + CH_MG[p][sq]
        eg -= v + CH_EG[p][sq]
        if k == "B":
          bb += 1
          mob = 0
          for ray in CH_B_RAYS[sq]:
            for t in ray:
              mob += 1
              if board[t]:
                break
          mg -= (mob - 6) * 4
          eg -= (mob - 6) * 4
        elif k == "R":
          brs.append(sq)
          if (sq >> 3) == 6:
            mg -= 18
            eg -= 28
        elif k == "P":
          bp_f[sq & 7] += 1
          bps.append(sq)
        elif k == "N":
          r, c = divmod(sq, 8)
          if r in (4, 5) and 2 <= c <= 5:
            mg -= 16
        elif k == "K":
          bks = sq

    if wb >= 2:
      mg += 34
      eg += 50
    if bb >= 2:
      mg -= 34
      eg -= 50

    for f in range(8):
      if wp_f[f] > 1:
        mg -= 14 * (wp_f[f] - 1)
        eg -= 18 * (wp_f[f] - 1)
      if bp_f[f] > 1:
        mg += 14 * (bp_f[f] - 1)
        eg += 18 * (bp_f[f] - 1)
      # Isolated pawns penalty
      if wp_f[f] > 0 and (f == 0 or wp_f[f - 1] == 0) and (f == 7 or wp_f[f + 1] == 0):
        mg -= 12 * wp_f[f]
        eg -= 14 * wp_f[f]
      if bp_f[f] > 0 and (f == 0 or bp_f[f - 1] == 0) and (f == 7 or bp_f[f + 1] == 0):
        mg += 12 * bp_f[f]
        eg += 14 * bp_f[f]

    passed_b = (0, 12, 20, 34, 58, 98, 155, 0)
    for sq in wps:
      r, f = divmod(sq, 8)
      blocked = False
      for bf in range(max(0, f - 1), min(7, f + 1) + 1):
        if bp_f[bf]:
          for br in range(1, r):
            if board[br * 8 + bf] == "p":
              blocked = True
              break
          if blocked:
            break
      if not blocked:
        adv = 7 - r
        mg += passed_b[adv] // 2
        eg += passed_b[adv]

    for sq in bps:
      r, f = divmod(sq, 8)
      blocked = False
      for wf in range(max(0, f - 1), min(7, f + 1) + 1):
        if wp_f[wf]:
          for wr in range(r + 1, 7):
            if board[wr * 8 + wf] == "P":
              blocked = True
              break
          if blocked:
            break
      if not blocked:
        mg -= passed_b[r] // 2
        eg -= passed_b[r]

    for sq in wrs:
      f = sq & 7
      if wp_f[f] == 0:
        mg += 24 if bp_f[f] == 0 else 12
        eg += 16 if bp_f[f] == 0 else 8
    for sq in brs:
      f = sq & 7
      if bp_f[f] == 0:
        mg -= 24 if wp_f[f] == 0 else 12
        eg -= 16 if wp_f[f] == 0 else 8

    if phase > 10:
      if wks in (62, 63):
        for s in (53, 54, 55):
          if board[s] == "P":
            mg += 11
      elif wks in (57, 58):
        for s in (48, 49, 50):
          if board[s] == "P":
            mg += 11
      if bks in (6, 7):
        for s in (13, 14, 15):
          if board[s] == "p":
            mg -= 11
      elif bks in (1, 2):
        for s in (8, 9, 10):
          if board[s] == "p":
            mg -= 11

    # Subtle tempo bonus for side to move
    w_phase = min(24, phase)
    score = (mg * w_phase + eg * (24 - w_phase)) // 24
    return (score + 8) if wtm else (-score + 8)

  def _order_score(
    self, board: List[str], mv: Tuple[int, int, str], tt_mv: Optional[Tuple[int, int, str]], ply: int
  ) -> int:
    if mv == tt_mv:
      return 4_000_000
    fr, to, promo = mv
    cap = board[to]
    if cap:
      att = board[fr]
      return 2_000_000 + CH_VAL.get(cap.upper(), 100) * 16 - CH_VAL.get(att.upper(), 100)
    if promo:
      return 1_800_000 + CH_VAL.get(promo.upper(), 900)
    ks = self.killers.get(ply)
    if ks and mv in ks:
      return 900_000
    att = board[fr]
    h = self.history.get((att, to), 0)
    return h + (CH_MG[att][to] - CH_MG[att][fr] if att else 0)

  def _poll_time(self) -> None:
    self.tick += 1
    if (self.tick & 511) == 0 and time.perf_counter() >= self.deadline:
      raise _SearchTimeout()

  def quiesce(
    self, board: List[str], alpha: int, beta: int, wtm: bool, cmask: int, ep_sq: int, qply: int
  ) -> int:
    self._poll_time()
    self.qnodes += 1
    stand = self.evaluate(board, wtm)
    if stand >= beta:
      return beta
    if stand > alpha:
      alpha = stand
    if qply >= 6:
      return alpha

    caps = self.generate_moves(board, wtm, cmask, ep_sq, caps_only=True)
    caps.sort(key=lambda m: self._order_score(board, m, None, 99), reverse=True)
    for mv in caps:
      cap = board[mv[1]]
      if cap and not mv[2] and stand + CH_VAL.get(cap.upper(), 100) + 170 < alpha:
        continue
      captured, ncm, nep, ep_csq, ep_cp = self.make_move(board, mv, wtm, cmask, ep_sq)
      ksq = self.find_king(board, wtm)
      if ksq < 0 or self.is_attacked(board, ksq, not wtm):
        self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)
        continue
      sc = -self.quiesce(board, -beta, -alpha, not wtm, ncm, nep, qply + 1)
      self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)
      if sc >= beta:
        return beta
      if sc > alpha:
        alpha = sc
    return alpha

  def pvs(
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
    self._poll_time()
    self.nodes += 1

    ksq = self.find_king(board, wtm)
    if ksq < 0:
      return -MATE_SCORE + ply
    in_check = self.is_attacked(board, ksq, not wtm)
    if in_check and ply < 10:
      depth += 1

    if depth <= 0:
      return self.quiesce(board, alpha, beta, wtm, cmask, ep_sq, 0)

    h = self.hash_board(board, wtm, cmask, ep_sq)
    tt_ent = self.tt.get(h)
    tt_mv: Optional[Tuple[int, int, str]] = None
    if tt_ent is not None:
      td, tf, ts, tm = tt_ent
      tt_mv = tm
      if td >= depth and ply > 0:
        if tf == TT_EXACT:
          return ts
        if tf == TT_LOWER and ts >= beta:
          return ts
        if tf == TT_UPPER and ts <= alpha:
          return ts

    if allow_null and not in_check and depth >= 3 and ply > 0:
      has_major = any((p in "NBRQ" if wtm else p in "nbrq") for p in board if p)
      if has_major:
        null_sc = -self.pvs(
          board, depth - 3, -beta, -beta + 1, not wtm, cmask, -1, ply + 1, allow_null=False
        )
        if null_sc >= beta:
          return beta

    pseudo = self.generate_moves(board, wtm, cmask, ep_sq, caps_only=False)
    pseudo.sort(key=lambda m: self._order_score(board, m, tt_mv, ply), reverse=True)

    orig_alpha = alpha
    best_sc = -INF
    best_mv: Optional[Tuple[int, int, str]] = None
    legal_n = 0

    for idx, mv in enumerate(pseudo):
      att_piece = board[mv[0]]
      captured, ncm, nep, ep_csq, ep_cp = self.make_move(board, mv, wtm, cmask, ep_sq)
      mk = self.find_king(board, wtm)
      if mk < 0 or self.is_attacked(board, mk, not wtm):
        self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)
        continue
      legal_n += 1

      is_quiet = (not captured) and (not mv[2]) and (ep_csq < 0)
      if legal_n == 1:
        sc = -self.pvs(board, depth - 1, -beta, -alpha, not wtm, ncm, nep, ply + 1)
      else:
        red = 1 if (depth >= 3 and idx >= 4 and is_quiet and not in_check) else 0
        sc = -self.pvs(board, depth - 1 - red, -alpha - 1, -alpha, not wtm, ncm, nep, ply + 1)
        if sc > alpha and (red > 0 or sc < beta):
          sc = -self.pvs(board, depth - 1, -beta, -alpha, not wtm, ncm, nep, ply + 1)

      self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)

      if sc > best_sc:
        best_sc = sc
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
          if att_piece:
            key_h = (att_piece, mv[1])
            self.history[key_h] = min(400_000, self.history.get(key_h, 0) + depth * depth * 12)
        break

    if legal_n == 0:
      return (-MATE_SCORE + ply) if in_check else 0

    flag = TT_EXACT if (best_sc > orig_alpha and best_sc < beta) else (TT_UPPER if best_sc <= orig_alpha else TT_LOWER)
    if len(self.tt) > 120_000:
      self.tt.clear()
    self.tt[h] = (depth, flag, best_sc, best_mv)
    return best_sc

  def extract_pv(self, board: List[str], wtm: bool, cmask: int, ep_sq: int, max_len: int = 6) -> List[str]:
    pv: List[str] = []
    b = list(board)
    seen = set()
    for _ in range(max_len):
      h = self.hash_board(b, wtm, cmask, ep_sq)
      if h in seen:
        break
      seen.add(h)
      ent = self.tt.get(h)
      if not ent or not ent[3]:
        break
      mv = ent[3]
      pv.append(CH_SQ_NAMES[mv[0]] + CH_SQ_NAMES[mv[1]] + mv[2])
      _, cmask, ep_sq, _, _ = self.make_move(b, mv, wtm, cmask, ep_sq)
      wtm = not wtm
    return pv

  def search_best(self, state: dict, time_budget: float = DEFAULT_TIME_BUDGET, max_depth: int = 5) -> dict:
    legal_strs = list(state.get("legal_moves") or [])
    if not legal_strs:
      return {"move": "", "score": 0, "thought": "无合法走法"}
    if len(legal_strs) == 1:
      return {"move": legal_strs[0], "score": 0, "thought": f"唯一合法走法 -> {legal_strs[0]}"}

    moves_hist = tuple(state.get("moves") or [])
    fen = (state.get("fen") or "").strip()
    is_std = fen.startswith("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR")
    board, wtm, cmask, ep_sq = self.parse_state(state)
    piece_count = sum(1 for p in board if p)
    if ((len(moves_hist) == 0 and is_std) or (0 < len(moves_hist) <= 6 and piece_count >= 30)) and moves_hist in CH_BOOK:
      valid = [(m, note) for m, note in CH_BOOK[moves_hist] if m in legal_strs]
      if valid:
        mv, note = random.choice(valid)
        return {
          "move": mv,
          "score": 25 if state.get("turn") == "First" else -15,
          "thought": f"Gemini 4 Hydrogen 开局库：{note} -> {mv}",
        }

    root_moves: List[Tuple[int, int, str]] = []
    for s in legal_strs:
      if len(s) >= 4 and s[:2] in CH_NAME_TO_SQ and s[2:4] in CH_NAME_TO_SQ:
        root_moves.append((CH_NAME_TO_SQ[s[:2]], CH_NAME_TO_SQ[s[2:4]], s[4:].lower()))
    if not root_moves:
      return {"move": legal_strs[0], "score": 0, "thought": f"落子 {legal_strs[0]}"}

    recent_back = ""
    if len(moves_hist) >= 2 and len(moves_hist[-2]) == 4:
      recent_back = moves_hist[-2][2:4] + moves_hist[-2][:2]

    self.nodes = 0
    self.qnodes = 0
    self.tick = 0
    self.killers.clear()
    if len(self.history) > 8000:
      self.history.clear()
    self.deadline = time.perf_counter() + time_budget

    best_mv = root_moves[0]
    best_sc = 0
    done_depth = 0
    root_h = self.hash_board(board, wtm, cmask, ep_sq)

    for depth in range(1, max_depth + 1):
      try:
        ent = self.tt.get(root_h)
        tt_mv = ent[3] if ent else best_mv
        root_moves.sort(key=lambda m: self._order_score(board, m, tt_mv, 0), reverse=True)

        # Aspiration window around previous score for depth >= 3
        if depth >= 3 and abs(best_sc) < MATE_BOUND:
          alpha = best_sc - 65
          beta = best_sc + 65
        else:
          alpha = -INF
          beta = INF

        while True:
          cur_alpha = alpha
          iter_best_mv = root_moves[0]
          iter_best_sc = -INF
          for idx, mv in enumerate(root_moves):
            captured, ncm, nep, ep_csq, ep_cp = self.make_move(board, mv, wtm, cmask, ep_sq)
            if idx == 0:
              sc = -self.pvs(board, depth - 1, -beta, -cur_alpha, not wtm, ncm, nep, 1)
            else:
              sc = -self.pvs(board, depth - 1, -cur_alpha - 1, -cur_alpha, not wtm, ncm, nep, 1)
              if sc > cur_alpha and sc < beta:
                sc = -self.pvs(board, depth - 1, -beta, -cur_alpha, not wtm, ncm, nep, 1)
            self.unmake_move(board, mv, wtm, captured, ep_csq, ep_cp)

            mv_s = CH_SQ_NAMES[mv[0]] + CH_SQ_NAMES[mv[1]] + mv[2]
            if mv_s == recent_back and 40 < sc < MATE_BOUND:
              sc -= 28

            if sc > iter_best_sc:
              iter_best_sc = sc
              iter_best_mv = mv
            if sc > cur_alpha:
              cur_alpha = sc

          if iter_best_sc <= alpha and alpha > -INF:
            alpha = -INF
          elif iter_best_sc >= beta and beta < INF:
            beta = INF
          else:
            best_mv = iter_best_mv
            best_sc = iter_best_sc
            done_depth = depth
            self.tt[root_h] = (depth, TT_EXACT, best_sc, best_mv)
            break

        if abs(best_sc) >= MATE_BOUND or time.perf_counter() >= self.deadline - 0.08:
          break
      except _SearchTimeout:
        break

    best_str = CH_SQ_NAMES[best_mv[0]] + CH_SQ_NAMES[best_mv[1]] + best_mv[2]
    if best_str not in legal_strs:
      best_str = legal_strs[0]

    pv = self.extract_pv(board, wtm, cmask, ep_sq, max_len=6)
    pv_text = " ".join(pv) if pv else best_str
    if best_sc >= MATE_BOUND:
      mate_in = max(1, (MATE_SCORE - best_sc + 1) // 2)
      sc_desc = f"强制杀棋 Mate +{mate_in}"
    elif best_sc <= -MATE_BOUND:
      mate_in = max(1, (MATE_SCORE + best_sc + 1) // 2)
      sc_desc = f"危机防守 Mate -{mate_in}"
    else:
      sc_desc = f"{best_sc:+d} cp"

    return {
      "move": best_str,
      "score": max(-9999, min(9999, best_sc)),
      "thought": (
        f"Gemini 4 Hydrogen 国际象棋 · 深度 {done_depth} (PVS) · 节点 {self.nodes}+{self.qnodes}q · "
        f"评估 {sc_desc} · 主变: {pv_text}"
      ),
    }


# ==============================================================================
# 2. CHINESE CHESS (XIANGQI) ENGINE
# ==============================================================================

XQ_MAT = {"K": 20000, "R": 910, "C": 465, "N": 425, "B": 215, "A": 215, "P": 100}
XQ_SQ_NAMES = tuple(chr(97 + (i % 9)) + str(9 - (i // 9)) for i in range(90))
XQ_NAME_TO_SQ = {name: i for i, name in enumerate(XQ_SQ_NAMES)}

XQ_PIECES = ("P", "A", "B", "N", "C", "R", "K", "p", "a", "b", "n", "c", "r", "k")
XQ_Z_PIECE = {p: [_rand64() for _ in range(90)] for p in XQ_PIECES}
XQ_Z_TURN = _rand64()

XQ_PST_P = (
  0,0,0,0,0,0,0,0,0,92,114,134,155,166,155,134,114,92,92,122,148,178,190,178,148,122,92,86,112,138,162,
  174,162,138,112,86,66,86,108,122,134,122,108,86,66,6,0,14,0,20,0,14,0,6,0,0,4,0,8,0,4,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
)
XQ_PST_R = (
  14,20,18,26,22,26,18,20,14,22,28,26,36,32,36,26,28,22,16,24,24,32,28,32,24,24,16,12,18,18,26,22,26,18,
  18,12,10,16,16,24,20,24,16,16,10,8,14,14,22,18,22,14,14,8,6,12,12,20,14,20,12,12,6,4,10,10,18,12,18,
  10,10,4,6,12,12,18,10,18,12,12,6,-6,6,8,16,10,16,8,6,-6,
)
XQ_PST_N = (
  -8,4,12,14,10,14,12,4,-8,2,14,22,28,20,28,22,14,2,4,18,28,34,36,34,28,18,4,2,16,26,30,34,30,26,16,2,0,
  14,22,26,28,26,22,14,0,-2,10,18,22,24,22,18,10,-2,-4,6,14,16,18,16,14,6,-4,-6,4,12,14,12,14,12,4,-6,
  -8,0,6,6,0,6,6,0,-8,-14,-6,0,0,-4,0,0,-6,-14,
)
XQ_PST_C = (
  6,8,6,4,2,4,6,8,6,8,10,10,14,18,14,10,10,8,6,10,12,16,24,16,12,10,6,4,8,10,14,22,14,10,8,4,4,6,8,12,
  20,12,8,6,4,2,6,8,12,22,12,8,6,2,4,8,10,14,26,14,10,8,4,6,12,12,16,32,16,12,12,6,2,6,6,8,18,8,6,6,2,0,
  2,4,6,8,6,4,2,0,
)
XQ_PST_K = (
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-4,-2,-4,0,0,0,0,0,0,2,6,2,0,0,0,0,0,0,8,14,8,0,0,0,
)
XQ_PST_GUARD = tuple(0 for _ in range(90))


def _flip_90(tbl: Tuple[int, ...]) -> Tuple[int, ...]:
  out = [0] * 90
  for r in range(10):
    for c in range(9):
      out[(9 - r) * 9 + c] = tbl[r * 9 + c]
  return tuple(out)


XQ_PST = {
  "P": XQ_PST_P, "R": XQ_PST_R, "N": XQ_PST_N, "C": XQ_PST_C, "K": XQ_PST_K,
  "A": XQ_PST_GUARD, "B": XQ_PST_GUARD,
  "p": _flip_90(XQ_PST_P), "r": _flip_90(XQ_PST_R), "n": _flip_90(XQ_PST_N),
  "c": _flip_90(XQ_PST_C), "k": _flip_90(XQ_PST_K),
  "a": XQ_PST_GUARD, "b": XQ_PST_GUARD,
}

XQ_BOOK: Dict[Tuple[str, ...], List[Tuple[str, str]]] = {
  (): [("b2e2", "左翼当头炮 (Hydrogen 急攻)"), ("h2e2", "右翼当头炮"), ("g3g4", "进七兵仙人指路")],
  ("h2e2",): [("b9c7", "屏风马左马"), ("h9g7", "屏风马右马"), ("b7e7", "反架顺炮")],
  ("b2e2",): [("h9g7", "屏风马右马"), ("b9c7", "屏风马左马"), ("h7e7", "顺炮急战")],
  ("c3c4",): [("g6g5", "对挺卒争先"), ("b7e7", "卒底炮")],
  ("c0e2",): [("b7e7", "过宫炮/中炮反击"), ("h9g7", "起马稳阵")],
  ("b2e2", "h9g7"): [("b0c2", "左正马护翼")],
  ("h2e2", "b9c7"): [("h0g2", "右正马抢攻")],
}

XQ_HORSE = ((-2, -1, -1, 0), (-2, 1, -1, 0), (2, -1, 1, 0), (2, 1, 1, 0), (-1, -2, 0, -1), (1, -2, 0, -1), (-1, 2, 0, 1), (1, 2, 0, 1))
XQ_ELEPHANT = ((-2, -2, -1, -1), (-2, 2, -1, 1), (2, -2, 1, -1), (2, 2, 1, 1))
XQ_ORTHO = ((-1, 0), (1, 0), (0, -1), (0, 1))
XQ_DIAG = ((-1, -1), (-1, 1), (1, -1), (1, 1))


class HydrogenXiangqiEngine:
  """Gemini 4 Hydrogen Chinese Chess Engine: Zobrist TT + PVS + Guard-Synergy Eval."""

  def __init__(self) -> None:
    self.tt: Dict[int, Tuple[int, int, int, Optional[Tuple[int, int]]]] = {}
    self.killers: Dict[int, List[Tuple[int, int]]] = {}
    self.history: Dict[Tuple[str, int], int] = {}
    self.nodes = 0
    self.qnodes = 0
    self.deadline = 0.0
    self.tick = 0

  @staticmethod
  def parse_state(state: dict) -> Tuple[List[str], bool]:
    alias = {"H": "N", "h": "n", "E": "B", "e": "b"}
    cells = state.get("cells")
    if cells and len(cells) == 90:
      return [alias.get(c, c) for c in cells], state.get("turn", "First") == "First"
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
            board[idx] = alias.get(ch, ch)
            idx += 1
      return board, ((parts[1] in ("w", "r")) if len(parts) > 1 else (state.get("turn") == "First"))
    return board, True

  @staticmethod
  def hash_board(board: List[str], rtm: bool) -> int:
    h = XQ_Z_TURN if rtm else 0
    for sq, p in enumerate(board):
      if p:
        h ^= XQ_Z_PIECE[p][sq]
    return h

  @staticmethod
  def is_in_check(board: List[str], red: bool) -> bool:
    k_char = "K" if red else "k"
    ksq = -1
    for r in (range(7, 10) if red else range(0, 3)):
      for c in range(3, 6):
        if board[r * 9 + c] == k_char:
          ksq = r * 9 + c
          break
    if ksq < 0:
      return True
    kr, kc = divmod(ksq, 9)
    opp_r, opp_c, opp_n, opp_p, opp_k = ("r", "c", "n", "p", "k") if red else ("R", "C", "N", "P", "K")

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

    for dr, dc, _, _ in XQ_HORSE:
      nr, nc = kr + dr, kc + dc
      if 0 <= nr < 10 and 0 <= nc < 9 and board[nr * 9 + nc] == opp_n:
        lr = nr - (1 if dr > 1 else (-1 if dr < -1 else 0))
        lc = nc - (1 if dc > 1 else (-1 if dc < -1 else 0))
        if not board[lr * 9 + lc]:
          return True

    if red and kr > 0 and board[(kr - 1) * 9 + kc] == opp_p:
      return True
    if (not red) and kr < 9 and board[(kr + 1) * 9 + kc] == opp_p:
      return True
    if kc > 0 and board[kr * 9 + kc - 1] == opp_p:
      return True
    if kc < 8 and board[kr * 9 + kc + 1] == opp_p:
      return True
    return False

  def generate_moves(self, board: List[str], rtm: bool, caps_only: bool = False) -> List[Tuple[int, int]]:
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
              if not caps_only:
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
                if not caps_only:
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
        for dr, dc, lr, lc in XQ_HORSE:
          nr, nc = r + dr, c + dc
          if 0 <= nr < 10 and 0 <= nc < 9 and not board[(r + lr) * 9 + (c + lc)]:
            t = nr * 9 + nc
            tp = board[t]
            if not tp:
              if not caps_only:
                moves.append((sq, t))
            elif tp.isupper() != rtm:
              moves.append((sq, t))
      elif kind == "B":
        for dr, dc, er, ec in XQ_ELEPHANT:
          nr, nc = r + dr, c + dc
          if 0 <= nr < 10 and 0 <= nc < 9:
            if (rtm and nr < 5) or ((not rtm) and nr > 4):
              continue
            if not board[(r + er) * 9 + (c + ec)]:
              t = nr * 9 + nc
              tp = board[t]
              if not tp:
                if not caps_only:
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
              if not caps_only:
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
              if not caps_only:
                moves.append((sq, t))
            elif tp.isupper() != rtm:
              moves.append((sq, t))
      elif kind == "P":
        fwd_r = r - 1 if rtm else r + 1
        crossed = (r <= 4) if rtm else (r >= 5)
        if 0 <= fwd_r < 10:
          t = fwd_r * 9 + c
          tp = board[t]
          if not tp:
            if not caps_only:
              moves.append((sq, t))
          elif tp.isupper() != rtm:
            moves.append((sq, t))
        if crossed:
          for nc in (c - 1, c + 1):
            if 0 <= nc < 9:
              t = r * 9 + nc
              tp = board[t]
              if not tp:
                if not caps_only:
                  moves.append((sq, t))
              elif tp.isupper() != rtm:
                moves.append((sq, t))
    return moves

  @staticmethod
  def evaluate(board: List[str], rtm: bool) -> int:
    sc = 0
    ra = rb = ba = bb = rc = bc = 0
    for sq, p in enumerate(board):
      if not p:
        continue
      v = XQ_MAT[p.upper()] + XQ_PST[p][sq]
      if p.isupper():
        sc += v
        if p == "A":
          ra += 1
        elif p == "B":
          rb += 1
        elif p == "R":
          # Chariot open-file / rib bonus
          c = sq % 9
          if c in (2, 3, 5, 6):
            sc += 12
          rc += 1
      else:
        sc -= v
        if p == "a":
          ba += 1
        elif p == "b":
          bb += 1
        elif p == "r":
          c = sq % 9
          if c in (2, 3, 5, 6):
            sc -= 12
          bc += 1

    # Full defender bonus (士象全)
    if ra == 2 and rb == 2:
      sc += 45
    if ba == 2 and bb == 2:
      sc -= 45
    # Paired chariot synergy
    if rc == 2:
      sc += 28
    if bc == 2:
      sc -= 28

    return (sc + 8) if rtm else (-sc + 8)

  def _order_score(self, board: List[str], mv: Tuple[int, int], tt_mv: Optional[Tuple[int, int]], ply: int) -> int:
    if mv == tt_mv:
      return 4_000_000
    fr, to = mv
    cap = board[to]
    if cap:
      att = board[fr]
      return 2_000_000 + XQ_MAT.get(cap.upper(), 100) * 16 - XQ_MAT.get(att.upper(), 100)
    ks = self.killers.get(ply)
    if ks and mv in ks:
      return 900_000
    att = board[fr]
    return self.history.get((att, to), 0) + (XQ_PST[att][to] - XQ_PST[att][fr] if att else 0)

  def _poll_time(self) -> None:
    self.tick += 1
    if (self.tick & 511) == 0 and time.perf_counter() >= self.deadline:
      raise _SearchTimeout()

  def quiesce(self, board: List[str], alpha: int, beta: int, rtm: bool, qply: int) -> int:
    self._poll_time()
    self.qnodes += 1
    stand = self.evaluate(board, rtm)
    if stand >= beta:
      return beta
    if stand > alpha:
      alpha = stand
    if qply >= 5:
      return alpha

    caps = self.generate_moves(board, rtm, caps_only=True)
    caps.sort(key=lambda m: self._order_score(board, m, None, 99), reverse=True)
    for fr, to in caps:
      cap = board[to]
      if stand + XQ_MAT.get(cap.upper(), 100) + 170 < alpha:
        continue
      moved = board[fr]
      board[to], board[fr] = moved, ""
      if self.is_in_check(board, rtm):
        board[fr], board[to] = moved, cap
        continue
      sc = -self.quiesce(board, -beta, -alpha, not rtm, qply + 1)
      board[fr], board[to] = moved, cap
      if sc >= beta:
        return beta
      if sc > alpha:
        alpha = sc
    return alpha

  def pvs(self, board: List[str], depth: int, alpha: int, beta: int, rtm: bool, ply: int) -> int:
    self._poll_time()
    self.nodes += 1

    in_check = self.is_in_check(board, rtm)
    if in_check and ply < 8:
      depth += 1
    if depth <= 0:
      return self.quiesce(board, alpha, beta, rtm, 0)

    h = self.hash_board(board, rtm)
    tt_ent = self.tt.get(h)
    tt_mv: Optional[Tuple[int, int]] = None
    if tt_ent is not None:
      td, tf, ts, tm = tt_ent
      tt_mv = tm
      if td >= depth and ply > 0:
        if tf == TT_EXACT:
          return ts
        if tf == TT_LOWER and ts >= beta:
          return ts
        if tf == TT_UPPER and ts <= alpha:
          return ts

    moves = self.generate_moves(board, rtm, caps_only=False)
    moves.sort(key=lambda m: self._order_score(board, m, tt_mv, ply), reverse=True)

    orig_alpha = alpha
    best_sc = -INF
    best_mv: Optional[Tuple[int, int]] = None
    legal_n = 0

    for idx, (fr, to) in enumerate(moves):
      moved = board[fr]
      cap = board[to]
      board[to], board[fr] = moved, ""
      if self.is_in_check(board, rtm):
        board[fr], board[to] = moved, cap
        continue
      legal_n += 1

      if legal_n == 1:
        sc = -self.pvs(board, depth - 1, -beta, -alpha, not rtm, ply + 1)
      else:
        red = 1 if (depth >= 3 and idx >= 5 and not cap and not in_check) else 0
        sc = -self.pvs(board, depth - 1 - red, -alpha - 1, -alpha, not rtm, ply + 1)
        if sc > alpha and (red > 0 or sc < beta):
          sc = -self.pvs(board, depth - 1, -beta, -alpha, not rtm, ply + 1)

      board[fr], board[to] = moved, cap

      if sc > best_sc:
        best_sc = sc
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
          if moved:
            key_h = (moved, to)
            self.history[key_h] = min(400_000, self.history.get(key_h, 0) + depth * depth * 12)
        break

    if legal_n == 0:
      return -MATE_SCORE + ply

    flag = TT_EXACT if (best_sc > orig_alpha and best_sc < beta) else (TT_UPPER if best_sc <= orig_alpha else TT_LOWER)
    if len(self.tt) > 100_000:
      self.tt.clear()
    self.tt[h] = (depth, flag, best_sc, best_mv)
    return best_sc

  def extract_pv(self, board: List[str], rtm: bool, max_len: int = 6) -> List[str]:
    pv: List[str] = []
    b = list(board)
    seen = set()
    for _ in range(max_len):
      h = self.hash_board(b, rtm)
      if h in seen:
        break
      seen.add(h)
      ent = self.tt.get(h)
      if not ent or not ent[3]:
        break
      fr, to = ent[3]
      pv.append(XQ_SQ_NAMES[fr] + XQ_SQ_NAMES[to])
      b[to], b[fr] = b[fr], ""
      rtm = not rtm
    return pv

  def search_best(self, state: dict, time_budget: float = DEFAULT_TIME_BUDGET, max_depth: int = 4) -> dict:
    legal_strs = list(state.get("legal_moves") or [])
    if not legal_strs:
      return {"move": "", "score": 0, "thought": "无合法走法"}
    if len(legal_strs) == 1:
      return {"move": legal_strs[0], "score": 0, "thought": f"唯一合法走法 -> {legal_strs[0]}"}

    moves_hist = tuple(state.get("moves") or [])
    board, rtm = self.parse_state(state)
    fen = (state.get("fen") or "").strip().lower()
    is_std = fen.startswith("rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/p1p1p1p1p/1c5c1/9/rnbakabnr") or fen.startswith(
      "rheakaehr/9/1c5c1/p1p1p1p1p/9/9/p1p1p1p1p/1c5c1/9/rheakaehr"
    )
    piece_count = sum(1 for p in board if p)
    if ((len(moves_hist) == 0 and is_std) or (0 < len(moves_hist) <= 4 and piece_count >= 30)) and moves_hist in XQ_BOOK:
      valid = [(m, note) for m, note in XQ_BOOK[moves_hist] if m in legal_strs]
      if valid:
        mv, note = random.choice(valid)
        return {
          "move": mv,
          "score": 25 if state.get("turn") == "First" else -15,
          "thought": f"Gemini 4 Hydrogen 布局库：{note} -> {mv}",
        }

    root_moves: List[Tuple[int, int]] = []
    for s in legal_strs:
      if len(s) == 4 and s[:2] in XQ_NAME_TO_SQ and s[2:4] in XQ_NAME_TO_SQ:
        root_moves.append((XQ_NAME_TO_SQ[s[:2]], XQ_NAME_TO_SQ[s[2:4]]))
    if not root_moves:
      return {"move": legal_strs[0], "score": 0, "thought": f"落子 {legal_strs[0]}"}

    recent_back = ""
    if len(moves_hist) >= 2 and len(moves_hist[-2]) == 4:
      recent_back = moves_hist[-2][2:4] + moves_hist[-2][:2]

    self.nodes = 0
    self.qnodes = 0
    self.tick = 0
    self.killers.clear()
    self.deadline = time.perf_counter() + time_budget

    best_mv = root_moves[0]
    best_sc = 0
    done_depth = 0
    root_h = self.hash_board(board, rtm)

    for depth in range(1, max_depth + 1):
      try:
        ent = self.tt.get(root_h)
        tt_mv = ent[3] if ent else best_mv
        root_moves.sort(key=lambda m: self._order_score(board, m, tt_mv, 0), reverse=True)

        alpha = -INF
        beta = INF
        iter_best_mv = root_moves[0]
        iter_best_sc = -INF

        for idx, (fr, to) in enumerate(root_moves):
          moved = board[fr]
          cap = board[to]
          board[to], board[fr] = moved, ""
          if idx == 0:
            sc = -self.pvs(board, depth - 1, -beta, -alpha, not rtm, 1)
          else:
            sc = -self.pvs(board, depth - 1, -alpha - 1, -alpha, not rtm, 1)
            if sc > alpha and sc < beta:
              sc = -self.pvs(board, depth - 1, -beta, -alpha, not rtm, 1)
          board[fr], board[to] = moved, cap

          mv_s = XQ_SQ_NAMES[fr] + XQ_SQ_NAMES[to]
          if mv_s == recent_back and -200 < sc < MATE_BOUND:
            sc -= 60

          if sc > iter_best_sc:
            iter_best_sc = sc
            iter_best_mv = (fr, to)
          if sc > alpha:
            alpha = sc

        best_mv = iter_best_mv
        best_sc = iter_best_sc
        done_depth = depth
        self.tt[root_h] = (depth, TT_EXACT, best_sc, best_mv)
        if abs(best_sc) >= MATE_BOUND or time.perf_counter() >= self.deadline - 0.08:
          break
      except _SearchTimeout:
        break

    best_str = XQ_SQ_NAMES[best_mv[0]] + XQ_SQ_NAMES[best_mv[1]]
    if best_str not in legal_strs:
      best_str = legal_strs[0]

    pv = self.extract_pv(board, rtm, max_len=6)
    pv_text = " ".join(pv) if pv else best_str
    if best_sc >= MATE_BOUND:
      mate_in = max(1, (MATE_SCORE - best_sc + 1) // 2)
      sc_desc = f"强制绝杀 Mate +{mate_in}"
    elif best_sc <= -MATE_BOUND:
      mate_in = max(1, (MATE_SCORE + best_sc + 1) // 2)
      sc_desc = f"危机防守 Mate -{mate_in}"
    else:
      sc_desc = f"{best_sc:+d} cp"

    return {
      "move": best_str,
      "score": max(-9999, min(9999, best_sc)),
      "thought": (
        f"Gemini 4 Hydrogen 中国象棋 · 深度 {done_depth} (PVS) · 节点 {self.nodes}+{self.qnodes}q · "
        f"评估 {sc_desc} · 主变: {pv_text}"
      ),
    }


# ==============================================================================
# 3. GOMOKU ENGINE (Threat-Space + Zobrist TT + Iterative Deepening PVS)
# ==============================================================================

GM_DIRS = ((0, 1), (1, 0), (1, 1), (1, -1))
GM_Z_X = [_rand64() for _ in range(225)]
GM_Z_O = [_rand64() for _ in range(225)]
GM_Z_TURN = _rand64()


def _gm_rc_to_sq(r: int, c: int, size: int) -> str:
  return chr(ord("a") + c) + str(size - r)


class HydrogenGomokuEngine:
  """Gemini 4 Hydrogen Gomoku Engine: Instant Threats + Zobrist PVS Search."""

  def __init__(self) -> None:
    self.tt: Dict[int, Tuple[int, int, int, Optional[Tuple[int, int]]]] = {}
    self.nodes = 0
    self.deadline = 0.0
    self.tick = 0

  @staticmethod
  def _line(board: List[str], size: int, r: int, c: int, dr: int, dc: int, me: str) -> Tuple[int, int]:
    cnt = 1
    oe = 0
    nr, nc = r + dr, c + dc
    while 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == me:
      cnt += 1
      nr += dr
      nc += dc
    if 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == "":
      oe += 1
    nr, nc = r - dr, c - dc
    while 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == me:
      cnt += 1
      nr -= dr
      nc -= dc
    if 0 <= nr < size and 0 <= nc < size and board[nr * size + nc] == "":
      oe += 1
    return cnt, oe

  def point_score(self, board: List[str], size: int, r: int, c: int, me: str) -> int:
    idx = r * size + c
    board[idx] = me
    fives = open4 = dead4 = open3 = dead3 = open2 = 0
    for dr, dc in GM_DIRS:
      cnt, oe = self._line(board, size, r, c, dr, dc, me)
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
      elif cnt == 2 and oe == 2:
        open2 += 1
    board[idx] = ""

    if fives:
      return 1_000_000
    if open4 or dead4 >= 2:
      return 250_000
    if dead4 >= 1 and open3 >= 1:
      return 185_000
    if open3 >= 2:
      return 145_000
    return dead4 * 17_000 + open3 * 13_000 + dead3 * 1_900 + open2 * 750

  @staticmethod
  def eval_side(board: List[str], size: int, stone: str) -> int:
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
            total += 125_000 if oe == 2 else (15_000 if oe == 1 else 0)
          elif cnt == 3:
            total += 11_500 if oe == 2 else (1_500 if oe == 1 else 0)
          elif cnt == 2:
            total += 700 if oe == 2 else (130 if oe == 1 else 0)
          elif cnt == 1 and oe == 2:
            total += 18
    return total

  def evaluate(self, board: List[str], size: int, me: str) -> int:
    opp = "O" if me == "X" else "X"
    return self.eval_side(board, size, me) - (self.eval_side(board, size, opp) * 114) // 100

  def get_candidates(self, board: List[str], size: int, me: str, limit: int = 14) -> List[Tuple[int, int, int]]:
    opp = "O" if me == "X" else "X"
    near = set()
    has_stone = False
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
      atk = self.point_score(board, size, r, c, me)
      dfn = self.point_score(board, size, r, c, opp)
      center = int(32 - (abs(r - mid) + abs(c - mid)) * 2)
      scored.append((r, c, max(atk, int(dfn * 0.96)) + (atk + dfn) // 6 + center))
    scored.sort(key=lambda x: x[2], reverse=True)
    return scored[:limit]

  @staticmethod
  def hash_board(board: List[str], me: str) -> int:
    h = GM_Z_TURN if me == "X" else 0
    for idx, ch in enumerate(board):
      if ch == "X" and idx < 225:
        h ^= GM_Z_X[idx]
      elif ch == "O" and idx < 225:
        h ^= GM_Z_O[idx]
    return h

  def _is_win(self, board: List[str], size: int, r: int, c: int, stone: str) -> bool:
    for dr, dc in GM_DIRS:
      cnt, _ = self._line(board, size, r, c, dr, dc, stone)
      if cnt >= 5:
        return True
    return False

  def pvs(self, board: List[str], size: int, depth: int, alpha: int, beta: int, me: str, ply: int) -> int:
    self.tick += 1
    if (self.tick & 127) == 0 and time.perf_counter() >= self.deadline:
      raise _SearchTimeout()
    self.nodes += 1
    if depth <= 0:
      return self.evaluate(board, size, me)

    h = self.hash_board(board, me)
    ent = self.tt.get(h)
    tt_rc: Optional[Tuple[int, int]] = None
    if ent is not None:
      td, tf, ts, tm = ent
      tt_rc = tm
      if td >= depth and ply > 0:
        if tf == TT_EXACT:
          return ts
        if tf == TT_LOWER and ts >= beta:
          return ts
        if tf == TT_UPPER and ts <= alpha:
          return ts

    cands = self.get_candidates(board, size, me, limit=11 if depth >= 3 else 8)
    if not cands:
      return 0
    if tt_rc is not None:
      cands.sort(key=lambda x: 1 if (x[0], x[1]) == tt_rc else 0, reverse=True)

    opp = "O" if me == "X" else "X"
    orig_alpha = alpha
    best_sc = -INF
    best_rc: Optional[Tuple[int, int]] = None

    for idx, (r, c, _) in enumerate(cands):
      loc = r * size + c
      board[loc] = me
      if self._is_win(board, size, r, c, me):
        board[loc] = ""
        return MATE_SCORE - ply
      if idx == 0:
        sc = -self.pvs(board, size, depth - 1, -beta, -alpha, opp, ply + 1)
      else:
        sc = -self.pvs(board, size, depth - 1, -alpha - 1, -alpha, opp, ply + 1)
        if sc > alpha and sc < beta:
          sc = -self.pvs(board, size, depth - 1, -beta, -alpha, opp, ply + 1)
      board[loc] = ""

      if sc > best_sc:
        best_sc = sc
        best_rc = (r, c)
      if sc > alpha:
        alpha = sc
      if alpha >= beta:
        break

    flag = TT_EXACT if (best_sc > orig_alpha and best_sc < beta) else (TT_UPPER if best_sc <= orig_alpha else TT_LOWER)
    if len(self.tt) > 80_000:
      self.tt.clear()
    self.tt[h] = (depth, flag, best_sc, best_rc)
    return best_sc

  def search_best(self, state: dict, time_budget: float = DEFAULT_TIME_BUDGET) -> dict:
    size = int(state.get("rows") or 15)
    cells = list(state.get("cells") or [""] * (size * size))
    legal_strs = list(state.get("legal_moves") or [])
    if not legal_strs:
      return {"move": "", "score": 0, "thought": "棋盘已满"}

    me = "X" if state.get("turn", "First") == "First" else "O"
    opp = "O" if me == "X" else "X"
    legal_set = set(legal_strs)

    if not any(cells):
      mid = size // 2
      sq = _gm_rc_to_sq(mid, mid, size)
      if sq in legal_set:
        return {"move": sq, "score": 30, "thought": f"Gemini 4 Hydrogen 开局占天元 ({sq})"}

    cands = self.get_candidates(cells, size, me, limit=18)
    valid = [(r, c, p) for r, c, p in cands if _gm_rc_to_sq(r, c, size) in legal_set]
    if not valid:
      return {"move": legal_strs[0], "score": 0, "thought": f"落子 {legal_strs[0]}"}

    for r, c, _ in valid:
      if self.point_score(cells, size, r, c, me) >= 1_000_000:
        sq = _gm_rc_to_sq(r, c, size)
        return {"move": sq, "score": 9999, "thought": f"连五必胜！立即落子 {sq}"}
    for r, c, _ in valid:
      if self.point_score(cells, size, r, c, opp) >= 1_000_000:
        sq = _gm_rc_to_sq(r, c, size)
        return {"move": sq, "score": -200, "thought": f"急防对手连五，拦截 {sq}"}
    for r, c, _ in valid:
      if self.point_score(cells, size, r, c, me) >= 185_000:
        sq = _gm_rc_to_sq(r, c, size)
        return {"move": sq, "score": 4500, "thought": f"活四 / 冲四活三胜招 -> {sq}"}
    for r, c, _ in valid:
      if self.point_score(cells, size, r, c, opp) >= 145_000:
        sq = _gm_rc_to_sq(r, c, size)
        return {"move": sq, "score": -120, "thought": f"强防对手活四 / 双活三绝杀点 {sq}"}

    self.nodes = 0
    self.tick = 0
    self.deadline = time.perf_counter() + time_budget
    top = valid[:12]
    best_rc = (top[0][0], top[0][1])
    best_sc = 0
    done_depth = 0

    for depth in range(1, 5):
      try:
        alpha, beta = -INF, INF
        iter_best_rc, iter_best_sc = best_rc, -INF
        ordered = [x for x in top if (x[0], x[1]) == best_rc] + [x for x in top if (x[0], x[1]) != best_rc]
        for idx, (r, c, _) in enumerate(ordered):
          loc = r * size + c
          cells[loc] = me
          if idx == 0:
            sc = -self.pvs(cells, size, depth - 1, -beta, -alpha, opp, 1)
          else:
            sc = -self.pvs(cells, size, depth - 1, -alpha - 1, -alpha, opp, 1)
            if sc > alpha and sc < beta:
              sc = -self.pvs(cells, size, depth - 1, -beta, -alpha, opp, 1)
          cells[loc] = ""
          if sc > iter_best_sc:
            iter_best_sc = sc
            iter_best_rc = (r, c)
          if sc > alpha:
            alpha = sc
        best_rc, best_sc, done_depth = iter_best_rc, iter_best_sc, depth
        if abs(best_sc) >= MATE_BOUND or time.perf_counter() >= self.deadline - 0.08:
          break
      except _SearchTimeout:
        break

    sq = _gm_rc_to_sq(best_rc[0], best_rc[1], size)
    scaled = max(-9999, min(9999, best_sc // 40))
    return {
      "move": sq,
      "score": scaled,
      "thought": f"Gemini 4 Hydrogen 五子棋 · 深度 {done_depth} (PVS) · 节点 {self.nodes} · 棋型评估 {scaled:+d} cp -> {sq}",
    }


# ==============================================================================
# PERSISTENT ENGINE INSTANCES & ENTRYPOINTS
# ==============================================================================

_CHESS = HydrogenChessEngine()
_XIANGQI = HydrogenXiangqiEngine()
_GOMOKU = HydrogenGomokuEngine()


def choose_move(state: dict) -> dict:
  """Web Studio functional entrypoint for Chess, Xiangqi, and Gomoku."""
  game = state.get("game", "chess")
  if game == "xiangqi":
    return _XIANGQI.search_best(state, time_budget=DEFAULT_TIME_BUDGET, max_depth=4)
  if game == "gomoku":
    return _GOMOKU.search_best(state, time_budget=DEFAULT_TIME_BUDGET)
  return _CHESS.search_best(state, time_budget=DEFAULT_TIME_BUDGET, max_depth=5)


def _uci_cli_loop() -> None:
  """Standard UCI/UCCI stdio entrypoint for `tools/ai_duel.py` and external GUIs."""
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
      print("id name Gemini 4 Hydrogen Flagship 1.0")
      print("id author Gemini 4 Hydrogen")
      print("option name NeedsLegalMoves type check default true")
      print("uciok", flush=True)
    elif cmd == "ucci":
      game_kind = "xiangqi"
      print("id name Gemini 4 Hydrogen Flagship 1.0")
      print("id author Gemini 4 Hydrogen")
      print("option name NeedsLegalMoves type check default true")
      print("ucciok", flush=True)
    elif cmd == "isready":
      print("readyok", flush=True)
    elif cmd == "position":
      if "moves" in parts:
        move_history = parts[parts.index("moves") + 1:]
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
        fp = current_fen.split()
        if len(fp) > 1 and fp[1] == "b":
          turn = "Second"
      res = choose_move(
        {
          "game": game_kind,
          "fen": current_fen,
          "moves": move_history,
          "legal_moves": legal_moves,
          "turn": turn,
        }
      )
      mv = res.get("move") or legal_moves[0]
      if res.get("thought"):
        print(f"info string {res['thought']}")
      print(f"bestmove {mv}", flush=True)
    elif cmd == "quit":
      break


if __name__ == "__main__":
  _uci_cli_loop()
