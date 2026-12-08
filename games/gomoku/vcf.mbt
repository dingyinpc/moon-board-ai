///|
/// Pure-MoonBit Gomoku tactical threat analyzer & bounded VCF (Victory by Continuous Fours)
/// forcing solver. Detects instant 5-in-a-row wins, mandatory blocks, Open-4 / Double-4 / 4-3
/// winning forks, Double-3 defenses, and multi-move forced continuous-four sequences.

///|
/// Counts consecutive stones along `(dr, dc)` from `(row, col)` (assuming `stone` placed there)
/// and returns `(run_len, open_ends)`.
fn line_pattern_at(
  cells : FixedArray[Int32],
  size : Int32,
  row : Int32,
  col : Int32,
  dr : Int32,
  dc : Int32,
  stone : Int32,
) -> (Int32, Int32) {
  let mut fwd = 0
  let mut r = row + dr
  let mut c = col + dc
  while r >= 0 && r < size && c >= 0 && c < size && cells[r * size + c] == stone {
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
  while r >= 0 && r < size && c >= 0 && c < size && cells[r * size + c] == stone {
    bwd += 1
    r -= dr
    c -= dc
  }
  let open_bwd = r >= 0 &&
    r < size &&
    c >= 0 &&
    c < size &&
    cells[r * size + c] == 0
  let oe = (if open_fwd { 1 } else { 0 }) + (if open_bwd { 1 } else { 0 })
  (1 + fwd + bwd, oe)
}

///|
/// Classifies the tactical fork/threat power of placing `stone` at empty `(row, col)`.
/// Returns >= 1_000_000 for immediate 5-in-a-row, >= 220_000 for Open-4 / Double-4,
/// >= 180_000 for 4-3 winning fork, >= 140_000 for Double Open-3.
pub fn GomokuGame::point_threat_score(
  self : GomokuGame,
  row : Int32,
  col : Int32,
  stone : Int32,
) -> Int32 {
  let s = self.size
  if row < 0 ||
    row >= s ||
    col < 0 ||
    col >= s ||
    self.cells[row * s + col] != 0 {
    return 0
  }
  let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
  let mut open4 = 0
  let mut dead4 = 0
  let mut open3 = 0
  let mut dead3 = 0
  let mut open2 = 0
  for dir in dirs {
    let (dr, dc) = dir
    let (cnt, oe) = line_pattern_at(self.cells, s, row, col, dr, dc, stone)
    if cnt >= 5 {
      return 1000000
    } else if cnt == 4 {
      if oe == 2 {
        open4 += 1
      } else if oe == 1 {
        dead4 += 1
      }
    } else if cnt == 3 {
      if oe == 2 {
        open3 += 1
      } else if oe == 1 {
        dead3 += 1
      }
    } else if cnt == 2 && oe == 2 {
      open2 += 1
    }
  }
  if open4 >= 1 || dead4 >= 2 {
    return 220000
  }
  if dead4 >= 1 && open3 >= 1 {
    return 180000
  }
  if open3 >= 2 {
    return 140000
  }
  dead4 * 16000 + open3 * 12000 + dead3 * 1800 + open2 * 700
}

///|
/// Finds all empty cells within the current legal move list that complete an immediate
/// 5-in-a-row for `stone`.
fn find_winning_fives(
  cells : FixedArray[Int32],
  size : Int32,
  stone : Int32,
) -> Array[Int32] {
  let out : Array[Int32] = []
  let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
  let n = size * size
  for idx in 0..<n {
    if cells[idx] != 0 {
      continue
    }
    let r = idx / size
    let c = idx % size
    for dir in dirs {
      let (dr, dc) = dir
      let (cnt, _) = line_pattern_at(cells, size, r, c, dr, dc, stone)
      if cnt >= 5 {
        out.push(idx)
        break
      }
    }
  }
  out
}

///|
/// Checks whether placing `stone` at `idx` creates a forcing 4-threat (Open-4 or Dead-4).
fn creates_four_threat(
  cells : FixedArray[Int32],
  size : Int32,
  idx : Int32,
  stone : Int32,
) -> Bool {
  let r = idx / size
  let c = idx % size
  let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
  for dir in dirs {
    let (dr, dc) = dir
    let (cnt, oe) = line_pattern_at(cells, size, r, c, dr, dc, stone)
    if cnt >= 5 || (cnt == 4 && oe >= 1) {
      return true
    }
  }
  false
}

///|
/// Recursive bounded VCF (Victory by Continuous Fours) attacker search.
/// Mutates `cells` in-place with clean undo for zero-allocation speed.
fn vcf_dfs(
  cells : FixedArray[Int32],
  size : Int32,
  attacker : Int32,
  defender : Int32,
  depth_left : Int32,
  node_budget : Ref[Int32],
  line : Array[Int32],
) -> Bool {
  if depth_left <= 0 || node_budget.val <= 0 {
    return false
  }
  node_budget.val -= 1
  // If attacker already has an immediate 5-in-a-row, play it and win
  let my_fives = find_winning_fives(cells, size, attacker)
  if my_fives.length() > 0 {
    line.push(my_fives[0])
    return true
  }
  // If defender threatens immediate 5-in-a-row, attacker cannot keep initiative unless single block also forces
  let opp_fives = find_winning_fives(cells, size, defender)
  if opp_fives.length() >= 2 {
    return false
  }
  let cands : Array[Int32] = []
  if opp_fives.length() == 1 {
    let b = opp_fives[0]
    if creates_four_threat(cells, size, b, attacker) {
      cands.push(b)
    } else {
      return false
    }
  } else {
    // Collect empty cells near existing stones that create a 4-threat for attacker
    let n = size * size
    for idx in 0..<n {
      if cells[idx] == 0 && creates_four_threat(cells, size, idx, attacker) {
        cands.push(idx)
      }
    }
  }
  for atk_idx in cands {
    cells[atk_idx] = attacker
    let next_fives = find_winning_fives(cells, size, attacker)
    if next_fives.length() >= 2 {
      // Unstoppable double-four / open-four!
      cells[atk_idx] = 0
      line.push(atk_idx)
      return true
    }
    if next_fives.length() == 1 {
      let forced_block = next_fives[0]
      cells[forced_block] = defender
      let sub_line : Array[Int32] = []
      let won = vcf_dfs(
        cells,
        size,
        attacker,
        defender,
        depth_left - 2,
        node_budget,
        sub_line,
      )
      cells[forced_block] = 0
      cells[atk_idx] = 0
      if won {
        line.push(atk_idx)
        line.push(forced_block)
        for step in sub_line {
          line.push(step)
        }
        return true
      }
    } else {
      cells[atk_idx] = 0
    }
  }
  false
}

///|
/// Searches for a forced Victory by Continuous Fours (VCF) sequence for the side to move
/// up to `max_depth` plies (default 10) within `max_nodes` budget.
pub fn GomokuGame::find_vcf(
  self : GomokuGame,
  max_depth~ : Int32 = 10,
  max_nodes~ : Int32 = 1500,
) -> Array[@core.Action]? {
  if self.cached_outcome.is_terminal() {
    return None
  }
  let n = self.size * self.size
  let scratch = FixedArray::make(n, 0)
  for i in 0..<n {
    scratch[i] = self.cells[i]
  }
  let attacker = side_stone(self.turn)
  let defender = side_stone(self.turn.opposite())
  let budget = Ref(max_nodes)
  let line : Array[Int32] = []
  if vcf_dfs(scratch, self.size, attacker, defender, max_depth, budget, line) &&
    line.length() > 0 {
    let acts : Array[@core.Action] = []
    for idx in line {
      acts.push(@core.Action::new(idx))
    }
    Some(acts)
  } else {
    None
  }
}

///|
/// Instant tactical reflex + VCF solver for Gomoku.
/// Returns `Some((action, score, reason))` when an immediate win, mandatory defense,
/// unstoppable fork (Open-4 / 4-3), or multi-move VCF forcing sequence exists.
pub fn GomokuGame::find_tactical_move(
  self : GomokuGame,
  vcf_depth~ : Int32 = 10,
) -> (@core.Action, Int32, String)? {
  if self.cached_outcome.is_terminal() {
    return None
  }
  let moves = self.legal_moves()
  if moves.length() == 0 {
    return None
  }
  if self.stone_count == 0 {
    let mid = self.size / 2
    let act = self.encode_move(mid, mid)
    return Some((act, 30, "开局抢占天元"))
  }
  let my = side_stone(self.turn)
  let opp = side_stone(self.turn.opposite())
  // 1. Immediate 5-in-a-row win
  for mv in moves {
    let (r, c) = self.decode_move(mv)
    if self.point_threat_score(r, c, my) >= 1000000 {
      return Some((mv, @core.MATE_SCORE - 1, "发现连五绝杀"))
    }
  }
  // 2. Mandatory block against opponent's immediate 5-in-a-row
  for mv in moves {
    let (r, c) = self.decode_move(mv)
    if self.point_threat_score(r, c, opp) >= 1000000 {
      return Some((mv, -200, "急防对手连五必杀"))
    }
  }
  // 3. Create unstoppable Open-4 / Double-4 / 4-3 winning fork
  for mv in moves {
    let (r, c) = self.decode_move(mv)
    if self.point_threat_score(r, c, my) >= 180000 {
      return Some(
        (mv, @core.MATE_SCORE - 3, "形成活四/冲四活三必胜杀招"),
      )
    }
  }
  // 4. Bounded VCF continuous-four winning sequence
  match self.find_vcf(max_depth=vcf_depth) {
    Some(vcf_line) =>
      if vcf_line.length() > 0 {
        return Some(
          (
            vcf_line[0],
            @core.MATE_SCORE - vcf_line.length() - 1,
            "VCF 连续冲四绝杀（\{vcf_line.length()} 步）",
          ),
        )
      }
    None => ()
  }
  // 5. Block opponent's unstoppable Open-4 / Double-3 fork threat
  let mut best_def_mv = @core.Action::none()
  let mut best_def_sc = 0
  for mv in moves {
    let (r, c) = self.decode_move(mv)
    let dfn = self.point_threat_score(r, c, opp)
    if dfn >= 140000 && dfn > best_def_sc {
      best_def_sc = dfn
      best_def_mv = mv
    }
  }
  if best_def_mv.is_valid() {
    return Some((best_def_mv, -120, "拦截对手活四/双活三绝杀点"))
  }
  None
}
