///|
/// Stateful lightweight Universal Chess Interface (UCI) session for `ChessGame`.
/// Pure line-in / lines-out design makes it portable across CLI, GUI wrappers, Web, and tests.
pub struct UciSession {
  mut game : @chess.ChessGame
  mut ab_engine : @alphabeta.AlphaBetaEngine
  mut default_depth : Int32
  mut engine_mode : String // "alphabeta" | "mcts" | "greedy" | "random"
  mut mcts_sims : Int32
}

///|
pub fn UciSession::new(
  default_depth~ : Int32 = 3,
  mcts_sims~ : Int32 = 300,
) -> UciSession {
  let d = if default_depth < 1 { 1 } else { default_depth }
  {
    game: @chess.ChessGame::startpos(),
    ab_engine: @alphabeta.AlphaBetaEngine::new(
      config=@alphabeta.AlphaBetaConfig::new(max_depth=d, top_k=1),
    ),
    default_depth: d,
    engine_mode: "alphabeta",
    mcts_sims: if mcts_sims < 10 {
      10
    } else {
      mcts_sims
    },
  }
}

///|
pub fn UciSession::current_fen(self : UciSession) -> String {
  self.game.to_fen()
}

///|
fn split_ws(line : String) -> Array[String] {
  let out : Array[String] = []
  let cur = StringBuilder()
  let mut has_chars = false
  for ch in line {
    if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' || ch == '\u{FEFF}' {
      if has_chars {
        out.push(cur.to_string())
        cur.reset()
        has_chars = false
      }
    } else {
      cur.write_char(ch)
      has_chars = true
    }
  }
  if has_chars {
    out.push(cur.to_string())
  }
  out
}

///|
fn parse_nonneg_int(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut val = 0
  for ch in s {
    let d = ch.to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      return None
    }
    val = val * 10 + d
  }
  Some(val)
}

///|
fn join_strings(items : Array[String], sep : String) -> String {
  let buf = StringBuilder()
  for i in 0..<items.length() {
    if i > 0 {
      buf.write_string(sep)
    }
    buf.write_string(items[i])
  }
  buf.to_string()
}

///|
/// Maps a per-move time budget in milliseconds to a safe `(depth, max_nodes)` pair
/// so real UCI GUIs (CuteChess / Arena) stay responsive and never flag on time.
fn time_budget_to_search_limits(budget_ms : Int32) -> (Int32, Int32) {
  if budget_ms <= 200 {
    (2, 12000)
  } else if budget_ms <= 800 {
    (3, 50000)
  } else if budget_ms <= 2500 {
    (4, 160000)
  } else {
    (4, 350000)
  }
}

///|
fn UciSession::handle_position(
  self : UciSession,
  tokens : Array[String],
) -> Array[String] {
  if tokens.length() < 2 {
    return ["info string invalid position command"]
  }
  let mut idx = 1
  let mut base_game = @chess.ChessGame::startpos()
  if tokens[idx] == "startpos" {
    idx += 1
  } else if tokens[idx] == "fen" {
    idx += 1
    let fen_parts : Array[String] = []
    while idx < tokens.length() && tokens[idx] != "moves" {
      fen_parts.push(tokens[idx])
      idx += 1
    }
    let fen = join_strings(fen_parts, " ")
    match @chess.ChessGame::from_fen(fen) {
      Ok(g) => base_game = g
      Err(err) => return ["info string bad fen: \{err}"]
    }
  } else {
    return ["info string expected startpos or fen"]
  }
  if idx < tokens.length() && tokens[idx] == "moves" {
    idx += 1
    while idx < tokens.length() {
      let mv_str = tokens[idx]
      match base_game.parse_move(mv_str) {
        Some(act) => base_game = base_game.apply_move(act)
        None => return ["info string illegal move in position: \{mv_str}"]
      }
      idx += 1
    }
  }
  self.game = base_game
  []
}

///|
fn UciSession::handle_setoption(
  self : UciSession,
  tokens : Array[String],
) -> Array[String] {
  let mut name_idx = -1
  let mut val_idx = -1
  for i in 1..<tokens.length() {
    if tokens[i] == "name" && name_idx < 0 {
      name_idx = i + 1
    } else if tokens[i] == "value" && val_idx < 0 {
      val_idx = i + 1
    }
  }
  if name_idx < 0 || val_idx < 0 || val_idx >= tokens.length() {
    return []
  }
  let opt_name = tokens[name_idx].to_lower()
  let opt_val = tokens[val_idx].to_lower()
  if opt_name == "depth" {
    match parse_nonneg_int(opt_val) {
      Some(d) =>
        if d >= 1 && d <= 12 {
          self.default_depth = d
          self.ab_engine = @alphabeta.AlphaBetaEngine::new(
            config=@alphabeta.AlphaBetaConfig::new(max_depth=d, top_k=1),
          )
        }
      None => return ["info string invalid depth value"]
    }
  } else if opt_name == "engine" {
    if opt_val == "alphabeta" ||
      opt_val == "mcts" ||
      opt_val == "greedy" ||
      opt_val == "random" {
      self.engine_mode = opt_val
    } else {
      return ["info string unknown engine mode: \{opt_val}"]
    }
  } else if opt_name == "simulations" {
    match parse_nonneg_int(opt_val) {
      Some(s) => if s >= 10 { self.mcts_sims = s }
      None => return ["info string invalid simulations value"]
    }
  }
  []
}

///|
fn UciSession::handle_go(
  self : UciSession,
  tokens : Array[String],
) -> Array[String] {
  let mut depth = self.default_depth
  let mut max_nodes = 500000
  let mut sims = self.mcts_sims
  let mut explicit_depth = false
  let mut explicit_nodes = false
  let mut movetime = -1
  let mut wtime = -1
  let mut btime = -1
  let mut winc = 0
  let mut binc = 0
  let mut movestogo = 25
  let mut i = 1
  while i < tokens.length() {
    let tok = tokens[i]
    if tok == "depth" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(d) =>
          if d >= 1 {
            depth = d
            explicit_depth = true
          }
        None => ()
      }
      i += 2
    } else if tok == "nodes" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(n) =>
          if n >= 1 {
            max_nodes = n
            explicit_nodes = true
          }
        None => ()
      }
      i += 2
    } else if tok == "simulations" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(s) => if s >= 10 { sims = s }
        None => ()
      }
      i += 2
    } else if tok == "movetime" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(ms) => movetime = ms
        None => ()
      }
      i += 2
    } else if tok == "wtime" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(ms) => wtime = ms
        None => ()
      }
      i += 2
    } else if tok == "btime" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(ms) => btime = ms
        None => ()
      }
      i += 2
    } else if tok == "winc" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(ms) => winc = ms
        None => ()
      }
      i += 2
    } else if tok == "binc" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(ms) => binc = ms
        None => ()
      }
      i += 2
    } else if tok == "movestogo" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(m) => if m >= 1 { movestogo = m }
        None => ()
      }
      i += 2
    } else {
      i += 1
    }
  }
  if !explicit_depth && !explicit_nodes {
    let budget_ms = if movetime >= 0 {
      movetime
    } else if self.game.side_to_move() == @core.Side::First && wtime >= 0 {
      wtime / movestogo + winc / 2
    } else if self.game.side_to_move() == @core.Side::Second && btime >= 0 {
      btime / movestogo + binc / 2
    } else {
      -1
    }
    if budget_ms >= 0 {
      let (td, tn) = time_budget_to_search_limits(budget_ms)
      depth = td
      max_nodes = tn
    }
  }
  let res = if self.engine_mode == "alphabeta" {
    if depth == self.ab_engine.config.max_depth &&
      max_nodes == self.ab_engine.config.max_nodes {
      self.ab_engine.search(self.game)
    } else {
      @alphabeta.search(
        self.game,
        config=@alphabeta.AlphaBetaConfig::new(
          max_depth=depth,
          max_nodes~,
          top_k=1,
        ),
      )
    }
  } else if self.engine_mode == "mcts" {
    @baselines.search_best(
      self.game,
      @baselines.EngineKind::Mcts(@mcts.MctsConfig::new(simulations=sims)),
    )
  } else if self.engine_mode == "greedy" {
    @baselines.search_best(
      self.game,
      @baselines.EngineKind::Greedy(@baselines.GreedyConfig::new()),
    )
  } else {
    @baselines.search_best(
      self.game,
      @baselines.EngineKind::Random(@baselines.RandomConfig::new()),
    )
  }
  match res.best_action {
    None => ["bestmove 0000"]
    Some(_) => {
      let score_str = match @core.mate_in_moves(res.score) {
        Some(m) => "mate \{m}"
        None => "cp \{res.score}"
      }
      let pv_str = join_strings(res.pv_notations, " ")
      let info = "info depth \{res.stats.completed_depth} score \{score_str} nodes \{res.stats.nodes} pv \{pv_str}"
      [info, "bestmove \{res.best_notation}"]
    }
  }
}

///|
/// Processes a single UCI command line and returns `(output_lines, should_quit)`.
pub fn UciSession::handle_line(
  self : UciSession,
  line : String,
) -> (Array[String], Bool) {
  let tokens = split_ws(line)
  if tokens.length() == 0 {
    return ([], false)
  }
  match tokens[0] {
    "uci" =>
      (
        [
          "id name moon-board-ai 0.1.0",
          "id author dingyinpc",
          "option name Depth type spin default \{self.default_depth} min 1 max 12",
          "option name Engine type combo default alphabeta var alphabeta var mcts var greedy var random",
          "option name Simulations type spin default \{self.mcts_sims} min 10 max 20000",
          "uciok",
        ],
        false,
      )
    "isready" => (["readyok"], false)
    "ucinewgame" => {
      self.game = @chess.ChessGame::startpos()
      self.ab_engine.clear_tt()
      ([], false)
    }
    "position" => (self.handle_position(tokens), false)
    "setoption" => (self.handle_setoption(tokens), false)
    "go" => (self.handle_go(tokens), false)
    "stop" | "ponderhit" => ([], false)
    "d" => ([self.game.render(), "Fen: \{self.game.to_fen()}"], false)
    "quit" => ([], true)
    _ => (["info string unknown command: \{tokens[0]}"], false)
  }
}
