///|
/// Four game-developer friendly AI difficulty presets.
#derive(Eq, @debug.Debug)
pub(all) enum Difficulty {
  Beginner
  Intermediate
  Hard
  Master
}

///|
pub fn Difficulty::name(self : Difficulty) -> String {
  match self {
    Beginner => "Beginner"
    Intermediate => "Intermediate"
    Hard => "Hard"
    Master => "Master"
  }
}

///|
/// Maps a difficulty tier to a tuned `@baselines.EngineKind` configuration.
pub fn Difficulty::to_engine(
  self : Difficulty,
  seed~ : UInt64 = 42UL,
  top_k~ : Int32 = 3,
) -> @baselines.EngineKind {
  match self {
    Beginner =>
      @baselines.EngineKind::Greedy(
        @baselines.GreedyConfig::new(noise_cp=120, seed~, top_k~),
      )
    Intermediate =>
      @baselines.EngineKind::AlphaBeta(
        @alphabeta.AlphaBetaConfig::new(
          max_depth=2,
          max_nodes=30000,
          use_quiescence=true,
          max_qdepth=4,
          tt_size_pow2=13,
          top_k~,
        ),
      )
    Hard =>
      @baselines.EngineKind::AlphaBeta(
        @alphabeta.AlphaBetaConfig::new(
          max_depth=3,
          max_nodes=120000,
          use_quiescence=true,
          max_qdepth=6,
          tt_size_pow2=15,
          top_k~,
        ),
      )
    Master =>
      @baselines.EngineKind::AlphaBeta(
        @alphabeta.AlphaBetaConfig::new(
          max_depth=4,
          max_nodes=500000,
          use_quiescence=true,
          max_qdepth=8,
          tt_size_pow2=16,
          top_k~,
        ),
      )
  }
}
