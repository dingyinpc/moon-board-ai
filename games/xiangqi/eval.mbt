///|
/// Classical Xiangqi material values (centipawn-like scale).
fn xq_piece_value(kind : @xq.Kind) -> Int32 {
  match kind {
    Pawn => 100
    Advisor => 120
    Elephant => 120
    Horse => 400
    Cannon => 450
    Rook => 900
    King => 20000
  }
}

///|
/// Parametric positional evaluation bonus for Xiangqi (Red/Black symmetric).
/// Computed purely from board geometry (river crossing, central-file control,
/// horse edge penalty, and palace guard synergy) with zero static lookup tables.
fn xq_pst_bonus(piece : @xq.Piece, idx : Int32) -> Int32 {
  let file = idx % 9
  let rank = idx / 9
  let pst_row = match piece.side {
    Red => 9 - rank
    Black => rank
  }
  let adv = 9 - pst_row
  let center_dist = if file <= 4 { 4 - file } else { file - 4 }
  match piece.kind {
    Pawn =>
      if adv < 5 {
        if adv == 4 {
          6 - center_dist
        } else if adv == 3 && center_dist == 0 {
          5
        } else {
          0
        }
      } else if adv == 9 {
        (4 - center_dist) * 8 + 10
      } else {
        (adv - 4) * 16 + (4 - center_dist) * 14
      }
    Rook => {
      let corner = if adv == 0 && center_dist == 4 { -8 } else { 0 }
      let raid = if adv >= 7 && center_dist <= 2 { 6 } else { 0 }
      (4 - center_dist) * 4 + adv * 2 + corner + raid
    }
    Cannon => {
      let center_cannon = if adv == 2 && center_dist == 0 { 12 } else { 0 }
      let front_pressure = if adv >= 5 && center_dist <= 1 { 8 } else { 0 }
      (4 - center_dist) * 3 + center_cannon + front_pressure
    }
    Horse => {
      let adv_cap = if adv > 7 { 7 } else { adv }
      let back_pen = if adv == 0 { 10 } else { 0 }
      let edge_pen = if center_dist == 4 { 10 } else { 0 }
      (4 - center_dist) * 6 + adv_cap * 3 - back_pen - edge_pen
    }
    Advisor => if pst_row == 8 && file == 4 { 15 } else { 5 }
    Elephant => if pst_row == 7 && file == 4 { 15 } else { 5 }
    King => if pst_row == 9 && file == 4 { 12 } else { 0 }
  }
}

///|
/// Static Xiangqi evaluation (centipawn-like) from the side-to-move's perspective.
/// Combines material, geometric positional terms, full Advisor+Elephant defense (`士象全`),
/// connected crossed-river pawns (`双过河兵`), central cannon (`中炮`), rib-file rooks (`肋道车`),
/// and side-to-move tempo.
pub fn XiangqiGame::evaluate(self : XiangqiGame) -> Int32 {
  let mut red_score = 0
  let mut black_score = 0
  let mut red_advisors = 0
  let mut red_elephants = 0
  let mut black_advisors = 0
  let mut black_elephants = 0
  let mut red_crossed_pawns = 0
  let mut black_crossed_pawns = 0
  for idx in 0..<90 {
    match self.board.squares[idx] {
      Some(piece) => {
        let base = match piece.kind {
          King => 0
          _ => xq_piece_value(piece.kind)
        }
        let file = idx % 9
        let rank = idx / 9
        let mut val = base + xq_pst_bonus(piece, idx)
        match (piece.side, piece.kind) {
          (Red, Advisor) => red_advisors += 1
          (Red, Elephant) => red_elephants += 1
          (Black, Advisor) => black_advisors += 1
          (Black, Elephant) => black_elephants += 1
          (Red, Cannon) => if file == 4 { val += 18 }
          (Black, Cannon) => if file == 4 { val += 18 }
          (Red, Rook) => if file == 3 || file == 5 { val += 14 }
          (Black, Rook) => if file == 3 || file == 5 { val += 14 }
          (Red, Pawn) =>
            if rank >= 5 {
              red_crossed_pawns += 1
              if file + 1 < 9 {
                match self.board.squares[rank * 9 + file + 1] {
                  Some(nb) => if nb.side == Red && nb.kind == Pawn { val += 24 }
                  None => ()
                }
              }
            }
          (Black, Pawn) =>
            if rank <= 4 {
              black_crossed_pawns += 1
              if file + 1 < 9 {
                match self.board.squares[rank * 9 + file + 1] {
                  Some(nb) =>
                    if nb.side == Black && nb.kind == Pawn {
                      val += 24
                    }
                  None => ()
                }
              }
            }
          _ => ()
        }
        match piece.side {
          Red => red_score += val
          Black => black_score += val
        }
      }
      None => ()
    }
  }
  // Full Advisor + Elephant defensive synergy (`士象全`)
  if red_advisors == 2 && red_elephants == 2 {
    red_score += 28
  } else if red_advisors == 2 || red_elephants == 2 {
    red_score += 10
  }
  if black_advisors == 2 && black_elephants == 2 {
    black_score += 28
  } else if black_advisors == 2 || black_elephants == 2 {
    black_score += 10
  }
  // Multiple crossed-river pawn pressure
  if red_crossed_pawns >= 2 {
    red_score += 18 * (red_crossed_pawns - 1)
  }
  if black_crossed_pawns >= 2 {
    black_score += 18 * (black_crossed_pawns - 1)
  }
  let diff = red_score - black_score
  let tempo = 10
  match self.board.side() {
    Red => diff + tempo
    Black => -diff + tempo
  }
}

///|
/// MVV-LVA + PST improvement move ordering priority for Xiangqi.
pub fn XiangqiGame::move_priority(
  self : XiangqiGame,
  action : @core.Action,
) -> Int32 {
  let mv = match decode_xiangqi_move(action) {
    Some(m) => m
    None => return 0
  }
  let from_idx = mv.from.index()
  let to_idx = mv.to.index()
  let mut score = 0
  match self.board.squares[to_idx] {
    Some(victim) => {
      let attacker_val = match self.board.squares[from_idx] {
        Some(att) => xq_piece_value(att.kind)
        None => 100
      }
      score += 100000 + xq_piece_value(victim.kind) * 10 - attacker_val
    }
    None => ()
  }
  match self.board.squares[from_idx] {
    Some(piece) =>
      score += xq_pst_bonus(piece, to_idx) - xq_pst_bonus(piece, from_idx)
    None => ()
  }
  score
}

///|
/// Returns capture moves for Quiescence Search to eliminate horizon piece blunders.
pub fn XiangqiGame::tactical_moves(self : XiangqiGame) -> Array[@core.Action] {
  let out : Array[@core.Action] = []
  if self.repetition_count() >= 3 || self.non_capture_plies >= 120 {
    return out
  }
  for mv in self.board.legal_moves() {
    if self.board.squares[mv.to.index()] is Some(_) {
      out.push(encode_xiangqi_move(mv))
    }
  }
  out
}

///|
pub impl @core.EvaluatableGame for XiangqiGame with fn evaluate(self) {
  self.evaluate()
}

///|
pub impl @core.EvaluatableGame for XiangqiGame with fn tactical_moves(self) {
  self.tactical_moves()
}

///|
pub impl @core.EvaluatableGame for XiangqiGame with fn move_priority(
  self,
  action,
) {
  self.move_priority(action)
}
