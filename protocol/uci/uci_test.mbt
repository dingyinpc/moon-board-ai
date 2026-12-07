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
  ignore(uci.handle_line("setoption name Clear Hash"))
  let (opt_err, _) = uci.handle_line("setoption name Engine value greedy")
  assert_eq(opt_err.length(), 0)
  let (go_lines, _) = uci.handle_line("go")
  assert_eq(go_lines.length(), 2)
  assert_true(go_lines[1].has_prefix("bestmove "))
}

///|
test "UCI supports go infinite with mid-search isready, stop, and stop_probe" {
  let uci = @uci.UciSession::new(default_depth=3)
  ignore(
    uci.handle_line("position fen 3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1"),
  )
  let (start_out, q0) = uci.begin_line("go infinite")
  assert_false(q0)
  assert_eq(start_out.length(), 0)
  assert_true(uci.is_searching())
  // Step depth 1 -> should report depth 1 without finishing infinite search
  let (d1_out, done1) = uci.step_search()
  assert_false(done1)
  assert_eq(d1_out.length(), 1)
  assert_true(d1_out[0].has_prefix("info depth 1 "))
  // Engine responds to isready immediately while still searching
  let (ready_mid, q_mid) = uci.handle_line("isready")
  assert_false(q_mid)
  assert_eq(ready_mid, ["readyok"])
  // Sending stop mid-search immediately stops and emits final info + bestmove
  let (stop_out, q1) = uci.handle_line("stop")
  assert_false(q1)
  assert_false(uci.is_searching())
  assert_eq(stop_out.length(), 2)
  assert_true(stop_out[stop_out.length() - 1].has_prefix("bestmove "))
  // Callback stop_probe interrupts go infinite cleanly from inside search
  let ticks = Ref(0)
  let seen_info : Array[String] = []
  uci.set_info_sink(fn(line) { seen_info.push(line) })
  uci.set_stop_probe(fn() {
    ticks.val += 1
    ticks.val >= 4
  })
  ignore(uci.handle_line("position startpos"))
  let (probe_out, q2) = uci.handle_line("go infinite")
  assert_false(q2)
  assert_true(seen_info.length() >= 1)
  assert_true(probe_out[probe_out.length() - 1].has_prefix("bestmove "))
  // Immediate 0ms stop still returns a valid legal move (never 0000 when legal moves exist)
  uci.set_stop_probe(fn() { true })
  let (zero_out, _) = uci.handle_line("go infinite")
  let zero_mv = zero_out[zero_out.length() - 1]
  assert_true(zero_mv.has_prefix("bestmove "))
  assert_not_eq(zero_mv, "bestmove 0000")
  // Hash resizing & terminal (insufficient material / checkmate) boundary
  uci.set_stop_probe(fn() { false })
  assert_eq(uci.handle_line("setoption name Hash value 8").0.length(), 0)
  ignore(uci.handle_line("position fen 4k3/8/8/8/8/8/8/4K3 w - - 0 1"))
  let (term_out, _) = uci.handle_line("go depth 2")
  assert_eq(term_out, ["bestmove 0000"])
}

///|
test "UCI searchmoves restricts root moves without polluting TT, plus mate/MultiPV/Ponder/debug/register" {
  let uci = @uci.UciSession::new(default_depth=2)
  // Back-rank mate position where unrestricted best move is d1d8#
  ignore(uci.handle_line("position fen 6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
  // Restrict root search strictly to {d1d7, g1f1} -> MUST NOT play d1d8!
  let (sm_out, _) = uci.handle_line("go depth 2 searchmoves d1d7 g1f1")
  let sm_bm = sm_out[sm_out.length() - 1]
  assert_true(sm_bm == "bestmove d1d7" || sm_bm == "bestmove g1f1")
  // Subsequent unrestricted search on the SAME position MUST still find d1d8# (no TT pollution!)
  let (full_out, _) = uci.handle_line("go depth 2")
  assert_eq(full_out[full_out.length() - 1], "bestmove d1d8")
  // All-illegal searchmoves -> bestmove 0000
  let (bad_sm, _) = uci.handle_line("go depth 2 searchmoves a1a8 h1h8")
  assert_eq(bad_sm, ["bestmove 0000"])
  // `go mate 2` solves forced Mate-in-2
  ignore(
    uci.handle_line("position fen 3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1"),
  )
  let (mate_out, _) = uci.handle_line("go mate 2")
  assert_true(mate_out[0].contains("score mate 2"))
  assert_eq(mate_out[mate_out.length() - 1], "bestmove e2e8")
  // MultiPV=2 + Ponder=true + debug + register
  ignore(uci.handle_line("position startpos"))
  ignore(uci.handle_line("setoption name MultiPV value 2"))
  ignore(uci.handle_line("setoption name Ponder value true"))
  let (mpv_out, _) = uci.handle_line("go depth 2 searchmoves e2e4 d2d4 g1f3")
  assert_true(mpv_out.length() >= 3)
  assert_true(mpv_out[0].contains("multipv 1"))
  assert_true(mpv_out[1].contains("multipv 2"))
  let mpv_bm = mpv_out[mpv_out.length() - 1]
  assert_true(mpv_bm.has_prefix("bestmove "))
  assert_true(mpv_bm.contains(" ponder "))
  assert_eq(uci.handle_line("register later").0, [
    "registration checking", "registration ok",
  ])
  ignore(uci.handle_line("debug on"))
  let (dbg_ready, _) = uci.handle_line("isready")
  assert_true(
    dbg_ready.length() == 2 && dbg_ready[0].has_prefix("info string debug:"),
  )
  ignore(uci.handle_line("debug off"))
  // Pure-MoonBit incremental `go ponder` -> `ponderhit` tightens limits cleanly
  ignore(uci.handle_line("setoption name MultiPV value 1"))
  ignore(uci.handle_line("position startpos moves e2e4 c7c5"))
  ignore(uci.begin_line("go ponder wtime 1000 btime 1000 movestogo 10"))
  assert_true(uci.is_searching())
  let (_, d1_done) = uci.step_search()
  assert_true(!d1_done)
  let (hit_out, _) = uci.handle_line("ponderhit")
  if hit_out.length() == 0 {
    let mut finished = false
    let mut final_lines : Array[String] = []
    while !finished {
      let (step_lines, done) = uci.step_search()
      final_lines = step_lines
      finished = done
    }
    assert_true(final_lines[final_lines.length() - 1].has_prefix("bestmove "))
  } else {
    assert_true(hit_out[hit_out.length() - 1].has_prefix("bestmove "))
  }
  assert_true(!uci.is_searching())
}
