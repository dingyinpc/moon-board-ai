///|
/// Minimal 3x3 Tic-Tac-Toe for testing pure `@core.BoardGame` MCTS (no heuristic needed!).
struct MiniTtt {
  cells : FixedArray[Int32]
  turn : @core.Side
}

///|
fn MiniTtt::new() -> MiniTtt {
  { cells: FixedArray::make(9, 0), turn: First, }
}

///|
fn MiniTtt::outcome(self : MiniTtt) -> @core.GameOutcome {
  let lines = [
    (0, 1, 2),
    (3, 4, 5),
    (6, 7, 8),
    (0, 3, 6),
    (1, 4, 7),
    (2, 5, 8),
    (0, 4, 8),
    (2, 4, 6),
  ]
  for line in lines {
    let (a, b, c) = line
    let v = self.cells[a]
    if v != 0 && v == self.cells[b] && v == self.cells[c] {
      return if v == 1 { Win(First) } else { Win(Second) }
    }
  }
  for i in 0..<9 {
    if self.cells[i] == 0 {
      return Ongoing
    }
  }
  Draw
}

///|
fn MiniTtt::apply_move(self : MiniTtt, action : @core.Action) -> MiniTtt {
  let next = FixedArray::make(9, 0)
  for i in 0..<9 {
    next[i] = self.cells[i]
  }
  next[action.raw()] = match self.turn {
    First => 1
    Second => 2
  }
  { cells: next, turn: self.turn.opposite(), }
}

///|
impl @core.BoardGame for MiniTtt with fn game_name(_self) {
  "mini-ttt"
}

///|
impl @core.BoardGame for MiniTtt with fn side_to_move(self) {
  self.turn
}

///|
impl @core.BoardGame for MiniTtt with fn outcome(self) {
  self.outcome()
}

///|
impl @core.BoardGame for MiniTtt with fn legal_moves(self) {
  let out : Array[@core.Action] = []
  if self.outcome().is_terminal() {
    return out
  }
  for i in 0..<9 {
    if self.cells[i] == 0 {
      out.push(@core.Action::new(i))
    }
  }
  out
}

///|
impl @core.BoardGame for MiniTtt with fn apply_move(self, action) {
  self.apply_move(action)
}

///|
impl @core.BoardGame for MiniTtt with fn position_hash(_self) {
  0UL
}

///|
impl @core.BoardGame for MiniTtt with fn format_move(_self, action) {
  action.raw().to_string()
}

///|
impl @core.BoardGame for MiniTtt with fn parse_move(_self, _s) {
  None
}

///|
impl @core.BoardGame for MiniTtt with fn render(_self) {
  ""
}

///|
test "MCTS is deterministic for fixed seed and returns visit distribution" {
  let g = MiniTtt::new()
  let cfg = @mcts.MctsConfig::new(simulations=200, seed=42UL, top_k=3)
  let r1 = @mcts.search(g, config=cfg)
  let r2 = @mcts.search(g, config=cfg)
  assert_eq(r1.best_action, r2.best_action)
  assert_eq(r1.stats.simulations, 200)
  assert_eq(r1.top_moves.length(), 3)
  assert_true(r1.top_moves[0].visits >= r1.top_moves[1].visits)
}

///|
test "MCTS finds immediate win and blocks opponent win without heuristic" {
  let mut g = MiniTtt::new()
  g = g.apply_move(@core.Action::new(0)) // X
  g = g.apply_move(@core.Action::new(3)) // O
  g = g.apply_move(@core.Action::new(1)) // X
  g = g.apply_move(@core.Action::new(4)) // O
  let win_res = @mcts.search(
    g,
    config=@mcts.MctsConfig::new(simulations=400, seed=99UL),
  )
  assert_eq(win_res.best_action, Some(@core.Action::new(2)))
  let mut g2 = MiniTtt::new()
  g2 = g2.apply_move(@core.Action::new(0)) // X
  g2 = g2.apply_move(@core.Action::new(3)) // O
  g2 = g2.apply_move(@core.Action::new(8)) // X
  g2 = g2.apply_move(@core.Action::new(4)) // O
  let block_res = @mcts.search(
    g2,
    config=@mcts.MctsConfig::new(simulations=500, seed=99UL),
  )
  assert_eq(block_res.best_action, Some(@core.Action::new(5)))
}
