///|
test "UCI handshake, position replay, and forced mate search" {
  let uci = @uci.UciSession::new(default_depth=2)
  let (id_lines, quit0) = uci.handle_line("uci")
  assert_false(quit0)
  assert_eq(id_lines[0], "id name moon-board-ai 0.1.0")
  assert_eq(id_lines[id_lines.length() - 1], "uciok")
  let (ready_lines, _) = uci.handle_line("isready")
  assert_eq(ready_lines, ["readyok"])
  // Set back-rank mate-in-1 FEN via standard UCI command
  let (pos_lines, _) = uci.handle_line(
    "position fen 6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
  )
  assert_eq(pos_lines.length(), 0)
  let (go_lines, _) = uci.handle_line("go depth 2")
  assert_eq(go_lines.length(), 2)
  assert_true(go_lines[0].contains("score mate 1"))
  assert_eq(go_lines[1], "bestmove d1d8")
  // Quit command signals exit
  let (_, quit1) = uci.handle_line("quit")
  assert_true(quit1)
}

///|
test "UCI position startpos moves and engine mode switching" {
  let uci = @uci.UciSession::new(default_depth=2)
  let (err_lines, _) = uci.handle_line("position startpos moves e2e4 e7e5 g1f3")
  assert_eq(err_lines.length(), 0)
  assert_true(uci.current_fen().contains(" b "))
  let (opt_err, _) = uci.handle_line("setoption name Engine value greedy")
  assert_eq(opt_err.length(), 0)
  let (go_lines, _) = uci.handle_line("go")
  assert_eq(go_lines.length(), 2)
  assert_true(go_lines[1].has_prefix("bestmove "))
}
