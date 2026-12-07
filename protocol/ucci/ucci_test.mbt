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
test "UCCI banmoves, go time, stop, and startpos moves replay" {
  let ucci = @ucci.UcciSession::new(default_depth=2)
  // Ban the winning move b0b9 to verify banmoves filtering
  ignore(ucci.handle_line("position fen 3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1"))
  ignore(ucci.handle_line("banmoves b0b9"))
  let (banned_out, _) = ucci.handle_line("go depth 2")
  assert_not_eq(banned_out[1], "bestmove b0b9")
  assert_true(banned_out[1].has_prefix("bestmove "))
  // Timed command & stop
  let (err, _) = ucci.handle_line("position startpos moves h2e2 h9g7")
  assert_eq(err.length(), 0)
  let (time_out, _) = ucci.handle_line("go time 3000 increment 100")
  assert_eq(time_out.length(), 2)
  assert_true(time_out[1].has_prefix("bestmove "))
  let (stop_out, quit_flag) = ucci.handle_line("stop")
  assert_eq(stop_out.length(), 0)
  assert_false(quit_flag)
  ignore(ucci.handle_line("setoption clearhash"))
}

///|
test "UCCI supports go infinite with mid-search isready, stop, and stop_probe" {
  let ucci = @ucci.UcciSession::new(default_depth=3)
  ignore(ucci.handle_line("position startpos"))
  let (start_out, q0) = ucci.begin_line("go infinite")
  assert_false(q0)
  assert_eq(start_out.length(), 0)
  assert_true(ucci.is_searching())
  let (d1_out, done1) = ucci.step_search()
  assert_false(done1)
  assert_eq(d1_out.length(), 1)
  assert_true(d1_out[0].has_prefix("info depth 1 "))
  let (ready_mid, _) = ucci.handle_line("isready")
  assert_eq(ready_mid, ["readyok"])
  let (stop_out, q1) = ucci.handle_line("stop")
  assert_false(q1)
  assert_false(ucci.is_searching())
  assert_eq(stop_out.length(), 2)
  assert_true(stop_out[stop_out.length() - 1].has_prefix("bestmove "))
  let ticks = Ref(0)
  let seen_info : Array[String] = []
  ucci.set_info_sink(fn(line) { seen_info.push(line) })
  ucci.set_stop_probe(fn() {
    ticks.val += 1
    ticks.val >= 4
  })
  let (probe_out, q2) = ucci.handle_line("go infinite")
  assert_false(q2)
  assert_true(seen_info.length() >= 1)
  assert_true(probe_out[probe_out.length() - 1].has_prefix("bestmove "))
  // Immediate 0ms stop still returns a valid legal move
  ucci.set_stop_probe(fn() { true })
  let (zero_out, _) = ucci.handle_line("go infinite")
  let zero_mv = zero_out[zero_out.length() - 1]
  assert_true(zero_mv.has_prefix("bestmove "))
  assert_not_eq(zero_mv, "nobestmove")
  // UCCI `r` side-to-move FEN + `uccinewgame` + terminal `nobestmove`
  ucci.set_stop_probe(fn() { false })
  assert_eq(
    ucci.handle_line(
      "position fen rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR r - - 0 1",
    ).0.length(),
    0,
  )
  assert_eq(ucci.handle_line("uccinewgame").0.length(), 0)
  // Checkmate position (Black King in checkmate by Red Rooks) -> nobestmove
  ignore(ucci.handle_line("position fen 3kR4/4R4/9/9/9/9/9/9/9/4K4 b - - 0 1"))
  let (term_out, _) = ucci.handle_line("go depth 2")
  assert_eq(term_out, ["nobestmove"])
}

///|
test "UCCI searchmoves, root banmoves, probe/pophash, hashsize, ponder, draw, and usemillisec" {
  let ucci = @ucci.UcciSession::new(default_depth=2)
  ignore(ucci.handle_line("setoption hashsize 8"))
  ignore(ucci.handle_line("setoption usemillisec false"))
  ignore(ucci.handle_line("setoption ponder true"))
  ignore(ucci.handle_line("position startpos"))
  // Restrict root search to two candidate opening moves via searchmoves
  let (sm_out, _) = ucci.handle_line("go depth 2 searchmoves b2e2 c3c4")
  let sm_bm = sm_out[sm_out.length() - 1]
  assert_true(
    sm_bm.has_prefix("bestmove b2e2") || sm_bm.has_prefix("bestmove c3c4"),
  )
  assert_true(sm_bm.contains(" ponder "))
  // Unrestricted search populates TT, then UCCI 3.0 `probe` returns `pophash bestmove ...`
  ignore(ucci.handle_line("go depth 2"))
  let (probe_out, _) = ucci.handle_line("probe startpos")
  assert_eq(probe_out.length(), 1)
  assert_true(probe_out[0].has_prefix("pophash bestmove "))
  // Combining searchmoves + banmoves where all candidates are banned -> nobestmove
  ignore(ucci.handle_line("banmoves b2e2 c3c4"))
  let (empty_out, _) = ucci.handle_line("go depth 2 searchmoves b2e2 c3c4")
  assert_eq(empty_out, ["nobestmove"])
  // `go draw` + debug mode
  ignore(ucci.handle_line("position startpos"))
  let (draw_out, _) = ucci.handle_line("go depth 1 draw")
  assert_true(draw_out[draw_out.length() - 1].has_prefix("bestmove "))
  ignore(ucci.handle_line("debug on"))
  let (dbg_out, _) = ucci.handle_line("isready")
  assert_true(
    dbg_out.length() == 2 && dbg_out[0].has_prefix("info string debug:"),
  )
  ignore(ucci.handle_line("debug off"))
  // UCCI 3.0 `go depth infinite` syntax must enter active incremental search until `stop`
  ignore(ucci.handle_line("position startpos moves h2e2 h9g7"))
  let (inf_start, _) = ucci.begin_line("go depth infinite")
  assert_eq(inf_start, [])
  assert_true(ucci.is_searching())
  let (_, done1) = ucci.step_search()
  assert_true(!done1)
  let (inf_stop, _) = ucci.handle_line("stop")
  assert_true(inf_stop[inf_stop.length() - 1].has_prefix("bestmove "))
  assert_true(!ucci.is_searching())
  // UCCI 3.0 handshake exposes id copyright & pure-MoonBit `go ponder` -> `ponderhit draw`
  let (id_out, _) = ucci.handle_line("ucci")
  assert_true(id_out.any(fn(l) { l.has_prefix("id copyright ") }))
  ignore(ucci.handle_line("position startpos moves h2e2 h9g7"))
  ignore(ucci.begin_line("go ponder time 2000 movestogo 20"))
  assert_true(ucci.is_searching())
  ignore(ucci.step_search())
  let (ph_out, _) = ucci.handle_line("ponderhit draw")
  if ph_out.length() == 0 {
    let mut done = false
    let mut last : Array[String] = []
    while !done {
      let (l, d) = ucci.step_search()
      last = l
      done = d
    }
    assert_true(last[last.length() - 1].has_prefix("bestmove "))
  } else {
    assert_true(ph_out[ph_out.length() - 1].has_prefix("bestmove "))
  }
  assert_true(!ucci.is_searching())
}
