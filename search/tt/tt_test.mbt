///|
test "ZobristTable is deterministic and self-inverting" {
  let t1 = @tt.ZobristTable::new(64, 12, seed=42UL)
  let t2 = @tt.ZobristTable::new(64, 12, seed=42UL)
  assert_eq(t1.piece_key(10, 3), t2.piece_key(10, 3))
  assert_not_eq(t1.piece_key(10, 3), t1.piece_key(10, 4))
  assert_eq(t1.side_key(), t2.side_key())
  let h0 = 0UL
  let h1 = t1.toggle_piece(h0, 10, 3)
  let h2 = t1.toggle_side(h1)
  let h3 = t1.toggle_piece(h2, 10, 3)
  let h4 = t1.toggle_side(h3)
  assert_eq(h4, h0)
  // Out of bounds returns 0 without panic
  assert_eq(t1.piece_key(-1, 0), 0UL)
  assert_eq(t1.piece_key(64, 0), 0UL)
}

///|
test "TranspositionTable store, probe, and depth replacement" {
  let table = @tt.TranspositionTable::new(size_pow2=10)
  assert_eq(table.capacity(), 1024)
  assert_eq(table.probe(0x1234UL), None)
  let mv1 = @core.Action::new(7)
  table.store(0x1234UL, 4, 150, @tt.Bound::Exact, mv1)
  match table.probe(0x1234UL) {
    Some(entry) => {
      assert_eq(entry.depth, 4)
      assert_eq(entry.score, 150)
      assert_eq(entry.bound, @tt.Bound::Exact)
      assert_eq(entry.best_action, mv1)
    }
    None => fail("expected TT hit")
  }
  assert_eq(table.hits(), 1)
  // Collision at same slot (0x1234 + 1024) with shallower depth should NOT evict depth 4 in same generation
  let collide_key = 0x1234UL + 1024UL
  table.store(collide_key, 2, -20, @tt.Bound::Upper, @core.Action::new(9))
  assert_true(table.probe(0x1234UL) is Some(_))
  assert_eq(table.probe(collide_key), None)
  // Advancing generation allows stale entry eviction
  table.next_generation()
  table.store(collide_key, 2, -20, @tt.Bound::Upper, @core.Action::new(9))
  assert_true(table.probe(collide_key) is Some(_))
}

///|
test "Mate score normalization roundtrip" {
  let mate_in_3_plies = @core.MATE_SCORE - 3
  let stored = @tt.score_to_tt(mate_in_3_plies, 2)
  assert_eq(@tt.score_from_tt(stored, 2), mate_in_3_plies)
  let mated_in_4_plies = -(@core.MATE_SCORE - 4)
  let stored_neg = @tt.score_to_tt(mated_in_4_plies, 3)
  assert_eq(@tt.score_from_tt(stored_neg, 3), mated_in_4_plies)
  // Non-mate scores are unchanged
  assert_eq(@tt.score_to_tt(250, 5), 250)
  assert_eq(@tt.score_from_tt(250, 5), 250)
}
