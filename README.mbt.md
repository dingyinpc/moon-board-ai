# dingyinpc/moon-board-ai

Game-agnostic board game AI engine, developer SDK, and multi-algorithm Arena in **MoonBit** (`MIT` License).

## Install

```bash
moon add dingyinpc/moon-board-ai@0.1.2
```

For the tests below, add the following to your package's `moon.pkg`. If it already has a test import block, add the alias there.

```text
import {
  "dingyinpc/moon-board-ai" @board_ai,
} for "test"
```

Copy a test below into `example_test.mbt` in the same directory and run `moon test`. For application code, put the same alias in the regular import block without `for "test"`.

## Highlights

- **Game-Agnostic Core (`core/`, `search/`)**: Zero-dependency `BoardGame` / `EvaluatableGame` traits with **PVS + Aspiration Windows + LMR + History Heuristic** Alpha-Beta (quiescence, TT, Multi-PV, root `searchmoves`, cooperative stop), deterministic **UCT MCTS**, and **Greedy / Random** baselines.
- **SDK & Arena (`sdk/`, `arena/`)**: `GameSession` with 4 difficulty presets, `undo`/`redo`, Top-K hints, and round-robin Elo arena benchmarks.
- **Three Built-in Games (`games/`)**: International Chess (wrapping `L76148/moonchess`), Chinese Chess / Xiangqi (wrapping `wbgxiaosu/xiangqi`), and pure-original Freestyle Gomoku with VCF solver.
- **Standard Protocols (`protocol/uci`, `protocol/ucci`)**: UCI (April 2006) and UCCI (v3.0) interfaces with `searchmoves`, `banmoves`, `MultiPV`, `probe`/`pophash`, `ponder`/`ponderhit`, and mid-search `stop`.
- **Links**: [GitHub Repository](https://github.com/dingyinpc/moon-board-ai) · [Scope & Dependencies](https://github.com/dingyinpc/moon-board-ai/blob/main/docs/SCOPE.md) · [UCI/UCCI Conformance](https://github.com/dingyinpc/moon-board-ai/blob/main/docs/PROTOCOLS.md) · [AI Usage](https://github.com/dingyinpc/moon-board-ai/blob/main/docs/AI_USAGE.md)

All code examples below are verified automatically by `moon test`.

## 1. Analyze an International Chess FEN with Multi-PV Hints

```mbt check
///|
test "readme: chess forced mate-in-2 via FEN" {
  let session = @board_ai.chess_session_from_fen(
    "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1",
  ).unwrap()
  let hint = session.hint(@board_ai.alphabeta_engine(max_depth=4, top_k=3))
  assert_eq(hint.best_notation, "e2e8")
  assert_true(hint.top_moves.length() >= 1)
}
```

## 2. Solve Chinese Chess (Xiangqi) Mate & Chinese Notation

```mbt check
///|
test "readme: xiangqi mate-in-1 and Chinese vertical notation" {
  let start = @board_ai.new_xiangqi_session()
  assert_true(start.play_notation("炮二平五") is Ok(_))
  let mate = @board_ai.xiangqi_session_from_fen(
    "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1",
  ).unwrap()
  let hint = mate.hint(@board_ai.alphabeta_engine(max_depth=2, top_k=3))
  assert_eq(hint.best_notation, "b0b9")
}
```

## 3. Play Gomoku with Difficulty Presets and Undo/Redo

```mbt check
///|
test "readme: gomoku game session workflow" {
  let session = @board_ai.new_gomoku_session(size=15)
  assert_true(session.play_notation("h8") is Ok(_))
  assert_true(session.play_notation("h9") is Ok(_))
  assert_eq(session.ply_count(), 2)
  assert_true(session.undo() is Ok(_))
  assert_eq(session.ply_count(), 1)
  assert_true(session.redo() is Ok(_))
  assert_eq(session.ply_count(), 2)
}
```

## 4. Drive Chess (UCI April 2006) & Xiangqi (UCCI v3.0) with `searchmoves` & Mid-Search `stop`

```mbt check
///|
test "readme: UCI and UCCI required commands including searchmoves and stop" {
  let uci = @board_ai.new_uci_session(default_depth=2)
  let (ready, _) = uci.handle_line("isready")
  assert_eq(ready, ["readyok"])
  ignore(uci.handle_line("position fen 6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
  // Restrict root search strictly to non-mating candidates `d1d7` and `g1f1`
  let (restricted, _) = uci.handle_line("go depth 2 searchmoves d1d7 g1f1")
  assert_eq(restricted[restricted.length() - 1], "bestmove d1d7")
  // Subsequent unrestricted search still finds forced mate `d1d8` (no TT pollution)
  let (go_out, _) = uci.handle_line("go depth 2")
  assert_eq(go_out[go_out.length() - 1], "bestmove d1d8")
  // Mid-search stop during `go infinite`
  ignore(uci.handle_line("position startpos moves e2e4 c7c5"))
  ignore(uci.begin_line("go infinite"))
  ignore(uci.step_search())
  assert_eq(uci.handle_line("isready").0, ["readyok"])
  let (stop_out, _) = uci.handle_line("stop")
  assert_true(stop_out[stop_out.length() - 1].has_prefix("bestmove "))
  let ucci = @board_ai.new_ucci_session(default_depth=2)
  ignore(ucci.handle_line("position fen 3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1"))
  let (xq_out, _) = ucci.handle_line("go depth 2")
  assert_eq(xq_out[xq_out.length() - 1], "bestmove b0b9")
}
```
