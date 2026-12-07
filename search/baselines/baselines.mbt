///|
/// Configuration for deterministic uniform-random move selection.
#derive(Eq, @debug.Debug)
pub(all) struct RandomConfig {
  seed : UInt64
}

///|
pub fn RandomConfig::new(seed~ : UInt64 = 0x12345678UL) -> RandomConfig {
  { seed, }
}

///|
/// Configuration for 1-ply heuristic Greedy search with optional Gaussian-like uniform noise
/// (useful for beginner/casual difficulty levels).
#derive(Eq, @debug.Debug)
pub(all) struct GreedyConfig {
  noise_cp : Int32
  seed : UInt64
  top_k : Int32
}

///|
pub fn GreedyConfig::new(
  noise_cp~ : Int32 = 0,
  seed~ : UInt64 = 0x98765432UL,
  top_k~ : Int32 = 3,
) -> GreedyConfig {
  {
    noise_cp: if noise_cp < 0 {
      0
    } else {
      noise_cp
    },
    seed,
    top_k: if top_k < 1 {
      1
    } else {
      top_k
    },
  }
}

///|
/// Unified engine selector across all four built-in search strategies.
#derive(Eq, @debug.Debug)
pub(all) enum EngineKind {
  Random(RandomConfig)
  Greedy(GreedyConfig)
  AlphaBeta(@alphabeta.AlphaBetaConfig)
  Mcts(@mcts.MctsConfig)
}

///|
pub fn EngineKind::name(self : EngineKind) -> String {
  match self {
    Random(_) => "Random"
    Greedy(cfg) =>
      if cfg.noise_cp > 0 {
        "Greedy(noise=\{cfg.noise_cp})"
      } else {
        "Greedy"
      }
    AlphaBeta(cfg) => "AlphaBeta(d=\{cfg.max_depth})"
    Mcts(cfg) => "MCTS(sim=\{cfg.simulations})"
  }
}

///|
fn filter_baseline_moves(
  legal : Array[@core.Action],
  allowed : Array[@core.Action]?,
) -> Array[@core.Action] {
  match allowed {
    None => legal
    Some(wanted) => {
      let out : Array[@core.Action] = []
      for mv in legal {
        let mut keep = false
        for w in wanted {
          if w == mv {
            keep = true
            break
          }
        }
        if keep {
          out.push(mv)
        }
      }
      out
    }
  }
}

///|
/// Picks a deterministic uniform-random legal move from any `@core.BoardGame`.
pub fn[G : @core.BoardGame] search_random(
  game : G,
  config~ : RandomConfig = RandomConfig::new(),
  root_moves_filter~ : Array[@core.Action]? = None,
) -> @core.SearchResult {
  if @core.BoardGame::outcome(game).is_terminal() {
    return @core.SearchResult::empty()
  }
  let moves = filter_baseline_moves(
    @core.BoardGame::legal_moves(game),
    root_moves_filter,
  )
  if moves.length() == 0 {
    return @core.SearchResult::empty()
  }
  let rng = @core.Rng::new(config.seed ^ @core.BoardGame::position_hash(game))
  let pick = moves[rng.next_int(moves.length())]
  let notation = @core.BoardGame::format_move(game, pick)
  {
    best_action: Some(pick),
    best_notation: notation,
    score: 0,
    pv: [pick],
    pv_notations: [notation],
    top_moves: [@core.ScoredMove::new(pick, notation, 0)],
    stats: {
      nodes: 1,
      qnodes: 0,
      tt_hits: 0,
      tt_cutoffs: 0,
      completed_depth: 0,
      simulations: 0,
    },
  }
}

///|
/// Evaluates every legal move with 1-ply lookahead (immediate terminal detection + static eval).
pub fn[G : @core.EvaluatableGame] search_greedy(
  game : G,
  config~ : GreedyConfig = GreedyConfig::new(),
  root_moves_filter~ : Array[@core.Action]? = None,
) -> @core.SearchResult {
  if @core.BoardGame::outcome(game).is_terminal() {
    return @core.SearchResult::empty()
  }
  let moves = filter_baseline_moves(
    @core.BoardGame::legal_moves(game),
    root_moves_filter,
  )
  if moves.length() == 0 {
    return @core.SearchResult::empty()
  }
  let my_side = @core.BoardGame::side_to_move(game)
  let rng = @core.Rng::new(config.seed ^ @core.BoardGame::position_hash(game))
  let scored : Array[(@core.Action, Int32)] = []
  for mv in moves {
    let child = @core.BoardGame::apply_move(game, mv)
    let mut sc = match @core.BoardGame::outcome(child) {
      Win(winner) =>
        if winner == my_side {
          @core.MATE_SCORE - 1
        } else {
          -(@core.MATE_SCORE - 1)
        }
      Draw => 0
      Ongoing => -@core.EvaluatableGame::evaluate(child)
    }
    if config.noise_cp > 0 && !@core.is_mate_score(sc) {
      let span = config.noise_cp * 2 + 1
      let jitter = rng.next_int(span) - config.noise_cp
      sc += jitter
    }
    scored.push((mv, sc))
    let mut j = scored.length() - 1
    while j > 0 && scored[j - 1].1 < scored[j].1 {
      let tmp = scored[j - 1]
      scored[j - 1] = scored[j]
      scored[j] = tmp
      j -= 1
    }
  }
  let best = scored[0]
  let best_notation = @core.BoardGame::format_move(game, best.0)
  let top_k = if config.top_k < scored.length() {
    config.top_k
  } else {
    scored.length()
  }
  let top_moves : Array[@core.ScoredMove] = []
  for i in 0..<top_k {
    let (mv, sc) = scored[i]
    top_moves.push(
      @core.ScoredMove::new(mv, @core.BoardGame::format_move(game, mv), sc, pv=[
        mv,
      ]),
    )
  }
  {
    best_action: Some(best.0),
    best_notation,
    score: best.1,
    pv: [best.0],
    pv_notations: [best_notation],
    top_moves,
    stats: {
      nodes: moves.length(),
      qnodes: 0,
      tt_hits: 0,
      tt_cutoffs: 0,
      completed_depth: 1,
      simulations: 0,
    },
  }
}

///|
/// Unified search entry point dispatching across `Random`, `Greedy`, `AlphaBeta`, and `Mcts`.
pub fn[G : @core.EvaluatableGame] search_best(
  game : G,
  engine : EngineKind,
) -> @core.SearchResult {
  match engine {
    Random(cfg) => search_random(game, config=cfg)
    Greedy(cfg) => search_greedy(game, config=cfg)
    AlphaBeta(cfg) => @alphabeta.search(game, config=cfg)
    Mcts(cfg) => @mcts.search(game, config=cfg)
  }
}
