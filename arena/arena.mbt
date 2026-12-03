///|
/// Named engine competitor entry for head-to-head matches and round-robin tournaments.
#derive(Eq, @debug.Debug)
pub(all) struct NamedEngine {
  name : String
  engine : @baselines.EngineKind
}

///|
pub fn NamedEngine::new(
  name : String,
  engine : @baselines.EngineKind,
) -> NamedEngine {
  { name, engine, }
}

///|
/// Configuration for automated Arena matches.
#derive(Eq, @debug.Debug)
pub(all) struct ArenaConfig {
  games_per_pair : Int32
  swap_sides : Bool
  max_plies : Int32
  base_seed : UInt64
}

///|
pub fn ArenaConfig::new(
  games_per_pair~ : Int32 = 4,
  swap_sides~ : Bool = true,
  max_plies~ : Int32 = 120,
  base_seed~ : UInt64 = 202612UL,
) -> ArenaConfig {
  {
    games_per_pair: if games_per_pair < 1 {
      1
    } else {
      games_per_pair
    },
    swap_sides,
    max_plies: if max_plies < 2 {
      2
    } else {
      max_plies
    },
    base_seed,
  }
}

///|
/// Aggregated statistics for a head-to-head match between two engines.
#derive(Eq, @debug.Debug)
pub(all) struct MatchStats {
  game_name : String
  player_a : String
  player_b : String
  a_wins : Int32
  b_wins : Int32
  draws : Int32
  first_mover_wins : Int32
  second_mover_wins : Int32
  total_plies : Int32
  a_nodes : Int32
  b_nodes : Int32
  a_moves : Int32
  b_moves : Int32
}

///|
pub fn MatchStats::total_games(self : MatchStats) -> Int32 {
  self.a_wins + self.b_wins + self.draws
}

///|
/// Score rate of `player_a` in `[0.0, 1.0]` (win = 1.0, draw = 0.5, loss = 0.0).
pub fn MatchStats::a_score_rate(self : MatchStats) -> Double {
  let total = self.total_games()
  if total == 0 {
    return 0.5
  }
  (self.a_wins.to_double() + 0.5 * self.draws.to_double()) / total.to_double()
}

///|
/// Estimates Elo rating difference `(Elo_A - Elo_B)` from match score rate,
/// clamped to `[-400, +400]` for 0% / 100% sweeps.
pub fn MatchStats::elo_diff(self : MatchStats) -> Int32 {
  let s = self.a_score_rate()
  if s >= 0.999 {
    return 400
  }
  if s <= 0.001 {
    return -400
  }
  // delta = -400 * log10(1/s - 1) = -400 * ln(1/s - 1) / ln(10)
  let ratio = 1.0 / s - 1.0
  let raw = -400.0 * @math.ln(ratio) / 2.302585092994046
  if raw > 400.0 {
    400
  } else if raw < -400.0 {
    -400
  } else {
    raw.to_int()
  }
}

///|
pub fn MatchStats::avg_plies(self : MatchStats) -> Int32 {
  let total = self.total_games()
  if total == 0 {
    0
  } else {
    self.total_plies / total
  }
}

///|
pub fn MatchStats::a_avg_nodes(self : MatchStats) -> Int32 {
  if self.a_moves == 0 {
    0
  } else {
    self.a_nodes / self.a_moves
  }
}

///|
pub fn MatchStats::b_avg_nodes(self : MatchStats) -> Int32 {
  if self.b_moves == 0 {
    0
  } else {
    self.b_nodes / self.b_moves
  }
}

///|
/// Single engine leaderboard row in a round-robin tournament.
#derive(Eq, @debug.Debug)
pub(all) struct StandingRow {
  name : String
  games : Int32
  wins : Int32
  draws : Int32
  losses : Int32
  points_x2 : Int32 // 2 * points (Win=2, Draw=1, Loss=0) for exact integer sorting
  avg_nodes : Int32
}

///|
/// Full round-robin tournament report across multiple engines.
#derive(Eq, @debug.Debug)
pub(all) struct TournamentReport {
  game_name : String
  matches : Array[MatchStats]
  standings : Array[StandingRow]
}

///|
fn reseed_engine(
  engine : @baselines.EngineKind,
  salt : UInt64,
) -> @baselines.EngineKind {
  match engine {
    Random(cfg) =>
      @baselines.EngineKind::Random(
        @baselines.RandomConfig::new(seed=cfg.seed ^ salt),
      )
    Greedy(cfg) =>
      @baselines.EngineKind::Greedy(
        @baselines.GreedyConfig::new(
          noise_cp=cfg.noise_cp,
          seed=cfg.seed ^ salt,
          top_k=cfg.top_k,
        ),
      )
    Mcts(cfg) =>
      @baselines.EngineKind::Mcts(
        @mcts.MctsConfig::new(
          simulations=cfg.simulations,
          exploration_c=cfg.exploration_c,
          max_rollout_steps=cfg.max_rollout_steps,
          seed=cfg.seed ^ salt,
          top_k=cfg.top_k,
        ),
      )
    AlphaBeta(_) => engine
  }
}

///|
/// Runs an automated head-to-head match between `player_a` and `player_b`
/// on any `@core.EvaluatableGame`, optionally swapping first-mover side each game.
pub fn[G : @core.EvaluatableGame] run_match(
  initial_game : G,
  player_a : NamedEngine,
  player_b : NamedEngine,
  config~ : ArenaConfig = ArenaConfig::new(),
) -> MatchStats {
  let mut a_wins = 0
  let mut b_wins = 0
  let mut draws = 0
  let mut first_mover_wins = 0
  let mut second_mover_wins = 0
  let mut total_plies = 0
  let mut a_nodes = 0
  let mut b_nodes = 0
  let mut a_moves = 0
  let mut b_moves = 0
  for g_idx in 0..<config.games_per_pair {
    let a_is_first = !config.swap_sides || g_idx % 2 == 0
    let mut game = initial_game
    let mut plies = 0
    while plies < config.max_plies &&
          !@core.BoardGame::outcome(game).is_terminal() {
      let side = @core.BoardGame::side_to_move(game)
      let is_a_turn = (side == @core.Side::First && a_is_first) ||
        (side == @core.Side::Second && !a_is_first)
      let salt = config.base_seed ^
        ((g_idx + 1).to_uint64() * 0x9E3779B97F4A7C15UL) ^
        ((plies + 1).to_uint64() * 0xBF58476D1CE4E5B9UL)
      let eng = if is_a_turn {
        reseed_engine(player_a.engine, salt)
      } else {
        reseed_engine(player_b.engine, salt)
      }
      let res = @baselines.search_best(game, eng)
      if is_a_turn {
        a_nodes += res.stats.nodes
        a_moves += 1
      } else {
        b_nodes += res.stats.nodes
        b_moves += 1
      }
      match res.best_action {
        Some(mv) => {
          game = @core.BoardGame::apply_move(game, mv)
          plies += 1
        }
        None => break
      }
    }
    total_plies += plies
    match @core.BoardGame::outcome(game) {
      Win(First) => {
        first_mover_wins += 1
        if a_is_first {
          a_wins += 1
        } else {
          b_wins += 1
        }
      }
      Win(Second) => {
        second_mover_wins += 1
        if a_is_first {
          b_wins += 1
        } else {
          a_wins += 1
        }
      }
      Draw | Ongoing => draws += 1
    }
  }
  {
    game_name: @core.BoardGame::game_name(initial_game),
    player_a: player_a.name,
    player_b: player_b.name,
    a_wins,
    b_wins,
    draws,
    first_mover_wins,
    second_mover_wins,
    total_plies,
    a_nodes,
    b_nodes,
    a_moves,
    b_moves,
  }
}

///|
/// Runs an all-pairs round-robin tournament across `competitors` and returns ranked standings.
pub fn[G : @core.EvaluatableGame] run_round_robin(
  initial_game : G,
  competitors : Array[NamedEngine],
  config~ : ArenaConfig = ArenaConfig::new(),
) -> TournamentReport {
  let n = competitors.length()
  let matches : Array[MatchStats] = []
  let wins = Array::make(n, 0)
  let draws = Array::make(n, 0)
  let losses = Array::make(n, 0)
  let nodes = Array::make(n, 0)
  let moves = Array::make(n, 0)
  for i in 0..<n {
    for j in (i + 1)..<n {
      let pair_cfg = ArenaConfig::new(
        games_per_pair=config.games_per_pair,
        swap_sides=config.swap_sides,
        max_plies=config.max_plies,
        base_seed=config.base_seed ^ ((i * 31 + j).to_uint64() * 0x517CC1B7UL),
      )
      let m = run_match(
        initial_game,
        competitors[i],
        competitors[j],
        config=pair_cfg,
      )
      wins[i] += m.a_wins
      draws[i] += m.draws
      losses[i] += m.b_wins
      nodes[i] += m.a_nodes
      moves[i] += m.a_moves
      wins[j] += m.b_wins
      draws[j] += m.draws
      losses[j] += m.a_wins
      nodes[j] += m.b_nodes
      moves[j] += m.b_moves
      matches.push(m)
    }
  }
  let standings : Array[StandingRow] = []
  for i in 0..<n {
    let g_cnt = wins[i] + draws[i] + losses[i]
    let avg_n = if moves[i] == 0 { 0 } else { nodes[i] / moves[i] }
    standings.push({
      name: competitors[i].name,
      games: g_cnt,
      wins: wins[i],
      draws: draws[i],
      losses: losses[i],
      points_x2: wins[i] * 2 + draws[i],
      avg_nodes: avg_n,
    })
  }
  // Sort descending by points_x2, tie-break by wins
  for i in 1..<standings.length() {
    let cur = standings[i]
    let mut j = i - 1
    while j >= 0 &&
          (
            standings[j].points_x2 < cur.points_x2 ||
            (
              standings[j].points_x2 == cur.points_x2 &&
              standings[j].wins < cur.wins
            )
          ) {
      standings[j + 1] = standings[j]
      j -= 1
    }
    standings[j + 1] = cur
  }
  { game_name: @core.BoardGame::game_name(initial_game), matches, standings, }
}
