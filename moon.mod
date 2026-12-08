// MoonBit module metadata.
// Docs: https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html

name = "dingyinpc/moon-board-ai"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/dingyinpc/moon-board-ai"

license = "MIT"

keywords = [
  "board-game",
  "game-ai",
  "alphabeta",
  "mcts",
  "chess",
  "xiangqi",
  "gomoku",
  "uci",
]

preferred_target = "wasm-gc"

description = "Game-agnostic board game AI engine and SDK in MoonBit: PVS+LMR+History Alpha-Beta with quiescence & transposition tables, UCT MCTS, Arena Elo benchmarks, full UCI 2006 / UCCI 3.0 protocols, and Chess/Xiangqi/Gomoku support."

import {
  "L76148/moonchess@0.1.1",
  "wbgxiaosu/xiangqi@0.2.3",
}
