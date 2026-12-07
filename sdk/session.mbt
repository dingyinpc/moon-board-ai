///|
/// Single ply recorded in a `GameSession` move history.
#derive(Eq, @debug.Debug)
pub(all) struct MoveRecord {
  ply : Int32
  side : @core.Side
  action : @core.Action
  notation : String
  position_hash : UInt64
}

///|
/// Errors returned by `GameSession` operations.
#derive(Eq, @debug.Debug)
pub(all) enum SessionError {
  GameAlreadyOver
  IllegalMove(String)
  NothingToUndo
  NothingToRedo
  EngineReturnedNoMove
}

///|
/// Stateful game session managing board history, undo/redo, repetition counts,
/// AI move execution, and explainable Top-K hints for any `@core.BoardGame`.
pub struct GameSession[G] {
  states : Array[G]
  records : Array[MoveRecord]
  mut cursor : Int32
}

///|
/// Creates a new session starting at `initial`.
pub fn[G] GameSession::new(initial : G) -> GameSession[G] {
  { states: [initial], records: [], cursor: 0, }
}

///|
/// Returns the active board state at the current history cursor.
pub fn[G] GameSession::current(self : GameSession[G]) -> G {
  self.states[self.cursor]
}

///|
/// Number of plies applied from the initial state to the active cursor.
pub fn[G] GameSession::ply_count(self : GameSession[G]) -> Int32 {
  self.cursor
}

///|
pub fn[G] GameSession::can_undo(self : GameSession[G]) -> Bool {
  self.cursor > 0
}

///|
pub fn[G] GameSession::can_redo(self : GameSession[G]) -> Bool {
  self.cursor + 1 < self.states.length()
}

///|
/// Returns a copy of the played move records up to the current cursor.
pub fn[G] GameSession::history(self : GameSession[G]) -> Array[MoveRecord] {
  let out : Array[MoveRecord] = []
  for i in 0..<self.cursor {
    out.push(self.records[i])
  }
  out
}

///|
pub fn[G : @core.BoardGame] GameSession::side_to_move(
  self : GameSession[G],
) -> @core.Side {
  @core.BoardGame::side_to_move(self.current())
}

///|
pub fn[G : @core.BoardGame] GameSession::outcome(
  self : GameSession[G],
) -> @core.GameOutcome {
  @core.BoardGame::outcome(self.current())
}

///|
pub fn[G : @core.BoardGame] GameSession::legal_moves(
  self : GameSession[G],
) -> Array[@core.Action] {
  @core.BoardGame::legal_moves(self.current())
}

///|
pub fn[G : @core.BoardGame] GameSession::legal_notations(
  self : GameSession[G],
) -> Array[String] {
  let cur = self.current()
  let moves = @core.BoardGame::legal_moves(cur)
  let out : Array[String] = []
  for mv in moves {
    out.push(@core.BoardGame::format_move(cur, mv))
  }
  out
}

///|
/// Counts how many times the current position hash appears in the active timeline.
pub fn[G : @core.BoardGame] GameSession::repetition_count(
  self : GameSession[G],
) -> Int32 {
  let target = @core.BoardGame::position_hash(self.current())
  let mut count = 0
  for i in 0..<=self.cursor {
    if @core.BoardGame::position_hash(self.states[i]) == target {
      count += 1
    }
  }
  count
}

///|
fn[G : @core.BoardGame] GameSession::commit_move(
  self : GameSession[G],
  cur : G,
  action : @core.Action,
) -> MoveRecord {
  let notation = @core.BoardGame::format_move(cur, action)
  let mover = @core.BoardGame::side_to_move(cur)
  let next_state = @core.BoardGame::apply_move(cur, action)
  let next_hash = @core.BoardGame::position_hash(next_state)
  // Truncate redo history if we branched after an undo
  while self.states.length() > self.cursor + 1 {
    ignore(self.states.pop())
  }
  while self.records.length() > self.cursor {
    ignore(self.records.pop())
  }
  self.states.push(next_state)
  let record : MoveRecord = {
    ply: self.cursor + 1,
    side: mover,
    action,
    notation,
    position_hash: next_hash,
  }
  self.records.push(record)
  self.cursor += 1
  record
}

///|
/// Validates and plays an `@core.Action`, truncating any redo branch.
pub fn[G : @core.BoardGame] GameSession::play_action(
  self : GameSession[G],
  action : @core.Action,
) -> Result[MoveRecord, SessionError] {
  let cur = self.current()
  if @core.BoardGame::outcome(cur).is_terminal() {
    return Err(GameAlreadyOver)
  }
  let legals = @core.BoardGame::legal_moves(cur)
  let mut found = false
  for mv in legals {
    if mv == action {
      found = true
      break
    }
  }
  if !found {
    return Err(IllegalMove(@core.BoardGame::format_move(cur, action)))
  }
  Ok(self.commit_move(cur, action))
}

///|
/// Parses a move notation string using the game's full-legality parser and plays it
/// while preserving undo/redo history (including off-radius human moves in pruned games
/// such as 15x15 Gomoku).
pub fn[G : @core.BoardGame] GameSession::play_notation(
  self : GameSession[G],
  notation : String,
) -> Result[MoveRecord, SessionError] {
  let cur = self.current()
  if @core.BoardGame::outcome(cur).is_terminal() {
    return Err(GameAlreadyOver)
  }
  match @core.BoardGame::parse_move(cur, notation) {
    Some(action) => Ok(self.commit_move(cur, action))
    None => Err(IllegalMove(notation))
  }
}

///|
/// Steps back one ply in history.
pub fn[G] GameSession::undo(self : GameSession[G]) -> Result[G, SessionError] {
  if self.cursor <= 0 {
    return Err(NothingToUndo)
  }
  self.cursor -= 1
  Ok(self.current())
}

///|
/// Steps back up to two plies (convenient for human-vs-AI turn rollback).
/// Returns the actual number of plies undone.
pub fn[G] GameSession::undo_turn(self : GameSession[G]) -> Int32 {
  let mut undone = 0
  while undone < 2 && self.cursor > 0 {
    self.cursor -= 1
    undone += 1
  }
  undone
}

///|
/// Steps forward one ply along an undone branch.
pub fn[G] GameSession::redo(self : GameSession[G]) -> Result[G, SessionError] {
  if self.cursor + 1 >= self.states.length() {
    return Err(NothingToRedo)
  }
  self.cursor += 1
  Ok(self.current())
}

///|
/// Computes explainable Top-K move hints without mutating session state.
pub fn[G : @core.EvaluatableGame] GameSession::hint(
  self : GameSession[G],
  engine : @baselines.EngineKind,
) -> @core.SearchResult {
  @baselines.search_best(self.current(), engine)
}

///|
/// Computes explainable Top-K move hints using a preset difficulty level.
pub fn[G : @core.EvaluatableGame] GameSession::hint_by_difficulty(
  self : GameSession[G],
  difficulty : Difficulty,
  seed~ : UInt64 = 42UL,
  top_k~ : Int32 = 3,
) -> @core.SearchResult {
  self.hint(difficulty.to_engine(seed~, top_k~))
}

///|
/// Runs the selected AI engine and applies its chosen move to the session.
pub fn[G : @core.EvaluatableGame] GameSession::ai_move(
  self : GameSession[G],
  engine : @baselines.EngineKind,
) -> Result[(MoveRecord, @core.SearchResult), SessionError] {
  if @core.BoardGame::outcome(self.current()).is_terminal() {
    return Err(GameAlreadyOver)
  }
  let res = @baselines.search_best(self.current(), engine)
  match res.best_action {
    Some(action) =>
      match self.play_action(action) {
        Ok(rec) => Ok((rec, res))
        Err(e) => Err(e)
      }
    None => Err(EngineReturnedNoMove)
  }
}

///|
/// Runs a preset-difficulty AI move and applies it to the session.
pub fn[G : @core.EvaluatableGame] GameSession::ai_move_by_difficulty(
  self : GameSession[G],
  difficulty : Difficulty,
  seed~ : UInt64 = 42UL,
  top_k~ : Int32 = 3,
) -> Result[(MoveRecord, @core.SearchResult), SessionError] {
  self.ai_move(difficulty.to_engine(seed~, top_k~))
}
