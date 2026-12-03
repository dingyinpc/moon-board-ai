///|
/// Tiny reversible 1D slider test game to verify undo/redo, repetition counts, and hints.
struct CounterGame {
  pos : Int32 // range [-2, 2], reaching +2 wins for First, -2 wins for Second
  turn : @core.Side
}

///|
fn CounterGame::new() -> CounterGame {
  { pos: 0, turn: First, }
}

///|
fn CounterGame::outcome(self : CounterGame) -> @core.GameOutcome {
  if self.pos >= 2 {
    Win(First)
  } else if self.pos <= -2 {
    Win(Second)
  } else {
    Ongoing
  }
}

///|
impl @core.BoardGame for CounterGame with fn game_name(_self) {
  "counter-game"
}

///|
impl @core.BoardGame for CounterGame with fn side_to_move(self) {
  self.turn
}

///|
impl @core.BoardGame for CounterGame with fn outcome(self) {
  self.outcome()
}

///|
impl @core.BoardGame for CounterGame with fn legal_moves(self) {
  if self.outcome().is_terminal() {
    []
  } else {
    [@core.Action::new(1), @core.Action::new(-1)]
  }
}

///|
impl @core.BoardGame for CounterGame with fn apply_move(self, action) {
  { pos: self.pos + action.raw(), turn: self.turn.opposite(), }
}

///|
impl @core.BoardGame for CounterGame with fn position_hash(self) {
  ((self.pos + 10) * 2 + self.turn.index()).to_uint64()
}

///|
impl @core.BoardGame for CounterGame with fn format_move(_self, action) {
  if action.raw() > 0 {
    "+1"
  } else {
    "-1"
  }
}

///|
impl @core.BoardGame for CounterGame with fn parse_move(_self, s) {
  if s == "+1" {
    Some(@core.Action::new(1))
  } else if s == "-1" {
    Some(@core.Action::new(-1))
  } else {
    None
  }
}

///|
impl @core.BoardGame for CounterGame with fn render(self) {
  "pos=\{self.pos}"
}

///|
impl @core.EvaluatableGame for CounterGame with fn evaluate(self) {
  match self.turn {
    First => self.pos * 100
    Second => -self.pos * 100
  }
}

///|
impl @core.EvaluatableGame for CounterGame with fn tactical_moves(_self) {
  []
}

///|
impl @core.EvaluatableGame for CounterGame with fn move_priority(_self, _action) {
  0
}

///|
test "GameSession play, undo, redo, branch truncation, and repetition counting" {
  let session = @sdk.GameSession::new(CounterGame::new())
  assert_eq(session.ply_count(), 0)
  assert_false(session.can_undo())
  assert_false(session.can_redo())
  assert_eq(session.repetition_count(), 1)
  // Illegal move rejected
  assert_true(session.play_notation("bad") is Err(_))
  // Play +1 then -1 -> returns to pos 0 with First to move (repetition count == 2)
  assert_true(session.play_notation("+1") is Ok(_))
  assert_true(session.play_notation("-1") is Ok(_))
  assert_eq(session.ply_count(), 2)
  assert_eq(session.repetition_count(), 2)
  // Undo and redo
  assert_true(session.undo() is Ok(_))
  assert_eq(session.ply_count(), 1)
  assert_true(session.can_redo())
  assert_true(session.redo() is Ok(_))
  assert_eq(session.ply_count(), 2)
  // undo_turn rolls back 2 plies
  assert_eq(session.undo_turn(), 2)
  assert_eq(session.ply_count(), 0)
  // Playing a new move truncates redo branch
  assert_true(session.play_notation("-1") is Ok(_))
  assert_false(session.can_redo())
  assert_eq(session.history().length(), 1)
}

///|
test "GameSession hints and preset difficulties work end-to-end" {
  let session = @sdk.GameSession::new(CounterGame::new())
  let hint = session.hint_by_difficulty(@sdk.Difficulty::Hard, top_k=2)
  assert_eq(hint.best_action, Some(@core.Action::new(1)))
  assert_eq(hint.top_moves.length(), 2)
  assert_eq(session.ply_count(), 0) // hint must not mutate state
  match session.ai_move_by_difficulty(@sdk.Difficulty::Master) {
    Ok((rec, _res)) => {
      assert_eq(rec.notation, "+1")
      assert_eq(session.ply_count(), 1)
    }
    Err(_) => fail("expected AI move to succeed")
  }
}
