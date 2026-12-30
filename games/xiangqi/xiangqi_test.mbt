///|
fn play_xq_seq(
  game : @xiangqi.XiangqiGame,
  moves : Array[String],
) -> @xiangqi.XiangqiGame raise {
  let mut g = game
  for m in moves {
    match g.parse_move(m) {
      Some(act) => g = g.apply_move(act)
      None => fail("illegal xiangqi move: \{m} in fen \{g.to_fen()}")
    }
  }
  g
}

///|
test "Xiangqi initial board, ICCS/Chinese notation, and incremental Zobrist consistency" {
  let g0 = @xiangqi.XiangqiGame::initial()
  assert_eq(g0.side_to_move(), @core.Side::First)
  assert_eq(g0.legal_moves().length(), 44)
  // Central cannon opening: h2e2 ("炮二平五")
  let mv = g0.parse_move("h2e2").unwrap()
  assert_eq(g0.format_move(mv), "h2e2")
  assert_eq(g0.format_move_chinese(mv), "炮二平五")
  assert_eq(g0.parse_move("炮二平五"), Some(mv))
  let g1 = g0.apply_move(mv)
  assert_not_eq(g0.position_hash(), g1.position_hash())
  let g1_from_fen = @xiangqi.XiangqiGame::from_fen(g1.to_fen()).unwrap()
  assert_eq(g1.position_hash(), g1_from_fen.position_hash())
}

///|
test "Xiangqi special rules: flying-general, stalemate loss, and perpetual check loss" {
  // Flying general forbidden: Red King e0 vs Black King e9 with Red Advisor e1 blocking
  let fg = @xiangqi.XiangqiGame::from_fen("4k4/9/9/9/9/9/9/9/4A4/4K4 w - - 0 1").unwrap()
  assert_true(fg.parse_move("e1d2") is None)
  // Stalemate in Xiangqi is a LOSS for the stalemated side (困毙判负)
  // Black King d9 trapped by Red Rook d7? No, e8 Pawn + Red King d0 facing -> Black King d9 has no moves!
  // Let's verify: Red King e0, Black King d9, Red Rook c9 (controls rank 9), Red Rook a8 (controls rank 8) -> checkmate/stalemate
  let stale = @xiangqi.XiangqiGame::from_fen(
    "3k5/4P4/9/9/9/9/9/9/9/4K4 b - - 0 1",
  ).unwrap()
  // Black King d9 cannot go e9 (flying general with e0!), cannot go d8 (Red pawn at e8? Wait pawn at e8 doesn't attack d8 backwards; put Red Rook at a8 instead)
  let trapped = @xiangqi.XiangqiGame::from_fen(
    "3k5/R8/9/9/9/9/9/9/9/4K4 b - - 0 1",
  ).unwrap()
  ignore(stale)
  // Black King d9 cannot move to e9 (flying general with Red King e0) and cannot move to d8 (Red Rook a8 covers rank 8)!
  assert_eq(trapped.legal_moves().length(), 0)
  assert_false(trapped.in_check())
  assert_eq(trapped.outcome(), @core.GameOutcome::Win(@core.Side::First))
  // Perpetual check (`长将判负`): Red Rook repeatedly checks Black King along d/e files
  // On the 8th ply (3rd occurrence of the initial position with 4 consecutive Red checks), Red loses.
  let pc = @xiangqi.XiangqiGame::from_fen("3k5/9/9/9/9/9/9/9/4R4/5K3 w - - 0 1").unwrap()
  let after_pc = play_xq_seq(pc, [
    "e1d1", "d9e9", "d1e1", "e9d9", "e1d1", "d9e9", "d1e1", "e9d9",
  ])
  assert_eq(after_pc.repetition_count(), 3)
  assert_eq(after_pc.long_check_loser(), Some(@core.Side::First))
  assert_eq(after_pc.outcome(), @core.GameOutcome::Win(@core.Side::Second))
  assert_true(after_pc.parse_move("e1d1") is None)
  // 60-move (120 halfmove) no-capture draw parsed directly from XiangqiFEN clock field
  let draw60 = @xiangqi.XiangqiGame::from_fen(
    "4k4/9/9/9/9/9/9/9/9/4K4 w - - 120 61",
  ).unwrap()
  assert_eq(draw60.outcome(), @core.GameOutcome::Draw)
  assert_eq(draw60.legal_moves().length(), 0)
}

///|
test "Xiangqi FEN retains the 60-move draw across export and reload" {
  let before = @xiangqi.XiangqiGame::from_fen(
    "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 119 60",
  ).unwrap()
  let drawn = play_xq_seq(before, ["a8a7"])
  assert_eq(drawn.outcome(), @core.GameOutcome::Draw)
  assert_eq(drawn.to_fen(), "3k5/9/R8/8p/9/9/9/9/9/1R3K3 b - - 120 60")
  let restored = @xiangqi.XiangqiGame::from_fen(drawn.to_fen()).unwrap()
  assert_eq(restored.outcome(), @core.GameOutcome::Draw)
  assert_eq(restored.legal_moves().length(), 0)
}

///|
test "Xiangqi FEN accepts legacy move numbers and resets the clock on capture" {
  let legacy = @xiangqi.XiangqiGame::from_fen(
    "3k5/R8/9/8p/9/9/9/9/9/1R3K3 r - - 61",
  ).unwrap()
  assert_eq(legacy.to_fen(), "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 61")
  let game = play_xq_seq(@xiangqi.XiangqiGame::initial(), ["h2e2", "h9g7"])
  assert_true(game.to_fen().has_suffix(" w - - 2 2"))
  let captured = play_xq_seq(game, ["e2e6"])
  assert_true(captured.to_fen().has_suffix(" b - - 0 2"))
}
