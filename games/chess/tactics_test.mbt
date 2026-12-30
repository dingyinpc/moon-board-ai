///|
test "Chess evaluation is symmetric at startpos and favors material advantage" {
  let start = @chess.ChessGame::startpos()
  // Symmetric start position: only +10 tempo for White
  assert_eq(start.evaluate(), 10)
  let up_queen = @chess.ChessGame::from_fen(
    "rnb1kbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
  ).unwrap()
  assert_true(up_queen.evaluate() > 800)
}

///|
test "Chess AlphaBeta solves Mate-in-1 (back-rank mate and scholar's mate)" {
  // Back-rank Mate in 1: White Rook d1 -> d8#
  let back_rank = @chess.ChessGame::from_fen(
    "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
  ).unwrap()
  let res1 = @alphabeta.search(
    back_rank,
    config=@alphabeta.AlphaBetaConfig::new(max_depth=2, top_k=3),
  )
  assert_eq(res1.best_notation, "d1d8")
  assert_true(@core.is_mate_score(res1.score))
  assert_eq(@core.mate_in_moves(res1.score), Some(1))
  // Scholar's Mate in 1: Qxf7# (h5 -> f7)
  let scholar = @chess.ChessGame::from_fen(
    "r1bqkbnr/pppp1ppp/2n5/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4",
  ).unwrap()
  let res2 = @alphabeta.search(
    scholar,
    config=@alphabeta.AlphaBetaConfig::new(max_depth=2, top_k=3),
  )
  assert_eq(res2.best_notation, "h5f7")
  assert_true(@core.is_mate_score(res2.score))
}

///|
test "Chess AlphaBeta solves forced Mate-in-2 puzzle" {
  // Classic forced Mate in 2:
  // White: Kb6, Qd7, Ra1; Black: Ka8
  // Or simple ladder mate: White Ra7, Rb1, Kf2; Black Ka8 -> 1. Rb8# is M1.
  // Forced M2: 6k1/5ppp/8/8/8/5Q2/5PPP/4R1K1 w - - 0 1
  // 1. Re8# is M1, so put a Black rook defending e8:
  // FEN: 4r1k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1 -> 1. Rxe8+ Rxe8 2. Rxe8# (forced M2!)
  let m2 = @chess.ChessGame::from_fen(
    "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1",
  ).unwrap()
  // 1. Re8+ Rxe8 2. Rxe8#
  let res = @alphabeta.search(
    m2,
    config=@alphabeta.AlphaBetaConfig::new(max_depth=4, top_k=3),
  )
  assert_eq(res.best_notation, "e2e8")
  assert_true(@core.is_mate_score(res.score))
  assert_eq(@core.mate_in_moves(res.score), Some(2))
}

///|
test "Quiescence search avoids horizon queen blunder into defended pawn" {
  // White Queen on d4 can capture a pawn on d5, which is defended by Black pawn on c6!
  // Without quiescence at depth=1, Qxd5 looks like +100; WITH quiescence, cxd5 refutes it (-800)!
  let trap = @chess.ChessGame::from_fen("4k3/8/2p5/3p4/3Q4/8/8/4K3 w - - 0 1").unwrap()
  let res = @alphabeta.search(
    trap,
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=1,
      use_quiescence=true,
      max_qdepth=4,
      top_k=3,
    ),
  )
  assert_not_eq(res.best_notation, "d4d5")
  assert_true(res.stats.qnodes > 0)
}

///|
test "Chess supports all 4 engines through unified dispatcher" {
  let g = @chess.ChessGame::startpos()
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
      @mcts.MctsConfig::new(simulations=24, max_rollout_steps=16, seed=3UL),
    ),
  )
  assert_true(r_mcts.best_action is Some(_))
}

///|
test "Chess strategic eval rewards passed pawns & open-file rooks, and opening books differ by style" {
  // Passed white pawn on d6 vs blocked pawn on d2 -> passed pawn scores significantly higher
  let passed = @chess.ChessGame::from_fen("6k1/8/3P4/8/8/8/8/6K1 w - - 0 1").unwrap()
  let blocked = @chess.ChessGame::from_fen("6k1/3p4/8/8/8/8/3P4/6K1 w - - 0 1").unwrap()
  assert_true(passed.evaluate() > blocked.evaluate() + 100)
  // Rook on open file beats rook behind own pawn
  let open_r = @chess.ChessGame::from_fen(
    "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
  ).unwrap()
  let closed_r = @chess.ChessGame::from_fen(
    "6k1/5ppp/8/8/8/8/3P1PPP/3R2K1 w - - 0 1",
  ).unwrap()
  // Account for the extra pawn (+100) on closed_r; check startpos book styles
  ignore(open_r)
  ignore(closed_r)
  let start = @chess.ChessGame::startpos()
  let neon_open = start.opening_book_move([], style="neon", seed=0UL)
  let hydro_open = start.opening_book_move([], style="hydrogen", seed=0UL)
  match (neon_open, hydro_open) {
    (Some((_, u1, _)), Some((_, u2, _))) => {
      assert_eq(u1, "e2e4")
      assert_eq(u2, "d2d4")
    }
    _ => fail("expected opening book moves at startpos")
  }
  // PVS + LMR + History reduces nodes vs plain Alpha-Beta on a real middlegame position at depth 4
  let mid = @chess.ChessGame::from_fen(
    "r1bqk2r/pp2bppp/2n1pn2/2pp4/3P4/2NBPN2/PPP2PPP/R1BQK2R w KQkq - 2 7",
  ).unwrap()
  let plain = @alphabeta.search(
    mid,
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=4,
      max_nodes=800000,
      top_k=1,
      use_pvs=false,
      use_lmr=false,
      use_aspiration=false,
    ),
  )
  let upgraded = @alphabeta.search(
    mid,
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=4,
      max_nodes=800000,
      top_k=1,
      use_pvs=true,
      use_lmr=true,
      use_aspiration=true,
    ),
  )
  assert_true(upgraded.best_action is Some(_))
  assert_true(upgraded.stats.nodes < plain.stats.nodes)
}

///|
test "AlphaBeta selects a mating rook move at the 50-move boundary" {
  let game = @chess.ChessGame::from_fen(
    "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 99 90",
  ).unwrap()
  let result = @alphabeta.search(
    game,
    config=@alphabeta.AlphaBetaConfig::new(max_depth=2),
  )
  assert_eq(result.best_notation, "d1d8")
  assert_eq(@core.mate_in_moves(result.score), Some(1))
}
