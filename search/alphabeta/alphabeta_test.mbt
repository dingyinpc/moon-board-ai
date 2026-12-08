///|
/// Minimal 3x3 Tic-Tac-Toe implementation used to mathematically verify
/// Alpha-Beta exactness (optimal play draws; immediate win/block always chosen).
struct TicTacToe {
  cells : FixedArray[Int32] // 0 = empty, 1 = First (X), 2 = Second (O)
  turn : @core.Side
  hash : UInt64
}

///|
let ttt_zobrist : @tt.ZobristTable = @tt.ZobristTable::new(9, 2, seed=777UL)

///|
fn TicTacToe::new() -> TicTacToe {
  { cells: FixedArray::make(9, 0), turn: First, hash: 0UL, }
}

///|
fn ttt_winner(cells : FixedArray[Int32]) -> Int32 {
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
    let v = cells[a]
    if v != 0 && v == cells[b] && v == cells[c] {
      return v
    }
  }
  0
}

///|
fn TicTacToe::outcome(self : TicTacToe) -> @core.GameOutcome {
  let w = ttt_winner(self.cells)
  if w == 1 {
    return Win(First)
  }
  if w == 2 {
    return Win(Second)
  }
  for i in 0..<9 {
    if self.cells[i] == 0 {
      return Ongoing
    }
  }
  Draw
}

///|
fn TicTacToe::legal_moves(self : TicTacToe) -> Array[@core.Action] {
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
fn TicTacToe::apply_move(self : TicTacToe, action : @core.Action) -> TicTacToe {
  let idx = action.raw()
  let next = FixedArray::make(9, 0)
  for i in 0..<9 {
    next[i] = self.cells[i]
  }
  let mark = match self.turn {
    First => 1
    Second => 2
  }
  next[idx] = mark
  let piece_idx = self.turn.index()
  let h = ttt_zobrist.toggle_side(
    ttt_zobrist.toggle_piece(self.hash, idx, piece_idx),
  )
  { cells: next, turn: self.turn.opposite(), hash: h, }
}

///|
fn TicTacToe::format_move(_self : TicTacToe, action : @core.Action) -> String {
  let idx = action.raw()
  let r = idx / 3
  let c = idx % 3
  "(\{r},\{c})"
}

///|
impl @core.BoardGame for TicTacToe with fn game_name(_self) {
  "tic-tac-toe"
}

///|
impl @core.BoardGame for TicTacToe with fn side_to_move(self) {
  self.turn
}

///|
impl @core.BoardGame for TicTacToe with fn outcome(self) {
  self.outcome()
}

///|
impl @core.BoardGame for TicTacToe with fn legal_moves(self) {
  self.legal_moves()
}

///|
impl @core.BoardGame for TicTacToe with fn apply_move(self, action) {
  self.apply_move(action)
}

///|
impl @core.BoardGame for TicTacToe with fn position_hash(self) {
  self.hash
}

///|
impl @core.BoardGame for TicTacToe with fn format_move(self, action) {
  self.format_move(action)
}

///|
impl @core.BoardGame for TicTacToe with fn parse_move(self, s) {
  for mv in self.legal_moves() {
    if self.format_move(mv) == s {
      return Some(mv)
    }
  }
  None
}

///|
impl @core.BoardGame for TicTacToe with fn render(self) {
  let buf = StringBuilder()
  for r in 0..<3 {
    for c in 0..<3 {
      let v = self.cells[r * 3 + c]
      buf.write_string(if v == 1 { "X" } else if v == 2 { "O" } else { "." })
    }
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
impl @core.EvaluatableGame for TicTacToe with fn evaluate(self) {
  let my = match self.turn {
    First => 1
    Second => 2
  }
  if self.cells[4] == my {
    10
  } else if self.cells[4] == 0 {
    0
  } else {
    -10
  }
}

///|
impl @core.EvaluatableGame for TicTacToe with fn tactical_moves(_self) {
  []
}

///|
impl @core.EvaluatableGame for TicTacToe with fn move_priority(_self, action) {
  if action.raw() == 4 {
    100
  } else {
    0
  }
}

///|
test "AlphaBeta solves Tic-Tac-Toe optimal draw from start" {
  let mut game = TicTacToe::new()
  let cfg = @alphabeta.AlphaBetaConfig::new(
    max_depth=9,
    use_quiescence=false,
    top_k=3,
  )
  let engine = @alphabeta.AlphaBetaEngine::new(config=cfg)
  let first = engine.search(game)
  assert_eq(first.score, 0)
  assert_true(first.best_action is Some(_))
  assert_eq(first.top_moves.length(), 3)
  assert_true(first.stats.nodes > 0)
  while !game.outcome().is_terminal() {
    let res = engine.search(game)
    match res.best_action {
      Some(mv) => game = game.apply_move(mv)
      None => fail("expected move")
    }
  }
  assert_eq(game.outcome(), @core.GameOutcome::Draw)
}

///|
test "AlphaBeta finds immediate winning move and blocks opponent mate" {
  let mut g = TicTacToe::new()
  g = g.apply_move(@core.Action::new(0)) // X
  g = g.apply_move(@core.Action::new(3)) // O
  g = g.apply_move(@core.Action::new(1)) // X
  g = g.apply_move(@core.Action::new(4)) // O
  let res = @alphabeta.search(
    g,
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=6,
      use_quiescence=false,
      top_k=3,
    ),
  )
  assert_eq(res.best_action, Some(@core.Action::new(2)))
  assert_true(@core.is_mate_score(res.score))
  assert_eq(@core.mate_in_moves(res.score), Some(1))
  let mut g2 = TicTacToe::new()
  g2 = g2.apply_move(@core.Action::new(0)) // X
  g2 = g2.apply_move(@core.Action::new(3)) // O
  g2 = g2.apply_move(@core.Action::new(8)) // X
  g2 = g2.apply_move(@core.Action::new(4)) // O
  let res2 = @alphabeta.search(
    g2,
    config=@alphabeta.AlphaBetaConfig::new(max_depth=6, use_quiescence=false),
  )
  assert_eq(res2.best_action, Some(@core.Action::new(5)))
}

///|
test "PVS + Aspiration + LMR + History matches exact outcome and prunes cleanly" {
  let g = TicTacToe::new()
  let plain = @alphabeta.search(
    g,
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=9,
      use_quiescence=false,
      top_k=1,
      use_pvs=false,
      use_lmr=false,
      use_aspiration=false,
    ),
  )
  let pvs = @alphabeta.search(
    g,
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=9,
      use_quiescence=false,
      top_k=1,
      use_pvs=true,
      use_lmr=true,
      use_aspiration=true,
    ),
  )
  // Optimal Tic-Tac-Toe is a draw (score 0) under both configurations
  assert_eq(plain.score, 0)
  assert_eq(pvs.score, 0)
  assert_true(pvs.best_action is Some(_))
}
