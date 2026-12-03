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
/// 9x10 Piece-Square Tables from Red's perspective (row 0 = rank 9 Black back rank .. row 9 = rank 0 Red back rank).
let xq_pst_pawn : FixedArray[Int32] = [
  10, 20, 30, 40, 45, 40, 30, 20, 10, // rank 9 (bottomed pawn, reduced mobility)
   30, 50, 75, 100, 115, 100, 75, 50, 30, // rank 8 (palace pressure)
   25, 45, 70, 95, 110, 95, 70, 45, 25, // rank 7
   20, 35, 55, 75, 85, 75, 55, 35, 20, // rank 6
   15, 25, 40, 55, 60, 55, 40, 25, 15, // rank 5 (just crossed river!)
   0, 0, 5, 0, 10, 0, 5, 0, 0, // rank 4
   0, 0, 0, 0, 5, 0, 0, 0, 0, // rank 3 (starting pawn rank)
   0, 0, 0, 0, 0, 0, 0, 0, 0, // rank 2
   0, 0, 0, 0, 0, 0, 0, 0, 0, // rank 1
   0, 0, 0, 0, 0, 0, 0, 0, 0, // rank 0
]

///|
let xq_pst_rook : FixedArray[Int32] = [
  15, 25, 25, 30, 30, 30, 25, 25, 15, 20, 30, 30, 35, 40, 35, 30, 30, 20, 15, 25,
  25, 30, 30, 30, 25, 25, 15, 10, 20, 25, 28, 30, 28, 25, 20, 10, 10, 20, 22, 26,
  26, 26, 22, 20, 10, 8, 16, 18, 22, 22, 22, 18, 16, 8, 5, 14, 15, 18, 18, 18, 15,
  14, 5, 4, 12, 14, 16, 16, 16, 14, 12, 4, 0, 10, 10, 15, 12, 15, 10, 10, 0, -5,
  8, 8, 12, 10, 12, 8, 8, -5,
]

///|
let xq_pst_cannon : FixedArray[Int32] = [
  10, 10, 15, 20, 25, 20, 15, 10, 10, 10, 15, 18, 22, 25, 22, 18, 15, 10, 8, 12,
  15, 20, 22, 20, 15, 12, 8, 5, 10, 14, 18, 24, 18, 14, 10, 5, 4, 8, 12, 16, 22,
  16, 12, 8, 4, 2, 6, 10, 14, 20, 14, 10, 6, 2, 2, 5, 8, 12, 18, 12, 8, 5, 2, 5,
  8, 10, 15, 24, 15, 10, 8, 5, // rank 2 (central cannon rank!)
   0, 4, 6, 8, 12, 8, 6, 4, 0, 0, 2, 4, 6, 8, 6, 4, 2, 0,
]

///|
let xq_pst_horse : FixedArray[Int32] = [
  -10, 0, 10, 15, 10, 15, 10, 0, -10, 0, 15, 30, 35, 25, 35, 30, 15, 0, // rank 8 (wo-cao ma / palace threats)
   5, 20, 32, 36, 30, 36, 32, 20, 5, 5, 18, 28, 32, 30, 32, 28, 18, 5, 0, 12, 22,
  26, 26, 26, 22, 12, 0, 0, 10, 18, 22, 22, 22, 18, 10, 0, -5, 8, 14, 16, 16, 16,
  14, 8, -5, -5, 5, 12, 14, 12, 14, 12, 5, -5, -10, 0, 6, 8, 6, 8, 6, 0, -10, -15,
  -5, 0, 4, 0, 4, 0, -5, -15,
]

///|
fn xq_pst_bonus(piece : @xq.Piece, idx : Int32) -> Int32 {
  let file = idx % 9
  let rank = idx / 9
  let pst_row = match piece.side {
    Red => 9 - rank
    Black => rank
  }
  let p_idx = pst_row * 9 + file
  match piece.kind {
    Pawn => xq_pst_pawn[p_idx]
    Rook => xq_pst_rook[p_idx]
    Cannon => xq_pst_cannon[p_idx]
    Horse => xq_pst_horse[p_idx]
    Advisor => if pst_row == 8 && file == 4 { 15 } else { 5 }
    Elephant => if pst_row == 7 && file == 4 { 15 } else { 5 }
    King => if pst_row == 9 && file == 4 { 12 } else { 0 }
  }
}

///|
/// Static Xiangqi evaluation (centipawn-like) from the side-to-move's perspective.
pub fn XiangqiGame::evaluate(self : XiangqiGame) -> Int32 {
  let mut red_score = 0
  let mut black_score = 0
  for idx in 0..<90 {
    match self.board.squares[idx] {
      Some(piece) => {
        let base = match piece.kind {
          King => 0
          _ => xq_piece_value(piece.kind)
        }
        let val = base + xq_pst_bonus(piece, idx)
        match piece.side {
          Red => red_score += val
          Black => black_score += val
        }
      }
      None => ()
    }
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
