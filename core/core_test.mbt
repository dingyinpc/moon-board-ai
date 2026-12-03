///|
test "Side opposite and index" {
  assert_eq(@core.Side::First.opposite(), @core.Side::Second)
  assert_eq(@core.Side::Second.opposite(), @core.Side::First)
  assert_eq(@core.Side::First.index(), 0)
  assert_eq(@core.Side::Second.index(), 1)
}

///|
test "GameOutcome terminal and reward symmetry" {
  assert_false(@core.GameOutcome::Ongoing.is_terminal())
  assert_true(@core.GameOutcome::Draw.is_terminal())
  assert_true(@core.GameOutcome::Win(@core.Side::First).is_terminal())
  assert_eq(@core.GameOutcome::Ongoing.reward_for(@core.Side::First), None)
  assert_eq(@core.GameOutcome::Draw.reward_for(@core.Side::First), Some(0.0))
  assert_eq(
    @core.GameOutcome::Win(@core.Side::First).reward_for(@core.Side::First),
    Some(1.0),
  )
  assert_eq(
    @core.GameOutcome::Win(@core.Side::First).reward_for(@core.Side::Second),
    Some(-1.0),
  )
}

///|
test "Action validity and mate score helpers" {
  let valid = @core.Action::new(42)
  let invalid = @core.Action::none()
  assert_true(valid.is_valid())
  assert_eq(valid.raw(), 42)
  assert_false(invalid.is_valid())
  assert_true(@core.is_mate_score(@core.MATE_SCORE - 1))
  assert_true(@core.is_mate_score(-(@core.MATE_SCORE - 3)))
  assert_false(@core.is_mate_score(350))
  assert_eq(@core.mate_in_moves(@core.MATE_SCORE - 1), Some(1))
  assert_eq(@core.mate_in_moves(@core.MATE_SCORE - 3), Some(2))
  assert_eq(@core.mate_in_moves(-(@core.MATE_SCORE - 2)), Some(-1))
  assert_eq(@core.mate_in_moves(120), None)
}

///|
test "Rng is deterministic and bounded" {
  let a = @core.Rng::new(12345UL)
  let b = @core.Rng::new(12345UL)
  let c = @core.Rng::new(0UL)
  assert_not_eq(c.next_u64(), 0UL)
  for _ in 0..<20 {
    assert_eq(a.next_u64(), b.next_u64())
  }
  for _ in 0..<50 {
    let x = a.next_int(7)
    assert_true(x >= 0 && x < 7)
    let d = a.next_double()
    assert_true(d >= 0.0 && d < 1.0)
  }
}
