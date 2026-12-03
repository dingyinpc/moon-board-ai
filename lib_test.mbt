///|
test "Root facade creates Chess and Gomoku sessions and produces Top-K hints" {
  let chess_sess = @board_ai.chess_session_from_fen(
    "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
  ).unwrap()
  let hint = chess_sess.hint(@board_ai.alphabeta_engine(max_depth=2, top_k=3))
  assert_eq(hint.best_notation, "d1d8")
  assert_true(hint.top_moves.length() >= 1)
  let gomoku_sess = @board_ai.new_gomoku_session(size=9)
  assert_true(gomoku_sess.play_notation("e5") is Ok(_))
  let g_hint = gomoku_sess.hint(@board_ai.greedy_engine(top_k=3))
  assert_true(g_hint.best_action is Some(_))
}
