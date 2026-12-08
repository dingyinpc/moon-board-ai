///|
/// Immutable International Chess state wrapping `@moonchess.Position` (bitboard, perft-verified)
/// with full FIDE draw adjudication (stalemate, 50-move rule, threefold repetition,
/// and insufficient material).
#derive(Eq, @debug.Debug)
pub struct ChessGame {
  pos : @moonchess.Position
  /// Zobrist hashes since the last irreversible move (for O(n) threefold-repetition detection).
  rep_hashes : Array[UInt64]
}

///|
/// Creates the standard Chess starting position.
pub fn ChessGame::startpos() -> ChessGame {
  let pos = @moonchess.Position::startpos()
  { pos, rep_hashes: [pos.zobrist_hash()], }
}

///|
/// Parses a standard FEN string into a `ChessGame`.
pub fn ChessGame::from_fen(fen : String) -> Result[ChessGame, String] {
  match @moonchess.Position::try_from_fen(fen) {
    Ok(pos) => Ok({ pos, rep_hashes: [pos.zobrist_hash()], })
    Err(err) => Err(err.message())
  }
}

///|
/// Exports the current position as a standard FEN string.
pub fn ChessGame::to_fen(self : ChessGame) -> String {
  self.pos.to_fen()
}

///|
/// Exposes the underlying `@moonchess.Position` for inspection and evaluation.
pub fn ChessGame::position(self : ChessGame) -> @moonchess.Position {
  self.pos
}

///|
pub fn ChessGame::in_check(self : ChessGame) -> Bool {
  self.pos.in_check(self.pos.turn())
}

///|
pub fn ChessGame::halfmove_clock(self : ChessGame) -> Int32 {
  self.pos.halfmove_clock()
}

///|
pub fn ChessGame::fullmove_number(self : ChessGame) -> Int32 {
  self.pos.fullmove_number()
}

///|
/// Counts how many times the current position has occurred in the current irreversible span.
pub fn ChessGame::repetition_count(self : ChessGame) -> Int32 {
  let target = self.pos.zobrist_hash()
  let mut cnt = 0
  for h in self.rep_hashes {
    if h == target {
      cnt += 1
    }
  }
  cnt
}

///|
fn color_to_side(c : @moonchess.Color) -> @core.Side {
  match c {
    White => First
    Black => Second
  }
}

///|
/// Packs a `@moonchess.Move` into a compact 18-bit `@core.Action`.
pub fn encode_chess_move(mv : @moonchess.Move) -> @core.Action {
  let from_i = mv.from.index()
  let to_i = mv.to.index()
  let kind_i = match mv.kind {
    Normal => 0
    DoublePawnPush => 1
    EnPassant => 2
    CastleKingside => 3
    CastleQueenside => 4
    Promotion => 5
  }
  let promo_i = match mv.promotion {
    None => 0
    Some(Knight) => 1
    Some(Bishop) => 2
    Some(Rook) => 3
    Some(Queen) => 4
    Some(_) => 0
  }
  @core.Action::new(from_i | (to_i << 6) | (kind_i << 12) | (promo_i << 15))
}

///|
/// Unpacks a `@core.Action` back into a `@moonchess.Move`.
pub fn decode_chess_move(action : @core.Action) -> @moonchess.Move? {
  let raw = action.raw()
  if raw < 0 {
    return None
  }
  let from_sq = match @moonchess.Square::from_index(raw & 63) {
    Some(s) => s
    None => return None
  }
  let to_sq = match @moonchess.Square::from_index((raw >> 6) & 63) {
    Some(s) => s
    None => return None
  }
  let kind : @moonchess.MoveKind = match (raw >> 12) & 7 {
    0 => Normal
    1 => DoublePawnPush
    2 => EnPassant
    3 => CastleKingside
    4 => CastleQueenside
    5 => Promotion
    _ => return None
  }
  let promotion : @moonchess.PieceKind? = match (raw >> 15) & 7 {
    0 => None
    1 => Some(Knight)
    2 => Some(Bishop)
    3 => Some(Rook)
    4 => Some(Queen)
    _ => return None
  }
  Some({ from: from_sq, to: to_sq, kind, promotion, })
}

///|
/// Checks FIDE insufficient mating material (K vs K, K+N vs K, K+B vs K, K+B vs K+B same color).
pub fn ChessGame::is_insufficient_material(self : ChessGame) -> Bool {
  let p = self.pos
  if !p.pieces_of(White, Pawn).is_empty() ||
    !p.pieces_of(Black, Pawn).is_empty() ||
    !p.pieces_of(White, Rook).is_empty() ||
    !p.pieces_of(Black, Rook).is_empty() ||
    !p.pieces_of(White, Queen).is_empty() ||
    !p.pieces_of(Black, Queen).is_empty() {
    return false
  }
  let wn = p.pieces_of(White, Knight).count()
  let bn = p.pieces_of(Black, Knight).count()
  let wb_bb = p.pieces_of(White, Bishop)
  let bb_bb = p.pieces_of(Black, Bishop)
  let wb = wb_bb.count()
  let bb = bb_bb.count()
  let total_minors = wn + bn + wb + bb
  if total_minors <= 1 {
    return true
  }
  // K+B vs K+B with bishops on same square color
  if total_minors == 2 && wb == 1 && bb == 1 {
    match (wb_bb.first(), bb_bb.first()) {
      (Some(sq_w), Some(sq_b)) => return sq_w.is_light() == sq_b.is_light()
      _ => ()
    }
  }
  false
}

///|
pub fn ChessGame::side_to_move(self : ChessGame) -> @core.Side {
  color_to_side(self.pos.turn())
}

///|
pub fn ChessGame::position_hash(self : ChessGame) -> UInt64 {
  self.pos.zobrist_hash()
}

///|
fn has_any_legal_chess_move(pos : @moonchess.Position) -> Bool {
  for mv in pos.pseudo_legal_moves() {
    if pos.is_legal(mv) {
      return true
    }
  }
  false
}

///|
/// Computes FIDE game outcome: checkmate, stalemate, 50-move, threefold repetition, or insufficient material.
pub fn ChessGame::outcome(self : ChessGame) -> @core.GameOutcome {
  if self.pos.halfmove_clock() >= 100 {
    return Draw
  }
  if self.repetition_count() >= 3 {
    return Draw
  }
  if self.is_insufficient_material() {
    return Draw
  }
  if !has_any_legal_chess_move(self.pos) {
    if self.pos.in_check(self.pos.turn()) {
      return Win(color_to_side(self.pos.turn().opposite()))
    } else {
      return Draw
    }
  }
  Ongoing
}

///|
pub fn ChessGame::legal_moves(self : ChessGame) -> Array[@core.Action] {
  if self.pos.halfmove_clock() >= 100 ||
    self.repetition_count() >= 3 ||
    self.is_insufficient_material() {
    return []
  }
  let raw_moves = self.pos.legal_moves()
  let out : Array[@core.Action] = Array(capacity=raw_moves.length())
  for mv in raw_moves {
    out.push(encode_chess_move(mv))
  }
  out
}

///|
pub fn ChessGame::apply_move(
  self : ChessGame,
  action : @core.Action,
) -> ChessGame {
  match decode_chess_move(action) {
    Some(mv) => {
      let next_pos = self.pos.make_move(mv)
      let next_hash = next_pos.zobrist_hash()
      let next_reps : Array[UInt64] = if next_pos.halfmove_clock() == 0 {
        [next_hash]
      } else {
        let copy = self.rep_hashes.copy()
        copy.push(next_hash)
        copy
      }
      { pos: next_pos, rep_hashes: next_reps, }
    }
    None => self
  }
}

///|
/// Formats an action in standard UCI coordinate notation (e.g. `"e2e4"`, `"e7e8q"`).
pub fn ChessGame::format_move(
  _self : ChessGame,
  action : @core.Action,
) -> String {
  match decode_chess_move(action) {
    Some(mv) => mv.to_uci()
    None => "0000"
  }
}

///|
/// Parses a UCI move string (case-insensitive, e.g. `"e2e4"`, `"e1g1"`, `"a7a8q"`)
/// and validates legality in the current position.
pub fn ChessGame::parse_move(self : ChessGame, text : String) -> @core.Action? {
  if self.outcome().is_terminal() {
    return None
  }
  let clean = text.trim().to_owned().to_lower()
  for mv in self.pos.legal_moves() {
    if mv.to_uci() == clean {
      return Some(encode_chess_move(mv))
    }
  }
  None
}

///|
pub fn ChessGame::render(self : ChessGame) -> String {
  self.pos.to_ascii()
}

///|
pub fn ChessGame::render_unicode(self : ChessGame) -> String {
  self.pos.to_unicode()
}

///|
pub impl @core.BoardGame for ChessGame with fn game_name(_self) {
  "chess"
}

///|
pub impl @core.BoardGame for ChessGame with fn side_to_move(self) {
  self.side_to_move()
}

///|
pub impl @core.BoardGame for ChessGame with fn legal_moves(self) {
  self.legal_moves()
}

///|
pub impl @core.BoardGame for ChessGame with fn apply_move(self, action) {
  self.apply_move(action)
}

///|
pub impl @core.BoardGame for ChessGame with fn outcome(self) {
  self.outcome()
}

///|
pub impl @core.BoardGame for ChessGame with fn position_hash(self) {
  self.position_hash()
}

///|
pub impl @core.BoardGame for ChessGame with fn format_move(self, action) {
  self.format_move(action)
}

///|
pub impl @core.BoardGame for ChessGame with fn parse_move(self, text) {
  self.parse_move(text)
}

///|
pub impl @core.BoardGame for ChessGame with fn render(self) {
  self.render()
}
