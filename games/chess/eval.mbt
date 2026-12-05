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
/// Parametric positional evaluation bonus in centipawns (White/Black symmetric).
/// Computed purely from board geometry (rank advancement, central control,
/// edge penalties, and king safety/endgame centralization) with zero external tables.
fn pst_bonus(
  kind : @moonchess.PieceKind,
  color : @moonchess.Color,
  sq : @moonchess.Square,
  is_endgame : Bool,
) -> Int32 {
  let r = sq.rank()
  let f = sq.file()
  let adv = match color {
    White => r
    Black => 7 - r
  }
  let file_dist = if f <= 3 { 3 - f } else { f - 4 }
  let rank_dist = if adv <= 3 { 3 - adv } else { adv - 4 }
  let manh_center = file_dist + rank_dist
  match kind {
    Pawn =>
      if adv == 0 || adv == 7 {
        0
      } else if is_endgame {
        (adv - 1) * (adv + 2) * 3 - file_dist * 2
      } else if adv == 1 {
        if file_dist == 0 {
          -18
        } else {
          6 - file_dist * 2
        }
      } else {
        let passed_push = if adv >= 5 { (adv - 4) * 18 } else { 0 }
        (adv - 1) * 7 + (3 - file_dist) * 6 + passed_push
      }
    Knight => {
      let outpost = if adv >= 3 && adv <= 5 && file_dist <= 1 { 8 } else { 0 }
      (3 - file_dist) * 9 + (3 - rank_dist) * 8 - 22 + outpost
    }
    Bishop => (3 - manh_center) * 5 + (if adv == 0 { -10 } else { 4 })
    Rook => {
      let central_file = (3 - file_dist) * 3
      let seventh = if adv == 6 { 24 } else { 0 }
      let idle_corner = if adv == 0 && file_dist >= 2 { -4 } else { 0 }
      central_file + seventh + idle_corner
    }
    Queen =>
      (3 - manh_center) * 3 + (if adv == 0 && file_dist >= 2 { -8 } else { 0 })
    King =>
      if is_endgame {
        (3 - manh_center) * 14 - 16
      } else if adv == 0 {
        if file_dist == 2 {
          24
        } else if file_dist == 3 {
          18
        } else if file_dist == 1 {
          8
        } else {
          -4
        }
      } else if adv == 1 {
        if file_dist >= 2 {
          10
        } else {
          -12
        }
      } else {
        -20 - adv * 8 + file_dist * 4
      }
  }
}

///|
/// Static heuristic evaluation (in centipawns) from the side-to-move's perspective.
/// Combines material balance, tapered middlegame/endgame parametric positional terms,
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
