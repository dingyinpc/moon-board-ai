///|
/// Shared deterministic Zobrist table for 9x10 Xiangqi boards (90 squares x 14 piece states).
let xiangqi_zobrist : @tt.ZobristTable = @tt.ZobristTable::new(
  90,
  14,
  seed=0x7869616E67716901UL,
)

///|
fn xq_side_to_core(s : @xq.Side) -> @core.Side {
  match s {
    Red => First
    Black => Second
  }
}

///|
fn xq_piece_index(piece : @xq.Piece) -> Int32 {
  let base = match piece.kind {
    King => 0
    Advisor => 1
    Elephant => 2
    Horse => 3
    Rook => 4
    Cannon => 5
    Pawn => 6
  }
  match piece.side {
    Red => base
    Black => base + 7
  }
}

///|
fn compute_board_hash(board : @xq.Board) -> UInt64 {
  let mut h = 0UL
  for idx in 0..<90 {
    match board.squares[idx] {
      Some(p) => h = xiangqi_zobrist.toggle_piece(h, idx, xq_piece_index(p))
      None => ()
    }
  }
  if board.side() == Black {
    h = xiangqi_zobrist.toggle_side(h)
  }
  h
}

///|
/// Immutable Chinese Chess (Xiangqi) state wrapping `@xq.Board` with
/// incremental Zobrist hashing, threefold-repetition draw, and perpetual-check
/// (`长将判负`) adjudication.
#derive(Eq, @debug.Debug)
pub struct XiangqiGame {
  board : @xq.Board
  hash : UInt64
  rep_hashes : Array[UInt64]
  movers : Array[@core.Side]
  checks : Array[Bool]
  non_capture_plies : Int32
}

///|
/// Creates the standard Chinese Chess starting position (Red to move).
pub fn XiangqiGame::initial() -> XiangqiGame {
  let board = @xq.Board::initial()
  let hash = compute_board_hash(board)
  {
    board,
    hash,
    rep_hashes: [hash],
    movers: [],
    checks: [],
    non_capture_plies: 0,
  }
}

///|
fn parse_fen_halfmove_clock(fen : String) -> Int32 {
  let tokens : Array[String] = []
  let cur = StringBuilder()
  let mut has_ch = false
  for ch in fen {
    if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
      if has_ch {
        tokens.push(cur.to_string())
        cur.reset()
        has_ch = false
      }
    } else {
      cur.write_char(ch)
      has_ch = true
    }
  }
  if has_ch {
    tokens.push(cur.to_string())
  }
  // Standard 6-field XiangqiFEN: <board> <side> - - <halfmove_clock> <fullmove>
  if tokens.length() >= 6 {
    let field = tokens[4]
    if field.length() > 0 {
      let mut val = 0
      let mut valid = true
      for ch in field {
        let d = ch.to_int() - '0'.to_int()
        if d < 0 || d > 9 {
          valid = false
          break
        }
        val = val * 10 + d
      }
      if valid {
        return val
      }
    }
  }
  0
}

///|
/// Parses a standard XiangqiFEN string into a `XiangqiGame` (including optional
/// halfmove no-capture clock for 60-move draw adjudication).
pub fn XiangqiGame::from_fen(fen : String) -> Result[XiangqiGame, String] {
  match @xq.parse_fen(fen) {
    Ok(board) => {
      let hash = compute_board_hash(board)
      Ok({
        board,
        hash,
        rep_hashes: [hash],
        movers: [],
        checks: [],
        non_capture_plies: parse_fen_halfmove_clock(fen),
      })
    }
    Err(err) => Err(err.to_string())
  }
}

///|
/// Exports the current board as a XiangqiFEN string.
pub fn XiangqiGame::to_fen(self : XiangqiGame) -> String {
  // The rules library emits a five-field FEN without the no-capture clock.
  let layout = self.board.to_fen().before(" ").unwrap()
  let side = if self.board.side().is_red() { "w" } else { "b" }
  "\{layout} \{side} - - \{self.non_capture_plies} \{self.board.move_number}"
}

///|
pub fn XiangqiGame::board(self : XiangqiGame) -> @xq.Board {
  self.board
}

///|
pub fn XiangqiGame::in_check(self : XiangqiGame) -> Bool {
  self.board.in_check(self.board.side())
}

///|
/// Packs a `@xq.Move` into a compact 16-bit `@core.Action` (`(from << 8) | to`).
pub fn encode_xiangqi_move(mv : @xq.Move) -> @core.Action {
  @core.Action::new((mv.from.index() << 8) | mv.to.index())
}

///|
/// Unpacks a `@core.Action` back into a `@xq.Move`.
pub fn decode_xiangqi_move(action : @core.Action) -> @xq.Move? {
  let raw = action.raw()
  if raw < 0 {
    return None
  }
  let from_idx = (raw >> 8) & 0xFF
  let to_idx = raw & 0xFF
  if from_idx >= 90 || to_idx >= 90 {
    return None
  }
  let from_pos = @xq.Pos::new(from_idx % 9, from_idx / 9)
  let to_pos = @xq.Pos::new(to_idx % 9, to_idx / 9)
  Some(@xq.Move::new(from_pos, to_pos))
}

///|
/// Counts occurrences of the current position hash since the last capture.
pub fn XiangqiGame::repetition_count(self : XiangqiGame) -> Int32 {
  let mut count = 0
  for h in self.rep_hashes {
    if h == self.hash {
      count += 1
    }
  }
  count
}

///|
fn XiangqiGame::check_streak(self : XiangqiGame, side : @core.Side) -> Int32 {
  let mut streak = 0
  let mut i = self.checks.length() - 1
  while i >= 0 {
    if self.movers[i] != side {
      i -= 1
      continue
    }
    if self.checks[i] {
      streak += 1
      i -= 1
    } else {
      break
    }
  }
  streak
}

///|
/// Detects perpetual check (`长将判负`): when a position repeats >= 3 times and one side
/// delivered consecutive checks on each cycle while the other did not, that side loses.
pub fn XiangqiGame::long_check_loser(self : XiangqiGame) -> @core.Side? {
  if self.repetition_count() < 3 {
    return None
  }
  let r_streak = self.check_streak(First)
  let b_streak = self.check_streak(Second)
  if r_streak >= 3 && b_streak < 3 {
    Some(First)
  } else if b_streak >= 3 && r_streak < 3 {
    Some(Second)
  } else {
    None
  }
}

///|
pub fn XiangqiGame::side_to_move(self : XiangqiGame) -> @core.Side {
  xq_side_to_core(self.board.side())
}

///|
pub fn XiangqiGame::position_hash(self : XiangqiGame) -> UInt64 {
  self.hash
}

///|
/// Computes Xiangqi outcome: checkmate/stalemate (困毙判负), perpetual check (`长将判负`),
/// threefold non-check repetition draw, and 120-ply no-capture draw (60 回合自然限着).
pub fn XiangqiGame::outcome(self : XiangqiGame) -> @core.GameOutcome {
  match self.board.result() {
    RedWins => return Win(First)
    BlackWins => return Win(Second)
    Ongoing => ()
  }
  match self.long_check_loser() {
    Some(loser) => return Win(loser.opposite())
    None => ()
  }
  if self.repetition_count() >= 3 {
    return Draw
  }
  if self.non_capture_plies >= 120 {
    return Draw
  }
  Ongoing
}

///|
pub fn XiangqiGame::legal_moves(self : XiangqiGame) -> Array[@core.Action] {
  if self.repetition_count() >= 3 || self.non_capture_plies >= 120 {
    return []
  }
  let raw_moves = self.board.legal_moves()
  let out : Array[@core.Action] = Array(capacity=raw_moves.length())
  for mv in raw_moves {
    out.push(encode_xiangqi_move(mv))
  }
  out
}

///|
pub fn XiangqiGame::apply_move(
  self : XiangqiGame,
  action : @core.Action,
) -> XiangqiGame {
  let mv = match decode_xiangqi_move(action) {
    Some(m) => m
    None => return self
  }
  let from_idx = mv.from.index()
  let to_idx = mv.to.index()
  let moving_piece = self.board.squares[from_idx]
  let captured_piece = self.board.squares[to_idx]
  let next_board = self.board.apply_move(mv)
  // Incremental Zobrist update
  let mut next_hash = self.hash
  match moving_piece {
    Some(p) => {
      let pidx = xq_piece_index(p)
      next_hash = xiangqi_zobrist.toggle_piece(next_hash, from_idx, pidx)
      next_hash = xiangqi_zobrist.toggle_piece(next_hash, to_idx, pidx)
    }
    None => ()
  }
  match captured_piece {
    Some(cp) =>
      next_hash = xiangqi_zobrist.toggle_piece(
        next_hash,
        to_idx,
        xq_piece_index(cp),
      )
    None => ()
  }
  next_hash = xiangqi_zobrist.toggle_side(next_hash)
  let mover = xq_side_to_core(self.board.side())
  let gave_check = next_board.in_check(next_board.side())
  match captured_piece {
    Some(_) =>
      // Captures are irreversible: reset repetition window
      {
        board: next_board,
        hash: next_hash,
        rep_hashes: [next_hash],
        movers: [mover],
        checks: [gave_check],
        non_capture_plies: 0,
      }
    None => {
      let next_reps = self.rep_hashes.copy()
      next_reps.push(next_hash)
      let next_movers = self.movers.copy()
      next_movers.push(mover)
      let next_checks = self.checks.copy()
      next_checks.push(gave_check)
      {
        board: next_board,
        hash: next_hash,
        rep_hashes: next_reps,
        movers: next_movers,
        checks: next_checks,
        non_capture_plies: self.non_capture_plies + 1,
      }
    }
  }
}

///|
/// Formats an action in standard ICCS / UCCI coordinate notation (e.g. `"h2e2"`).
pub fn XiangqiGame::format_move(
  self : XiangqiGame,
  action : @core.Action,
) -> String {
  match decode_xiangqi_move(action) {
    Some(mv) => self.board.move_to_iccs(mv)
    None => "0000"
  }
}

///|
/// Formats an action in traditional Chinese vertical notation (e.g. `"炮二平五"`).
pub fn XiangqiGame::format_move_chinese(
  self : XiangqiGame,
  action : @core.Action,
) -> String {
  match decode_xiangqi_move(action) {
    Some(mv) => self.board.move_to_chinese(mv)
    None => ""
  }
}

///|
/// Parses either ICCS/UCCI coordinate notation (`"h2e2"`) OR Chinese vertical notation (`"炮二平五"`).
pub fn XiangqiGame::parse_move(
  self : XiangqiGame,
  text : String,
) -> @core.Action? {
  if self.outcome().is_terminal() {
    return None
  }
  let trimmed = text.trim().to_owned()
  match self.board.move_from_iccs(trimmed.to_lower()) {
    Ok(mv) => return Some(encode_xiangqi_move(mv))
    Err(_) => ()
  }
  match self.board.move_from_chinese(trimmed) {
    Ok(mv) => Some(encode_xiangqi_move(mv))
    Err(_) => None
  }
}

///|
pub fn XiangqiGame::render(self : XiangqiGame) -> String {
  self.board.render_board()
}

///|
pub impl @core.BoardGame for XiangqiGame with fn game_name(_self) {
  "xiangqi"
}

///|
pub impl @core.BoardGame for XiangqiGame with fn side_to_move(self) {
  self.side_to_move()
}

///|
pub impl @core.BoardGame for XiangqiGame with fn legal_moves(self) {
  self.legal_moves()
}

///|
pub impl @core.BoardGame for XiangqiGame with fn apply_move(self, action) {
  self.apply_move(action)
}

///|
pub impl @core.BoardGame for XiangqiGame with fn outcome(self) {
  self.outcome()
}

///|
pub impl @core.BoardGame for XiangqiGame with fn position_hash(self) {
  self.position_hash()
}

///|
pub impl @core.BoardGame for XiangqiGame with fn format_move(self, action) {
  self.format_move(action)
}

///|
pub impl @core.BoardGame for XiangqiGame with fn parse_move(self, text) {
  self.parse_move(text)
}

///|
pub impl @core.BoardGame for XiangqiGame with fn render(self) {
  self.render()
}
