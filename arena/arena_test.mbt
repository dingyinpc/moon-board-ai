///|
test "Arena head-to-head confirms AlphaBeta beats Random on 9x9 Gomoku" {
  let board = @gomoku.GomokuGame::new(size=9)
  let ab = @arena.NamedEngine::new(
    "AlphaBeta-d2",
    @baselines.EngineKind::AlphaBeta(
      @alphabeta.AlphaBetaConfig::new(
        max_depth=2,
        use_quiescence=false,
        top_k=1,
      ),
    ),
  )
  let rnd = @arena.NamedEngine::new(
    "Random",
    @baselines.EngineKind::Random(@baselines.RandomConfig::new(seed=7UL)),
  )
  let stats = @arena.run_match(
    board,
    ab,
    rnd,
    config=@arena.ArenaConfig::new(
      games_per_pair=2,
      swap_sides=true,
      max_plies=50,
    ),
  )
  assert_eq(stats.total_games(), 2)
  assert_eq(stats.a_wins, 2)
  assert_eq(stats.b_wins, 0)
  assert_true(stats.elo_diff() > 0)
  let md = stats.to_markdown()
  assert_true(md.contains("AlphaBeta-d2"))
  assert_true(md.contains("Random"))
}

///|
test "Arena round-robin tournament ranks 4 algorithms and exports Markdown & JSON" {
  let board = @gomoku.GomokuGame::new(size=9)
  let engines : Array[@arena.NamedEngine] = [
    @arena.NamedEngine::new(
      "AlphaBeta-d2",
      @baselines.EngineKind::AlphaBeta(
        @alphabeta.AlphaBetaConfig::new(
          max_depth=2,
          use_quiescence=false,
          top_k=1,
        ),
      ),
    ),
    @arena.NamedEngine::new(
      "MCTS-30",
      @baselines.EngineKind::Mcts(
        @mcts.MctsConfig::new(simulations=30, max_rollout_steps=20, seed=3UL),
      ),
    ),
    @arena.NamedEngine::new(
      "Greedy",
      @baselines.EngineKind::Greedy(@baselines.GreedyConfig::new(top_k=1)),
    ),
    @arena.NamedEngine::new(
      "Random",
      @baselines.EngineKind::Random(@baselines.RandomConfig::new(seed=5UL)),
    ),
  ]
  let report = @arena.run_round_robin(
    board,
    engines,
    config=@arena.ArenaConfig::new(
      games_per_pair=2,
      swap_sides=true,
      max_plies=45,
    ),
  )
  assert_eq(report.standings.length(), 4)
  assert_eq(report.matches.length(), 6)
  // Standings must be sorted descending by points_x2
  assert_true(report.standings[0].points_x2 >= report.standings[1].points_x2)
  assert_true(report.standings[1].points_x2 >= report.standings[2].points_x2)
  assert_true(report.standings[2].points_x2 >= report.standings[3].points_x2)
  let md = report.to_markdown()
  assert_true(md.contains("Arena Round-Robin Report"))
  let json = report.to_json()
  assert_true(json.has_prefix("{\"game\":\"gomoku\""))
  assert_true(json.contains("\"standings\""))
}
