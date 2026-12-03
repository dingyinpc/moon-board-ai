///|
test "UCCI handshake, position fen, forced mate, and quit" {
  let ucci = @ucci.UcciSession::new(default_depth=2)
  let (id_lines, quit0) = ucci.handle_line("ucci")
  assert_false(quit0)
  assert_eq(id_lines[0], "id name moon-board-ai-xiangqi 0.1.0")
  assert_eq(id_lines[id_lines.length() - 1], "ucciok")
  let (ready, _) = ucci.handle_line("isready")
  assert_eq(ready, ["readyok"])
  let (pos_err, _) = ucci.handle_line(
    "position fen 3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1",
  )
  assert_eq(pos_err.length(), 0)
  let (go_out, _) = ucci.handle_line("go depth 2")
  assert_eq(go_out.length(), 2)
  assert_true(go_out[0].contains("score mate 1"))
  assert_eq(go_out[1], "bestmove b0b9")
  let (bye, quit1) = ucci.handle_line("quit")
  assert_eq(bye, ["bye"])
  assert_true(quit1)
}

///|
test "UCCI startpos moves replay and setoption engine switch" {
  let ucci = @ucci.UcciSession::new(default_depth=2)
  let (err, _) = ucci.handle_line("position startpos moves h2e2 h9g7")
  assert_eq(err.length(), 0)
  assert_true(ucci.current_fen().contains(" w "))
  let (opt_err, _) = ucci.handle_line("setoption engine greedy")
  assert_eq(opt_err.length(), 0)
  let (go_out, _) = ucci.handle_line("go")
  assert_eq(go_out.length(), 2)
  assert_true(go_out[1].has_prefix("bestmove "))
}
