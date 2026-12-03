///|
test "UCI handshake, position replay, and forced mate search" {
  let uci = @uci.UciSession::new(default_depth=2)
  let (id_lines, quit0) = uci.handle_line("uci")
  assert_false(quit0)
  assert_eq(id_lines[0], "id name moon-board-ai 0.1.0")
  assert_eq(id_lines[id_lines.length() - 1], "uciok")
  let (ready_lines, _) = uci.handle_line("isready")
  assert_eq(ready_lines, ["readyok"])
  let (pos_lines, _) = uci.handle_line(
    "position fen 6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
  )
  assert_eq(pos_lines.length(), 0)
  let (go_lines, _) = uci.handle_line("go depth 2")
  assert_eq(go_lines.length(), 2)
  assert_true(go_lines[0].contains("score mate 1"))
  assert_eq(go_lines[1], "bestmove d1d8")
  let (_, quit1) = uci.handle_line("quit")
  assert_true(quit1)
}

///|
test "UCI position startpos moves, movetime/wtime clocks, stop, and mode switching" {
  let uci = @uci.UciSession::new(default_depth=2)
  let (err_lines, _) = uci.handle_line("position startpos moves e2e4 e7e5 g1f3")
  assert_eq(err_lines.length(), 0)
  assert_true(uci.current_fen().contains(" b "))
  // Timed GUI commands (CuteChess / Arena)
  let (t_lines, _) = uci.handle_line(
    "go wtime 5000 btime 4000 winc 100 binc 100",
  )
  assert_eq(t_lines.length(), 2)
  assert_true(t_lines[1].has_prefix("bestmove "))
  let (mt_lines, _) = uci.handle_line("go movetime 150")
  assert_eq(mt_lines.length(), 2)
  assert_true(mt_lines[1].has_prefix("bestmove "))
  let (stop_lines, should_quit) = uci.handle_line("stop")
  assert_eq(stop_lines.length(), 0)
  assert_false(should_quit)
  let (opt_err, _) = uci.handle_line("setoption name Engine value greedy")
  assert_eq(opt_err.length(), 0)
  let (go_lines, _) = uci.handle_line("go")
  assert_eq(go_lines.length(), 2)
  assert_true(go_lines[1].has_prefix("bestmove "))
}
