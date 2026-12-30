///|
fn play_seq(
  game : @gomoku.GomokuGame,
  moves : Array[String],
) -> @gomoku.GomokuGame raise {
  let mut g = game
  for m in moves {
    match g.parse_move(m) {
      Some(act) => g = g.apply_move(act)
      None => fail("illegal gomoku move: \{m}")
    }
  }
  g
}

///|
test "Gomoku coordinate roundtrip, Zobrist hash, and five-in-a-row detection" {
  let g0 = @gomoku.GomokuGame::new(size=15)
  let h8 = g0.parse_move("h8").unwrap()
  assert_eq(g0.format_move(h8), "h8")
  let g1 = g0.apply_move(h8)
  assert_not_eq(g0.position_hash(), g1.position_hash())
  assert_eq(g1.stone_count(), 1)
  // Horizontal five-in-a-row win for First (Black)
  let g_win = play_seq(g0, [
    "h8", "h9", "i8", "i9", "j8", "j9", "k8", "k9", "l8",
  ])
  assert_eq(g_win.outcome(), @core.GameOutcome::Win(@core.Side::First))
  assert_eq(g_win.legal_moves().length(), 0)
}

///|
test "Gomoku AlphaBeta finds immediate five-in-a-row win" {
  let g = play_seq(@gomoku.GomokuGame::new(size=15), [
    "h8", "h9", "i8", "i9", "j8", "j9", "k8", "k9",
  ])
  // Black has h8-i8-j8-k8 open on both ends (g8 and l8 both win immediately)
  let res = @alphabeta.search(
    g,
    config=@alphabeta.AlphaBetaConfig::new(max_depth=2, top_k=2),
  )
  assert_true(@core.is_mate_score(res.score))
  assert_true(res.best_notation == "g8" || res.best_notation == "l8")
}

///|
test "Gomoku AlphaBeta blocks opponent's forced four-in-a-row threat" {
  // Black builds g8-h8-i8-j8 blocked on left by White at f8 -> White MUST block k8!
  let g = play_seq(@gomoku.GomokuGame::new(size=15), [
    "g8", "f8", "h8", "f9", "i8", "f10", "j8",
  ])
  let res = @alphabeta.search(
    g,
    config=@alphabeta.AlphaBetaConfig::new(max_depth=2, top_k=3),
  )
  assert_eq(res.best_notation, "k8")
}

///|
test "Gomoku supports MCTS and Greedy/Random through unified dispatcher" {
  let g = play_seq(@gomoku.GomokuGame::new(size=9), ["e5", "e6", "f5"])
  let r_mcts = @baselines.search_best(
    g,
    @baselines.EngineKind::Mcts(
      @mcts.MctsConfig::new(simulations=60, max_rollout_steps=30, seed=7UL),
    ),
  )
  assert_true(r_mcts.best_action is Some(_))
  let r_greedy = @baselines.search_best(
    g,
    @baselines.EngineKind::Greedy(@baselines.GreedyConfig::new()),
  )
  assert_true(r_greedy.best_action is Some(_))
}

///|
test "Gomoku native tactical reflex & VCF solver finds win-in-1, forced block, 4-3 fork, and multi-move VCF" {
  // 1. Immediate win-in-1: Black has h8-i8-j8-k8 -> must play l8 or g8
  let g1 = play_seq(@gomoku.GomokuGame::new(size=15), [
    "h8", "a1", "i8", "a2", "j8", "a3", "k8", "a4",
  ])
  match g1.find_tactical_move() {
    Some((act, sc, _)) => {
      let mv = g1.format_move(act)
      assert_true(mv == "g8" || mv == "l8")
      assert_true(@core.is_mate_score(sc))
    }
    None => fail("expected instant winning five")
  }
  // 2. Mandatory block against opponent's 4-in-a-row
  let g2 = play_seq(@gomoku.GomokuGame::new(size=15), [
    "g8", "f8", "h8", "f9", "i8", "f10", "j8",
  ])
  match g2.find_tactical_move() {
    Some((act, _, _)) => assert_eq(g2.format_move(act), "k8")
    None => fail("expected mandatory block at k8")
  }
  // 3. Multi-move VCF forcing sequence: Black plays g8-h8-i8 (blocked at f8 by O) + vertical j6-j7-j9 (so playing j8 makes simultaneous 4 + 4 / open-4!)
  let g3 = play_seq(@gomoku.GomokuGame::new(size=15), [
    "g8", "f8", "h8", "a1", "i8", "a3", "j6", "a5", "j7", "a7", "j9", "a9",
  ])
  match g3.find_vcf(max_depth=8) {
    Some(line) => {
      assert_true(line.length() >= 1)
      assert_eq(g3.format_move(line[0]), "j8")
    }
    None => fail("expected VCF solver to find j8 double-four win")
  }
  // 4. GomokuGame::from_cells reconstruction preserves exact stone count and turn
  let cells = StringBuilder()
  for i in 0..<81 {
    if i == 40 {
      cells.write_char('X')
    } else if i == 41 {
      cells.write_char('O')
    } else {
      cells.write_char('.')
    }
  }
  let g_rec = @gomoku.GomokuGame::from_cells(9, cells.to_string(), First)
  assert_eq(g_rec.stone_count(), 2)
  assert_eq(g_rec.side_to_move(), @core.Side::First)
}

///|
test "VCF respects search limits and keeps the board intact through a forced block" {
  // j8 threatens k8. After White blocks, j5 or j9 makes an open vertical four.
  let g = play_seq(@gomoku.GomokuGame::new(size=15), [
    "g8", "f8", "h8", "a1", "i8", "a3", "j6", "a5", "j7", "a7",
  ])
  let hash = g.position_hash()
  assert_true(g.find_vcf(max_nodes=0) is None)
  assert_true(g.find_vcf(max_depth=2) is None)
  let line = g.find_vcf(max_depth=3).unwrap()
  assert_eq(line.length(), 3)
  assert_eq(g.format_move(line[0]), "j8")
  assert_eq(g.format_move(line[1]), "k8")
  let last = g.format_move(line[2])
  assert_true(last == "j5" || last == "j9")
  assert_eq(g.position_hash(), hash)
  assert_eq(g.stone_count(), 10)
}

///|
test "VCF rejects an opponent open four and a finished game" {
  let g = play_seq(@gomoku.GomokuGame::new(size=15), [
    "g8", "a1", "h8", "a3", "i8", "a5", "j8",
  ])
  assert_true(g.find_vcf() is None)
  let finished = play_seq(g, ["f8", "k8"])
  assert_eq(finished.outcome(), @core.GameOutcome::Win(@core.Side::First))
  assert_true(finished.find_vcf() is None)
  assert_true(finished.find_tactical_move() is None)
}
