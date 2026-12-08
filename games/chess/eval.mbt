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
fn passed_pawn_bonus(adv : Int32) -> Int32 {
  match adv {
    1 => 10
    2 => 18
    3 => 32
    4 => 55
    5 => 95
    6 => 150
    _ => 0
  }
}

///|
const FILE_A_MASK : UInt64 = 0x0101010101010101UL

///|
fn file_bb_mask(file : Int32) -> UInt64 {
  FILE_A_MASK << file
}

///|
fn adj_files_mask(file : Int32) -> UInt64 {
  let mut m = 0UL
  if file > 0 {
    m = m | (FILE_A_MASK << (file - 1))
  }
  if file < 7 {
    m = m | (FILE_A_MASK << (file + 1))
  }
  m
}

///|
fn white_passed_span(file : Int32, rank : Int32) -> UInt64 {
  if rank >= 7 {
    return 0UL
  }
  let files = file_bb_mask(file) | adj_files_mask(file)
  let above = 0xFFFFFFFFFFFFFFFFUL << ((rank + 1) * 8)
  files & above
}

///|
fn black_passed_span(file : Int32, rank : Int32) -> UInt64 {
  if rank <= 0 {
    return 0UL
  }
  let files = file_bb_mask(file) | adj_files_mask(file)
  let below = (1UL << (rank * 8)) - 1UL
  files & below
}

///|
fn pst_bonus_raw(
  kind : @moonchess.PieceKind,
  is_white : Bool,
  sq_idx : Int32,
  is_endgame : Bool,
) -> Int32 {
  let r = sq_idx >> 3
  let f = sq_idx & 7
  let adv = if is_white { r } else { 7 - r }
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
/// Zero-allocation bitboard static heuristic evaluation (in centipawns) from the
/// side-to-move's perspective. Uses direct `UInt64` bitboard popcount/ctz ops for
/// material, tapered MG/EG geometry, bishop pair, doubled/isolated/passed pawns,
/// open/semi-open file rooks, castled king pawn shield, and tempo.
pub fn ChessGame::evaluate(self : ChessGame) -> Int32 {
  let p = self.pos
  let mut mg = 0
  let mut eg = 0
  let mut phase = 0
  let wp_bb = p.pieces_of(White, Pawn).to_u64()
  let bp_bb = p.pieces_of(Black, Pawn).to_u64()
  // Pawns + passed pawns
  let mut bb = wp_bb
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    let f = sq & 7
    let r = sq >> 3
    mg += 100 + pst_bonus_raw(Pawn, true, sq, false)
    eg += 100 + pst_bonus_raw(Pawn, true, sq, true)
    if (bp_bb & white_passed_span(f, r)) == 0UL {
      let b = passed_pawn_bonus(r)
      mg += b / 2
      eg += b
    }
  }
  bb = bp_bb
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    let f = sq & 7
    let r = sq >> 3
    mg -= 100 + pst_bonus_raw(Pawn, false, sq, false)
    eg -= 100 + pst_bonus_raw(Pawn, false, sq, true)
    if (wp_bb & black_passed_span(f, r)) == 0UL {
      let b = passed_pawn_bonus(7 - r)
      mg -= b / 2
      eg -= b
    }
  }
  // Doubled & isolated pawn penalties via file masks
  for f in 0..<8 {
    let fm = file_bb_mask(f)
    let adj = adj_files_mask(f)
    let wc = (wp_bb & fm).popcnt()
    if wc > 0 {
      if wc > 1 {
        let extra = wc - 1
        mg -= 14 * extra
        eg -= 18 * extra
      }
      if (wp_bb & adj) == 0UL {
        mg -= 10
        eg -= 12
      }
    }
    let bc = (bp_bb & fm).popcnt()
    if bc > 0 {
      if bc > 1 {
        let extra = bc - 1
        mg += 14 * extra
        eg += 18 * extra
      }
      if (bp_bb & adj) == 0UL {
        mg += 10
        eg += 12
      }
    }
  }
  // Knights
  bb = p.pieces_of(White, Knight).to_u64()
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    phase += 1
    mg += 320 + pst_bonus_raw(Knight, true, sq, false)
    eg += 320 + pst_bonus_raw(Knight, true, sq, true)
  }
  bb = p.pieces_of(Black, Knight).to_u64()
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    phase += 1
    mg -= 320 + pst_bonus_raw(Knight, false, sq, false)
    eg -= 320 + pst_bonus_raw(Knight, false, sq, true)
  }
  // Bishops + bishop pair
  let wb_raw = p.pieces_of(White, Bishop).to_u64()
  if wb_raw.popcnt() >= 2 {
    mg += 32
    eg += 48
  }
  bb = wb_raw
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    phase += 1
    mg += 330 + pst_bonus_raw(Bishop, true, sq, false)
    eg += 330 + pst_bonus_raw(Bishop, true, sq, true)
  }
  let bb_raw = p.pieces_of(Black, Bishop).to_u64()
  if bb_raw.popcnt() >= 2 {
    mg -= 32
    eg -= 48
  }
  bb = bb_raw
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    phase += 1
    mg -= 330 + pst_bonus_raw(Bishop, false, sq, false)
    eg -= 330 + pst_bonus_raw(Bishop, false, sq, true)
  }
  // Rooks + open/semi-open file bonus
  bb = p.pieces_of(White, Rook).to_u64()
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    phase += 2
    mg += 500 + pst_bonus_raw(Rook, true, sq, false)
    eg += 500 + pst_bonus_raw(Rook, true, sq, true)
    let fm = file_bb_mask(sq & 7)
    if (wp_bb & fm) == 0UL {
      if (bp_bb & fm) == 0UL {
        mg += 22
        eg += 14
      } else {
        mg += 11
        eg += 7
      }
    }
  }
  bb = p.pieces_of(Black, Rook).to_u64()
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    phase += 2
    mg -= 500 + pst_bonus_raw(Rook, false, sq, false)
    eg -= 500 + pst_bonus_raw(Rook, false, sq, true)
    let fm = file_bb_mask(sq & 7)
    if (bp_bb & fm) == 0UL {
      if (wp_bb & fm) == 0UL {
        mg -= 22
        eg -= 14
      } else {
        mg -= 11
        eg -= 7
      }
    }
  }
  // Queens
  bb = p.pieces_of(White, Queen).to_u64()
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    phase += 4
    mg += 900 + pst_bonus_raw(Queen, true, sq, false)
    eg += 900 + pst_bonus_raw(Queen, true, sq, true)
  }
  bb = p.pieces_of(Black, Queen).to_u64()
  while bb != 0UL {
    let sq = bb.ctz()
    bb = bb & (bb - 1UL)
    phase += 4
    mg -= 900 + pst_bonus_raw(Queen, false, sq, false)
    eg -= 900 + pst_bonus_raw(Queen, false, sq, true)
  }
  // Kings + middlegame castled pawn shield
  let wk_bb = p.pieces_of(White, King).to_u64()
  if wk_bb != 0UL {
    let wk = wk_bb.ctz()
    mg += pst_bonus_raw(King, true, wk, false)
    eg += pst_bonus_raw(King, true, wk, true)
    if phase > 10 {
      if wk == 6 || wk == 7 {
        mg += (wp_bb & 0x000000000000E000UL).popcnt() * 10
      } else if wk == 1 || wk == 2 {
        mg += (wp_bb & 0x0000000000000700UL).popcnt() * 10
      }
    }
  }
  let bk_bb = p.pieces_of(Black, King).to_u64()
  if bk_bb != 0UL {
    let bk = bk_bb.ctz()
    mg -= pst_bonus_raw(King, false, bk, false)
    eg -= pst_bonus_raw(King, false, bk, true)
    if phase > 10 {
      if bk == 62 || bk == 63 {
        mg -= (bp_bb & 0x00E0000000000000UL).popcnt() * 10
      } else if bk == 57 || bk == 58 {
        mg -= (bp_bb & 0x0007000000000000UL).popcnt() * 10
      }
    }
  }
  let clamped_phase = if phase > 24 { 24 } else { phase }
  let white_score = (mg * clamped_phase + eg * (24 - clamped_phase)) / 24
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
/// Returns legal capture and promotion moves for Quiescence Search by filtering
/// pseudo-legal captures first (avoiding full legality validation of quiet moves).
pub fn ChessGame::tactical_moves(self : ChessGame) -> Array[@core.Action] {
  let out : Array[@core.Action] = []
  if self.pos.halfmove_clock() >= 100 ||
    self.repetition_count() >= 3 ||
    self.is_insufficient_material() {
    return out
  }
  let p = self.pos
  for mv in p.pseudo_legal_moves() {
    if (mv.is_capture(p) || mv.is_promotion()) && p.is_legal(mv) {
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
