///|
test "Xiangqi evaluation is symmetric at initial position and values material" {
  let g0 = @xiangqi.XiangqiGame::initial()
  assert_eq(g0.evaluate(), 10) // symmetric board + 10 Red tempo
  // Red up a full Rook
  let up_rook = @xiangqi.XiangqiGame::from_fen(
    "4k4/9/9/9/9/9/9/9/4R4/4K4 w - - 0 1",
  ).unwrap()
  assert_true(up_rook.evaluate() > 850)
}

///|
test "Xiangqi AlphaBeta solves unique Double-Rook (双车错) Mate-in-1" {
  // Black King on d9 with a free pawn on i6 (preventing stalemate tricks), Red King on f0,
  // Red Rook a8 controls rank 8 -> b0b9# is the unique Mate-in-1!
  let mate1 = @xiangqi.XiangqiGame::from_fen(
    "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1",
  ).unwrap()
  let res = @alphabeta.search(
    mate1,
    config=@alphabeta.AlphaBetaConfig::new(max_depth=2, top_k=3),
  )
  assert_eq(res.best_notation, "b0b9")
  assert_true(@core.is_mate_score(res.score))
  assert_eq(@core.mate_in_moves(res.score), Some(1))
}

///|
test "Xiangqi Quiescence search avoids blundering Rook into defended Pawn" {
  // Red Rook on d4 can capture Black Pawn on d6, which is defended by Black Rook on d8!
  // With quiescence at depth=1, capturing d4d6 loses the Rook to d8d6 (-800), so AI must NOT play d4d6!
  let trap = @xiangqi.XiangqiGame::from_fen(
    "4k4/3r5/9/3p5/9/3R5/9/9/9/5K3 w - - 0 1",
  ).unwrap()
  let res = @alphabeta.search(
    trap,
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=1,
      use_quiescence=true,
      max_qdepth=4,
      top_k=3,
    ),
  )
  assert_not_eq(res.best_notation, "d4d6")
  assert_true(res.stats.qnodes > 0)
}

///|
test "Xiangqi supports all 4 engines through unified dispatcher" {
  let g = @xiangqi.XiangqiGame::initial()
  let r_rand = @baselines.search_best(
    g,
    @baselines.EngineKind::Random(@baselines.RandomConfig::new(seed=1UL)),
  )
  assert_true(r_rand.best_action is Some(_))
  let r_greedy = @baselines.search_best(
    g,
    @baselines.EngineKind::Greedy(@baselines.GreedyConfig::new()),
  )
  assert_true(r_greedy.best_action is Some(_))
  let r_mcts = @baselines.search_best(
    g,
    @baselines.EngineKind::Mcts(
      @mcts.MctsConfig::new(simulations=20, max_rollout_steps=16, seed=5UL),
    ),
  )
  assert_true(r_mcts.best_action is Some(_))
}

///|
test "Xiangqi strategic eval rewards full defense (士象全) & connected crossed pawns, and opening book works" {
  let full_def = @xiangqi.XiangqiGame::from_fen(
    "4k4/9/9/9/9/9/9/2B1B4/9/3AKA3 w - - 0 1",
  ).unwrap()
  let naked_k = @xiangqi.XiangqiGame::from_fen(
    "4k4/9/9/9/9/9/9/9/9/4K4 w - - 0 1",
  ).unwrap()
  assert_true(full_def.evaluate() > naked_k.evaluate() + 500)
  // Connected crossed-river pawns beat separated crossed-river pawns
  let conn = @xiangqi.XiangqiGame::from_fen(
    "4k4/9/9/3PP4/9/9/9/9/9/4K4 w - - 0 1",
  ).unwrap()
  let split = @xiangqi.XiangqiGame::from_fen(
    "4k4/9/9/2P2P3/9/9/9/9/9/4K4 w - - 0 1",
  ).unwrap()
  assert_true(conn.evaluate() > split.evaluate())
  let init = @xiangqi.XiangqiGame::initial()
  match init.opening_book_move([], style="neon", seed=0UL) {
    Some((_, iccs, _)) => assert_eq(iccs, "h2e2")
    None => fail("expected Xiangqi opening book move")
  }
}
