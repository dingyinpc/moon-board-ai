///|
test "Root facade creates Chess, Xiangqi, and Gomoku sessions and produces Top-K hints" {
  let chess_sess = @board_ai.chess_session_from_fen(
    "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
  ).unwrap()
  let hint = chess_sess.hint(@board_ai.alphabeta_engine(max_depth=2, top_k=3))
  assert_eq(hint.best_notation, "d1d8")
  assert_true(hint.top_moves.length() >= 1)
  let xq_sess = @board_ai.xiangqi_session_from_fen(
    "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1",
  ).unwrap()
  let xq_hint = xq_sess.hint(@board_ai.alphabeta_engine(max_depth=2, top_k=3))
  assert_eq(xq_hint.best_notation, "b0b9")
  let gomoku_sess = @board_ai.new_gomoku_session(size=15)
  assert_true(gomoku_sess.play_notation("h8") is Ok(_))
  // Human move outside radius-2 AI pruning window must preserve full undo/redo history
  assert_true(gomoku_sess.play_notation("a1") is Ok(_))
  assert_eq(gomoku_sess.ply_count(), 2)
  assert_true(gomoku_sess.undo() is Ok(_))
  assert_eq(gomoku_sess.ply_count(), 1)
  assert_true(gomoku_sess.redo() is Ok(_))
  assert_eq(gomoku_sess.ply_count(), 2)
  let g_hint = gomoku_sess.hint(@board_ai.greedy_engine(top_k=3))
  assert_true(g_hint.best_action is Some(_))
}
