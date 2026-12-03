///|
fn pattern_score(run_len : Int32, open_ends : Int32) -> Int32 {
  if run_len >= 5 {
    return 100000
  }
  if open_ends == 0 {
    return 0
  }
  match (run_len, open_ends) {
    (4, 2) => 20000
    (4, 1) => 3500
    (3, 2) => 2500
    (3, 1) => 350
    (2, 2) => 220
    (2, 1) => 40
    (1, 2) => 10
    _ => 0
  }
}

///|
/// Scans a single straight line `(r0, c0)` stepping by `(dr, dc)` and accumulates
/// net pattern score (`my_stone` minus `opp_stone`).
fn eval_line(
  cells : FixedArray[Int32],
  size : Int32,
  r0 : Int32,
  c0 : Int32,
  dr : Int32,
  dc : Int32,
  my_stone : Int32,
  opp_stone : Int32,
) -> Int32 {
  let mut score = 0
  let mut r = r0
  let mut c = c0
  while r >= 0 && r < size && c >= 0 && c < size {
    let v = cells[r * size + c]
    if v == 0 {
      r += dr
      c += dc
      continue
    }
    // Check if the cell immediately before this run is empty
    let pr = r - dr
    let pc = c - dc
    let open_before = pr >= 0 &&
      pr < size &&
      pc >= 0 &&
      pc < size &&
      cells[pr * size + pc] == 0
    let mut len = 0
    while r >= 0 && r < size && c >= 0 && c < size && cells[r * size + c] == v {
      len += 1
      r += dr
      c += dc
    }
    let open_after = r >= 0 &&
      r < size &&
      c >= 0 &&
      c < size &&
      cells[r * size + c] == 0
    let open_ends = (if open_before { 1 } else { 0 }) +
      (if open_after { 1 } else { 0 })
    let pts = pattern_score(len, open_ends)
    if v == my_stone {
      score += pts
    } else if v == opp_stone {
      // Slightly boost opponent threat weight so defender prioritizes blocking
      score -= pts + pts / 6
    }
  }
  score
}

///|
/// Evaluates the local tactical impact of placing `stone` at `(row, col)` across all 4 axes.
fn local_point_score(
  cells : FixedArray[Int32],
  size : Int32,
  row : Int32,
  col : Int32,
  stone : Int32,
) -> Int32 {
  let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
  let mut total = 0
  for dir in dirs {
    let (dr, dc) = dir
    let mut fwd = 0
    let mut r = row + dr
    let mut c = col + dc
    while r >= 0 &&
          r < size &&
          c >= 0 &&
          c < size &&
          cells[r * size + c] == stone {
      fwd += 1
      r += dr
      c += dc
    }
    let open_fwd = r >= 0 &&
      r < size &&
      c >= 0 &&
      c < size &&
      cells[r * size + c] == 0
    let mut bwd = 0
    r = row - dr
    c = col - dc
    while r >= 0 &&
          r < size &&
          c >= 0 &&
          c < size &&
          cells[r * size + c] == stone {
      bwd += 1
      r -= dr
      c -= dc
    }
    let open_bwd = r >= 0 &&
      r < size &&
      c >= 0 &&
      c < size &&
      cells[r * size + c] == 0
    let len = 1 + fwd + bwd
    let open_ends = (if open_fwd { 1 } else { 0 }) +
      (if open_bwd { 1 } else { 0 })
    total += pattern_score(len, open_ends)
  }
  total
}

///|
/// Static heuristic evaluation from `self.turn`'s perspective.
pub fn GomokuGame::evaluate(self : GomokuGame) -> Int32 {
  let s = self.size
  let my = side_stone(self.turn)
  let opp = side_stone(self.turn.opposite())
  let mut score = 0
  // Rows
  for r in 0..<s {
    score += eval_line(self.cells, s, r, 0, 0, 1, my, opp)
  }
  // Cols
  for c in 0..<s {
    score += eval_line(self.cells, s, 0, c, 1, 0, my, opp)
  }
  // Main diagonals (top-left -> bottom-right)
  for c in 0..<s {
    score += eval_line(self.cells, s, 0, c, 1, 1, my, opp)
  }
  for r in 1..<s {
    score += eval_line(self.cells, s, r, 0, 1, 1, my, opp)
  }
  // Anti-diagonals (top-right -> bottom-left)
  for c in 0..<s {
    score += eval_line(self.cells, s, 0, c, 1, -1, my, opp)
  }
  for r in 1..<s {
    score += eval_line(self.cells, s, r, s - 1, 1, -1, my, opp)
  }
  score
}

///|
/// Move ordering score combining offensive gain and defensive block urgency.
pub fn GomokuGame::move_priority(
  self : GomokuGame,
  action : @core.Action,
) -> Int32 {
  let (row, col) = self.decode_move(action)
  let my = side_stone(self.turn)
  let opp = side_stone(self.turn.opposite())
  let atk = local_point_score(self.cells, self.size, row, col, my)
  let def = local_point_score(self.cells, self.size, row, col, opp)
  // Center proximity tie-breaker
  let mid = self.size / 2
  let dist = (row - mid).abs() + (col - mid).abs()
  let center_bonus = 30 - dist
  atk + def * 9 / 10 + center_bonus
}

///|
/// Returns urgent tactical moves (winning five, forced block, or open-four threats)
/// for quiescence extension.
pub fn GomokuGame::tactical_moves(self : GomokuGame) -> Array[@core.Action] {
  let out : Array[@core.Action] = []
  if self.cached_outcome.is_terminal() {
    return out
  }
  for mv in self.legal_moves() {
    if self.move_priority(mv) >= 18000 {
      out.push(mv)
    }
  }
  out
}

///|
pub impl @core.EvaluatableGame for GomokuGame with fn evaluate(self) {
  self.evaluate()
}

///|
pub impl @core.EvaluatableGame for GomokuGame with fn tactical_moves(self) {
  self.tactical_moves()
}

///|
pub impl @core.EvaluatableGame for GomokuGame with fn move_priority(
  self,
  action,
) {
  self.move_priority(action)
}
