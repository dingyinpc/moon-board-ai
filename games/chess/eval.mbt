///|
/// Standard centipawn piece values for evaluation and MVV-LVA move ordering.
fn piece_value(kind : @moonchess.PieceKind) -> Int32 {
  match kind {
    Pawn => 100
    Knight => 320
    Bishop => 330
    Rook => 500
    Queen => 900
    King => 20000
  }
}

///|
/// Phase weights for tapered middlegame/endgame interpolation (max phase = 24).
fn phase_weight(kind : @moonchess.PieceKind) -> Int32 {
  match kind {
    Knight | Bishop => 1
    Rook => 2
    Queen => 4
    Pawn | King => 0
  }
}

///|
/// Piece-Square Tables (White's perspective, index 0 = a8 .. index 63 = h1).
let pst_pawn : FixedArray[Int32] = [
  0, 0, 0, 0, 0, 0, 0, 0, 50, 50, 50, 50, 50, 50, 50, 50, 10, 10, 20, 30, 30, 20,
  10, 10, 5, 5, 10, 27, 27, 10, 5, 5, 0, 0, 0, 24, 24, 0, 0, 0, 5, -5, -10, 0, 0,
  -10, -5, 5, 5, 10, 10, -20, -20, 10, 10, 5, 0, 0, 0, 0, 0, 0, 0, 0,
]

///|
let pst_knight : FixedArray[Int32] = [
  -50, -40, -30, -30, -30, -30, -40, -50, -40, -20, 0, 0, 0, 0, -20, -40, -30, 0,
  10, 15, 15, 10, 0, -30, -30, 5, 15, 20, 20, 15, 5, -30, -30, 0, 15, 20, 20, 15,
  0, -30, -30, 5, 10, 15, 15, 10, 5, -30, -40, -20, 0, 5, 5, 0, -20, -40, -50, -40,
  -30, -30, -30, -30, -40, -50,
]

///|
let pst_bishop : FixedArray[Int32] = [
  -20, -10, -10, -10, -10, -10, -10, -20, -10, 0, 0, 0, 0, 0, 0, -10, -10, 0, 5,
  10, 10, 5, 0, -10, -10, 5, 5, 10, 10, 5, 5, -10, -10, 0, 10, 10, 10, 10, 0, -10,
  -10, 10, 10, 10, 10, 10, 10, -10, -10, 5, 0, 0, 0, 0, 5, -10, -20, -10, -10, -10,
  -10, -10, -10, -20,
]

///|
let pst_rook : FixedArray[Int32] = [
  0, 0, 0, 0, 0, 0, 0, 0, 5, 10, 10, 10, 10, 10, 10, 5, -5, 0, 0, 0, 0, 0, 0, -5,
  -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, -5,
  0, 0, 0, 0, 0, 0, -5, 0, 0, 0, 5, 5, 0, 0, 0,
]

///|
let pst_queen : FixedArray[Int32] = [
  -20, -10, -10, -5, -5, -10, -10, -20, -10, 0, 0, 0, 0, 0, 0, -10, -10, 0, 5, 5,
  5, 5, 0, -10, -5, 0, 5, 5, 5, 5, 0, -5, 0, 0, 5, 5, 5, 5, 0, -5, -10, 5, 5, 5,
  5, 5, 0, -10, -10, 0, 5, 0, 0, 0, 0, -10, -20, -10, -10, -5, -5, -10, -10, -20,
]

///|
let pst_king_mg : FixedArray[Int32] = [
  -30, -40, -40, -50, -50, -40, -40, -30, -30, -40, -40, -50, -50, -40, -40, -30,
  -30, -40, -40, -50, -50, -40, -40, -30, -30, -40, -40, -50, -50, -40, -40, -30,
  -20, -30, -30, -40, -40, -30, -30, -20, -10, -20, -20, -20, -20, -20, -20, -10,
  20, 20, 0, 0, 0, 0, 20, 20, 20, 30, 10, 0, 0, 10, 30, 20,
]

///|
let pst_king_eg : FixedArray[Int32] = [
  -50, -40, -30, -20, -20, -30, -40, -50, -30, -20, -10, 0, 0, -10, -20, -30, -30,
  -10, 20, 30, 30, 20, -10, -30, -30, -10, 30, 40, 40, 30, -10, -30, -30, -10, 30,
  40, 40, 30, -10, -30, -30, -10, 20, 30, 30, 20, -10, -30, -30, -30, 0, 0, 0, 0,
  -30, -30, -50, -30, -30, -30, -30, -30, -30, -50,
]

///|
fn pst_index(color : @moonchess.Color, sq : @moonchess.Square) -> Int32 {
  match color {
    White => (7 - sq.rank()) * 8 + sq.file()
    Black => sq.rank() * 8 + sq.file()
  }
}

///|
fn pst_bonus(
  kind : @moonchess.PieceKind,
  color : @moonchess.Color,
  sq : @moonchess.Square,
  is_endgame : Bool,
) -> Int32 {
  let idx = pst_index(color, sq)
  match kind {
    Pawn => pst_pawn[idx]
    Knight => pst_knight[idx]
    Bishop => pst_bishop[idx]
    Rook => pst_rook[idx]
    Queen => pst_queen[idx]
    King => if is_endgame { pst_king_eg[idx] } else { pst_king_mg[idx] }
  }
}

///|
/// Static heuristic evaluation (in centipawns) from the side-to-move's perspective.
/// Combines material balance, tapered middlegame/endgame Piece-Square Tables,
/// bishop pair bonus, and side-to-move tempo.
pub fn ChessGame::evaluate(self : ChessGame) -> Int32 {
  let p = self.pos
  let mut mg_white = 0
  let mut eg_white = 0
  let mut mg_black = 0
  let mut eg_black = 0
  let mut phase = 0
  let kinds : Array[@moonchess.PieceKind] = [
    Pawn,
    Knight,
    Bishop,
    Rook,
    Queen,
    King,
  ]
  for kind in kinds {
    let base = match kind {
      King => 0
      _ => piece_value(kind)
    }
    let pw = phase_weight(kind)
    // White pieces
    let wb = p.pieces_of(White, kind)
    for sq in wb.squares() {
      phase += pw
      mg_white += base + pst_bonus(kind, White, sq, false)
      eg_white += base + pst_bonus(kind, White, sq, true)
    }
    // Black pieces
    let bb = p.pieces_of(Black, kind)
    for sq in bb.squares() {
      phase += pw
      mg_black += base + pst_bonus(kind, Black, sq, false)
      eg_black += base + pst_bonus(kind, Black, sq, true)
    }
  }
  // Bishop pair bonus
  if p.pieces_of(White, Bishop).count() >= 2 {
    mg_white += 30
    eg_white += 45
  }
  if p.pieces_of(Black, Bishop).count() >= 2 {
    mg_black += 30
    eg_black += 45
  }
  let clamped_phase = if phase > 24 { 24 } else { phase }
  let mg_diff = mg_white - mg_black
  let eg_diff = eg_white - eg_black
  let white_score = (mg_diff * clamped_phase + eg_diff * (24 - clamped_phase)) /
    24
  let tempo = 10
  match p.turn() {
    White => white_score + tempo
    Black => -white_score + tempo
  }
}

///|
/// MVV-LVA + promotion + castling + positional move ordering priority.
pub fn ChessGame::move_priority(
  self : ChessGame,
  action : @core.Action,
) -> Int32 {
  let mv = match decode_chess_move(action) {
    Some(m) => m
    None => return 0
  }
  let p = self.pos
  let mut score = 0
  if mv.is_capture(p) {
    let victim_val = match mv.kind {
      EnPassant => piece_value(Pawn)
      _ =>
        match p.piece_at(mv.to) {
          Some(victim) => piece_value(victim.kind())
          None => 100
        }
    }
    let attacker_val = match p.piece_at(mv.from) {
      Some(att) => piece_value(att.kind())
      None => 100
    }
    score += 100000 + victim_val * 10 - attacker_val
  }
  match mv.promotion {
    Some(promo) => score += 90000 + piece_value(promo)
    None => ()
  }
  if mv.is_castling() {
    score += 4000
  }
  // Small PST improvement tie-breaker for quiet moves
  match p.piece_at(mv.from) {
    Some(piece) =>
      score += pst_bonus(piece.kind(), piece.color(), mv.to, false) -
        pst_bonus(piece.kind(), piece.color(), mv.from, false)
    None => ()
  }
  score
}

///|
/// Returns capture and promotion moves for Quiescence Search to prevent horizon blunders.
pub fn ChessGame::tactical_moves(self : ChessGame) -> Array[@core.Action] {
  let out : Array[@core.Action] = []
  if self.pos.halfmove_clock() >= 100 ||
    self.repetition_count() >= 3 ||
    self.is_insufficient_material() {
    return out
  }
  let p = self.pos
  for mv in p.legal_moves() {
    if mv.is_capture(p) || mv.is_promotion() {
      out.push(encode_chess_move(mv))
    }
  }
  out
}

///|
pub impl @core.EvaluatableGame for ChessGame with fn evaluate(self) {
  self.evaluate()
}

///|
pub impl @core.EvaluatableGame for ChessGame with fn tactical_moves(self) {
  self.tactical_moves()
}

///|
pub impl @core.EvaluatableGame for ChessGame with fn move_priority(self, action) {
  self.move_priority(action)
}
