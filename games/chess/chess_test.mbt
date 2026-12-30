///|
fn play_uci_seq(
  game : @chess.ChessGame,
  moves : Array[String],
) -> @chess.ChessGame raise {
  let mut g = game
  for m in moves {
    match g.parse_move(m) {
      Some(act) => g = g.apply_move(act)
      None => fail("illegal chess move: \{m} in fen \{g.to_fen()}")
    }
  }
  g
}

///|
test "Chess startpos, FEN roundtrip, and move encoding bijection" {
  let g0 = @chess.ChessGame::startpos()
  assert_eq(g0.side_to_move(), @core.Side::First)
  assert_eq(g0.legal_moves().length(), 20)
  assert_eq(
    g0.to_fen(),
    "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
  )
  // Verify every legal move roundtrips through Action encode/decode
  for act in g0.legal_moves() {
    match @chess.decode_chess_move(act) {
      Some(mv) => assert_eq(@chess.encode_chess_move(mv), act)
      None => fail("decode failed")
    }
  }
  let fen = "r3k2r/8/8/3pP3/8/8/8/R3K2R w Kq d6 0 12"
  match @chess.ChessGame::from_fen(fen) {
    Ok(g) => assert_eq(g.to_fen(), fen)
    Err(e) => fail(e)
  }
}

///|
test "Chess special rules: castling, en passant, promotion, fool's mate" {
  // Castling kingside + en passant on d6 in the same FEN
  let fen = "r3k2r/8/8/3pP3/8/8/8/R3K2R w Kq d6 0 12"
  let g = @chess.ChessGame::from_fen(fen).unwrap()
  assert_true(g.parse_move("e1g1") is Some(_)) // White O-O legal
  assert_true(g.parse_move("e1c1") is None) // White O-O-O no castling right
  let after_ep = play_uci_seq(g, ["e5d6"])
  // Captured pawn on d5 must vanish after en passant
  assert_true(
    after_ep.position().piece_at(@moonchess.Square::parse("d5").unwrap())
    is None,
  )
  // Promotion offers all 4 piece choices
  let promo_g = @chess.ChessGame::from_fen("8/P5k1/8/8/8/8/8/6K1 w - - 0 1").unwrap()
  assert_true(promo_g.parse_move("a7a8q") is Some(_))
  assert_true(promo_g.parse_move("a7a8r") is Some(_))
  assert_true(promo_g.parse_move("a7a8b") is Some(_))
  assert_true(promo_g.parse_move("a7a8n") is Some(_))
  // Fool's mate: 1. f3 e5 2. g4 Qh4# -> Black wins
  let mate = play_uci_seq(@chess.ChessGame::startpos(), [
    "f2f3", "e7e5", "g2g4", "d8h4",
  ])
  assert_eq(mate.outcome(), @core.GameOutcome::Win(@core.Side::Second))
}

///|
test "Chess draw rules: stalemate, 50-move, threefold repetition, insufficient material" {
  // Stalemate: Black king on h8 trapped by White queen g6 and king f7
  let stale = @chess.ChessGame::from_fen("7k/5K2/6Q1/8/8/8/8/8 b - - 0 1").unwrap()
  assert_eq(stale.outcome(), @core.GameOutcome::Draw)
  // 50-move draw
  let fifty = @chess.ChessGame::from_fen("8/8/8/8/8/2k5/2r5/2K5 w - - 100 60").unwrap()
  assert_eq(fifty.outcome(), @core.GameOutcome::Draw)
  // Insufficient material: K+N vs K
  let insuf = @chess.ChessGame::from_fen("8/8/8/4k3/8/8/4N3/4K3 w - - 0 1").unwrap()
  assert_eq(insuf.outcome(), @core.GameOutcome::Draw)
  // Threefold repetition via knight shuffling
  let rep = play_uci_seq(@chess.ChessGame::startpos(), [
    "g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8",
  ])
  assert_eq(rep.repetition_count(), 3)
  assert_eq(rep.outcome(), @core.GameOutcome::Draw)
}

///|
test "Checkmate takes precedence over the 100th halfmove, quiet moves still draw" {
  let start = @chess.ChessGame::from_fen(
    "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 99 90",
  ).unwrap()
  let mate = play_uci_seq(start, ["d1d8"])
  assert_eq(mate.halfmove_clock(), 100)
  assert_eq(mate.outcome(), @core.GameOutcome::Win(@core.Side::First))
  let reloaded = @chess.ChessGame::from_fen(mate.to_fen()).unwrap()
  assert_eq(reloaded.outcome(), mate.outcome())
  let quiet = play_uci_seq(start, ["d1d7"])
  assert_eq(quiet.halfmove_clock(), 100)
  assert_eq(quiet.outcome(), @core.GameOutcome::Draw)
}
