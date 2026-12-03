///|
/// Tiny deterministic Nim-like game (pick 1..3 stones from pile; taking last stone wins)
/// for verifying unified dispatching across all 4 engines.
struct TakeAway {
  stones : Int32
  turn : @core.Side
}

///|
fn TakeAway::new(stones : Int32) -> TakeAway {
  { stones, turn: First, }
}

///|
fn TakeAway::outcome(self : TakeAway) -> @core.GameOutcome {
  if self.stones <= 0 {
    Win(self.turn.opposite())
  } else {
    Ongoing
  }
}

///|
fn TakeAway::legal_moves(self : TakeAway) -> Array[@core.Action] {
  let out : Array[@core.Action] = []
  if self.stones <= 0 {
    return out
  }
  let lim = if self.stones < 3 { self.stones } else { 3 }
  for k in 1..<=lim {
    out.push(@core.Action::new(k))
  }
  out
}

///|
fn TakeAway::apply_move(self : TakeAway, action : @core.Action) -> TakeAway {
  { stones: self.stones - action.raw(), turn: self.turn.opposite(), }
}

///|
impl @core.BoardGame for TakeAway with fn game_name(_self) {
  "take-away"
}

///|
impl @core.BoardGame for TakeAway with fn side_to_move(self) {
  self.turn
}

///|
impl @core.BoardGame for TakeAway with fn outcome(self) {
  self.outcome()
}

///|
impl @core.BoardGame for TakeAway with fn legal_moves(self) {
  self.legal_moves()
}

///|
impl @core.BoardGame for TakeAway with fn apply_move(self, action) {
  self.apply_move(action)
}

///|
impl @core.BoardGame for TakeAway with fn position_hash(self) {
  (self.stones * 2 + self.turn.index()).to_uint64()
}

///|
impl @core.BoardGame for TakeAway with fn format_move(_self, action) {
  "take-\{action.raw()}"
}

///|
impl @core.BoardGame for TakeAway with fn parse_move(_self, _s) {
  None
}

///|
impl @core.BoardGame for TakeAway with fn render(self) {
  "stones=\{self.stones}"
}

///|
impl @core.EvaluatableGame for TakeAway with fn evaluate(self) {
  // Position divisible by 4 is losing for side to move
  if self.stones % 4 == 0 {
    -100
  } else {
    100
  }
}

///|
impl @core.EvaluatableGame for TakeAway with fn tactical_moves(_self) {
  []
}

///|
impl @core.EvaluatableGame for TakeAway with fn move_priority(_self, action) {
  action.raw()
}

///|
test "All 4 engines dispatch cleanly through search_best" {
  let g = TakeAway::new(6) // Winning move is take-2 (leaves 4 for opponent)
  let r_rand = @baselines.search_best(
    g,
    @baselines.EngineKind::Random(@baselines.RandomConfig::new(seed=7UL)),
  )
  assert_true(r_rand.best_action is Some(_))
  let r_greedy = @baselines.search_best(
    g,
    @baselines.EngineKind::Greedy(@baselines.GreedyConfig::new(top_k=3)),
  )
  assert_eq(r_greedy.best_action, Some(@core.Action::new(2)))
  assert_eq(r_greedy.top_moves.length(), 3)
  let r_ab = @baselines.search_best(
    g,
    @baselines.EngineKind::AlphaBeta(
      @alphabeta.AlphaBetaConfig::new(max_depth=6, use_quiescence=false),
    ),
  )
  assert_eq(r_ab.best_action, Some(@core.Action::new(2)))
  assert_true(@core.is_mate_score(r_ab.score))
  let r_mcts = @baselines.search_best(
    g,
    @baselines.EngineKind::Mcts(
      @mcts.MctsConfig::new(simulations=300, seed=11UL),
    ),
  )
  assert_eq(r_mcts.best_action, Some(@core.Action::new(2)))
}

///|
test "Greedy takes immediate winning move even with noise" {
  let g = TakeAway::new(3)
  let res = @baselines.search_greedy(
    g,
    config=@baselines.GreedyConfig::new(noise_cp=500, seed=1UL),
  )
  assert_eq(res.best_action, Some(@core.Action::new(3)))
  assert_true(@core.is_mate_score(res.score))
}
