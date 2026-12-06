///|
/// Creates a new Gomoku game session (default `15x15` board with radius-2 candidate pruning).
pub fn new_gomoku_session(
  size~ : Int32 = 15,
  candidate_radius~ : Int32 = 2,
) -> @sdk.GameSession[@gomoku.GomokuGame] {
  @sdk.GameSession::new(@gomoku.GomokuGame::new(size~, candidate_radius~))
}

///|
/// Creates a new International Chess session from the standard starting position.
pub fn new_chess_session() -> @sdk.GameSession[@chess.ChessGame] {
  @sdk.GameSession::new(@chess.ChessGame::startpos())
}

///|
/// Creates an International Chess session initialized from a standard FEN string.
pub fn chess_session_from_fen(
  fen : String,
) -> Result[@sdk.GameSession[@chess.ChessGame], String] {
  match @chess.ChessGame::from_fen(fen) {
    Ok(g) => Ok(@sdk.GameSession::new(g))
    Err(e) => Err(e)
  }
}

///|
/// Creates a new Chinese Chess (Xiangqi) session from the standard initial position.
pub fn new_xiangqi_session() -> @sdk.GameSession[@xiangqi.XiangqiGame] {
  @sdk.GameSession::new(@xiangqi.XiangqiGame::initial())
}

///|
/// Creates a Chinese Chess (Xiangqi) session initialized from a XiangqiFEN string.
pub fn xiangqi_session_from_fen(
  fen : String,
) -> Result[@sdk.GameSession[@xiangqi.XiangqiGame], String] {
  match @xiangqi.XiangqiGame::from_fen(fen) {
    Ok(g) => Ok(@sdk.GameSession::new(g))
    Err(e) => Err(e)
  }
}

///|
/// Creates a UCI (April 2006 core) protocol session for International Chess.
pub fn new_uci_session(
  default_depth~ : Int32 = 3,
  mcts_sims~ : Int32 = 300,
) -> @uci.UciSession {
  @uci.UciSession::new(default_depth~, mcts_sims~)
}

///|
/// Creates a UCCI (v3.0 core) protocol session for Chinese Chess (Xiangqi).
pub fn new_ucci_session(
  default_depth~ : Int32 = 3,
  mcts_sims~ : Int32 = 200,
) -> @ucci.UcciSession {
  @ucci.UcciSession::new(default_depth~, mcts_sims~)
}

///|
/// Convenience constructor for an Alpha-Beta engine configuration.
pub fn alphabeta_engine(
  max_depth~ : Int32 = 3,
  max_nodes~ : Int32 = 300000,
  use_quiescence~ : Bool = true,
  top_k~ : Int32 = 3,
) -> @baselines.EngineKind {
  @baselines.EngineKind::AlphaBeta(
    @alphabeta.AlphaBetaConfig::new(
      max_depth~,
      max_nodes~,
      use_quiescence~,
      top_k~,
    ),
  )
}

///|
/// Convenience constructor for a deterministic UCT MCTS engine configuration.
pub fn mcts_engine(
  simulations~ : Int32 = 300,
  exploration_c~ : Double = 1.4142135623730951,
  max_rollout_steps~ : Int32 = 80,
  seed~ : UInt64 = 42UL,
  top_k~ : Int32 = 3,
) -> @baselines.EngineKind {
  @baselines.EngineKind::Mcts(
    @mcts.MctsConfig::new(
      simulations~,
      exploration_c~,
      max_rollout_steps~,
      seed~,
      top_k~,
    ),
  )
}

///|
/// Convenience constructor for a 1-ply Greedy engine configuration.
pub fn greedy_engine(
  noise_cp~ : Int32 = 0,
  seed~ : UInt64 = 42UL,
  top_k~ : Int32 = 3,
) -> @baselines.EngineKind {
  @baselines.EngineKind::Greedy(
    @baselines.GreedyConfig::new(noise_cp~, seed~, top_k~),
  )
}

///|
/// Convenience constructor for a deterministic Random baseline engine.
pub fn random_engine(seed~ : UInt64 = 42UL) -> @baselines.EngineKind {
  @baselines.EngineKind::Random(@baselines.RandomConfig::new(seed~))
}

///|
/// Runs any `@baselines.EngineKind` on any `@core.EvaluatableGame`.
pub fn[G : @core.EvaluatableGame] search_best(
  game : G,
  engine : @baselines.EngineKind,
) -> @core.SearchResult {
  @baselines.search_best(game, engine)
}

///|
/// Runs an automated round-robin Arena tournament across multiple named engines.
pub fn[G : @core.EvaluatableGame] run_arena(
  initial_game : G,
  competitors : Array[@arena.NamedEngine],
  games_per_pair~ : Int32 = 2,
  swap_sides~ : Bool = true,
  max_plies~ : Int32 = 60,
) -> @arena.TournamentReport {
  @arena.run_round_robin(
    initial_game,
    competitors,
    config=@arena.ArenaConfig::new(games_per_pair~, swap_sides~, max_plies~),
  )
}
