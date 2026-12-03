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
