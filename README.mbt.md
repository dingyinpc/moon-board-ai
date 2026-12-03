# dingyinpc/moon-board-ai

Game-agnostic board game AI engine and game-developer SDK in MoonBit.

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

## 2. Play Gomoku with Difficulty Presets and Undo/Redo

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

## 3. Drive the Chess Engine through Lightweight UCI

```mbt check
///|
test "readme: lightweight UCI command handling" {
  let uci = @board_ai.new_uci_session(default_depth=2)
  let (ready, _) = uci.handle_line("isready")
  assert_eq(ready, ["readyok"])
  ignore(uci.handle_line("position fen 6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
  let (go_out, _) = uci.handle_line("go depth 2")
  assert_eq(go_out[go_out.length() - 1], "bestmove d1d8")
}
```
