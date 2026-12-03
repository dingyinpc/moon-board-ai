///|
/// Large finite score representing an immediate checkmate/win for the side to move.
/// Distance-to-mate adjusts this score by `-ply` so the engine always prefers faster wins
/// and slower losses.
pub const MATE_SCORE : Int32 = 1000000

///|
/// Threshold above which a score represents a forced mate in N plies.
pub const MATE_THRESHOLD : Int32 = 900000

///|
/// Strict alpha-beta search infinity bound (safely negatable without Int32 overflow).
pub const INF_SCORE : Int32 = 10000000

///|
/// Sentinel value for an unset or invalid action.
pub const NO_ACTION_RAW : Int32 = -1

///|
/// Player turn side in a two-player turn-based zero-sum game.
/// - Chess: `First` = White, `Second` = Black
/// - Xiangqi: `First` = Red, `Second` = Black
/// - Gomoku: `First` = Black (first mover), `Second` = White
#derive(Eq, @debug.Debug)
pub(all) enum Side {
  First
  Second
}

///|
pub fn Side::opposite(self : Side) -> Side {
  match self {
    First => Second
    Second => First
  }
}

///|
pub fn Side::index(self : Side) -> Int32 {
  match self {
    First => 0
    Second => 1
  }
}

///|
/// Terminal or ongoing state of a two-player game.
#derive(Eq, @debug.Debug)
pub(all) enum GameOutcome {
  Ongoing
  Win(Side)
  Draw
}

///|
pub fn GameOutcome::is_terminal(self : GameOutcome) -> Bool {
  match self {
    Ongoing => false
    Win(_) | Draw => true
  }
}

///|
/// Returns the terminal score from `perspective`'s point of view in `[-1.0, 1.0]`:
/// `1.0` for win, `0.0` for draw, `-1.0` for loss. Returns `None` if ongoing.
pub fn GameOutcome::reward_for(
  self : GameOutcome,
  perspective : Side,
) -> Double? {
  match self {
    Ongoing => None
    Draw => Some(0.0)
    Win(winner) => if winner == perspective { Some(1.0) } else { Some(-1.0) }
  }
}

///|
/// Compact, zero-allocation move identifier (OpenSpiel-style integer action).
/// Each game defines its own deterministic bit-packing and human-readable notation.
#derive(Eq, @debug.Debug)
pub(all) struct Action(Int32)

///|
pub fn Action::new(raw : Int32) -> Action {
  Action(raw)
}

///|
pub fn Action::none() -> Action {
  Action(NO_ACTION_RAW)
}

///|
pub fn Action::raw(self : Action) -> Int32 {
  self.0
}

///|
pub fn Action::is_valid(self : Action) -> Bool {
  self.0 != NO_ACTION_RAW
}

///|
/// Scored root candidate move returned for explainability, hint UIs, and analysis.
#derive(Eq, @debug.Debug)
pub(all) struct ScoredMove {
  action : Action
  notation : String
  score : Int32
  visits : Int32
  win_rate : Double
  pv : Array[Action]
}

///|
pub fn ScoredMove::new(
  action : Action,
  notation : String,
  score : Int32,
  visits~ : Int32 = 0,
  win_rate~ : Double = 0.5,
  pv~ : Array[Action] = [],
) -> ScoredMove {
  { action, notation, score, visits, win_rate, pv, }
}

///|
/// Telemetry collected during a single AI search invocation.
#derive(Eq, @debug.Debug)
pub(all) struct SearchStats {
  nodes : Int32
  qnodes : Int32
  tt_hits : Int32
  tt_cutoffs : Int32
  completed_depth : Int32
  simulations : Int32
}

///|
pub fn SearchStats::empty() -> SearchStats {
  {
    nodes: 0,
    qnodes: 0,
    tt_hits: 0,
    tt_cutoffs: 0,
    completed_depth: 0,
    simulations: 0,
  }
}

///|
/// Unified result returned by all search engines (`AlphaBeta`, `MCTS`, `Greedy`, `Random`).
#derive(Eq, @debug.Debug)
pub(all) struct SearchResult {
  best_action : Action?
  best_notation : String
  score : Int32
  pv : Array[Action]
  pv_notations : Array[String]
  top_moves : Array[ScoredMove]
  stats : SearchStats
}

///|
pub fn SearchResult::empty() -> SearchResult {
  {
    best_action: None,
    best_notation: "",
    score: 0,
    pv: [],
    pv_notations: [],
    top_moves: [],
    stats: SearchStats::empty(),
  }
}

///|
/// Checks whether an integer score encodes a forced mate.
pub fn is_mate_score(score : Int32) -> Bool {
  score >= MATE_THRESHOLD || score <= -MATE_THRESHOLD
}

///|
/// Converts a forced-mate score into signed full-move count (`+1` = mate in 1, `-2` = mated in 2).
/// Returns `None` if the score is not a mate score.
pub fn mate_in_moves(score : Int32) -> Int32? {
  if score >= MATE_THRESHOLD {
    let plies = MATE_SCORE - score
    Some((plies + 1) / 2)
  } else if score <= -MATE_THRESHOLD {
    let plies = MATE_SCORE + score
    Some(-((plies + 1) / 2))
  } else {
    None
  }
}
