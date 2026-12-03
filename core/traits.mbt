///|
/// Core abstraction for any deterministic two-player turn-based zero-sum board game.
/// Implementing `BoardGame` immediately unlocks `MCTS`, `Random`, `GameSession`, and `Arena`.
pub(open) trait BoardGame {
  /// Human-readable game identifier (e.g. "gomoku", "chess", "xiangqi").
  fn game_name(Self) -> String
  /// Which side is to move in the current state.
  fn side_to_move(Self) -> Side
  /// Returns all legal actions in the current state (empty when terminal).
  fn legal_moves(Self) -> Array[Action]
  /// Applies a legal action and returns the resulting immutable next game state.
  fn apply_move(Self, Action) -> Self
  /// Returns `Ongoing`, `Win(side)`, or `Draw`.
  fn outcome(Self) -> GameOutcome
  /// 64-bit position fingerprint (typically Zobrist hash) used by transposition tables
  /// and threefold-repetition detection.
  fn position_hash(Self) -> UInt64
  /// Formats an action into human-readable/protocol notation (e.g. "e2e4", "h8").
  fn format_move(Self, Action) -> String
  /// Parses human-readable/protocol notation into a legal action if valid.
  fn parse_move(Self, String) -> Action?
  /// Renders an ASCII/Unicode representation of the board for CLI and debugging.
  fn render(Self) -> String
}

///|
/// Heuristic and tactical extension of `BoardGame`.
/// Implementing `EvaluatableGame` unlocks `AlphaBeta` (with quiescence search and move ordering)
/// and `Greedy` engines.
pub(open) trait EvaluatableGame: BoardGame {
  /// Static heuristic score from the perspective of `side_to_move(self)`.
  /// Positive values favor the side to move; units are roughly centipawns.
  fn evaluate(Self) -> Int32
  /// Returns tactical moves (captures, promotions, critical threats) for quiescence search.
  /// Games without horizon capture chains may return an empty array.
  fn tactical_moves(Self) -> Array[Action]
  /// Static move ordering score (higher is searched first, e.g., MVV-LVA or threat priority).
  fn move_priority(Self, Action) -> Int32
}
