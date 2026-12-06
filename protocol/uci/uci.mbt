///|
/// Stateful Universal Chess Interface (UCI, April 2006 core) session for `ChessGame`.
/// Supports synchronous `handle_line`, cooperative `set_stop_probe` / `set_info_sink`
/// for worker-backed async `stop`, and pure step-by-step `begin_line` / `step_search`.
pub struct UciSession {
  mut game : @chess.ChessGame
  mut ab_engine : @alphabeta.AlphaBetaEngine
  mut default_depth : Int32
  mut hash_mb : Int32
  mut tt_pow2 : Int32
  mut engine_mode : String // "alphabeta" | "mcts" | "greedy" | "random"
  mut mcts_sims : Int32
  mut stop_probe : () -> Bool
  mut has_stop_probe : Bool
  mut info_sink : (String) -> Unit
  mut has_info_sink : Bool
  mut active_search : @alphabeta.IncrementalSearch[@chess.ChessGame]?
}

///|
fn hash_mb_to_pow2(mb : Int32) -> Int32 {
  if mb <= 1 {
    14
  } else if mb <= 2 {
    15
  } else if mb <= 4 {
    16
  } else if mb <= 8 {
    17
  } else if mb <= 16 {
    18
  } else if mb <= 32 {
    19
  } else {
    20
  }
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
    hash_mb: 2,
    tt_pow2: 15,
    engine_mode: "alphabeta",
    mcts_sims: if mcts_sims < 10 {
      10
    } else {
      mcts_sims
    },
    stop_probe: fn() { false },
    has_stop_probe: false,
    info_sink: fn(_) { () },
    has_info_sink: false,
    active_search: None,
  }
}

///|
pub fn UciSession::set_stop_probe(
  self : UciSession,
  probe : () -> Bool,
) -> Unit {
  self.stop_probe = probe
  self.has_stop_probe = true
}

///|
pub fn UciSession::set_info_sink(
  self : UciSession,
  sink : (String) -> Unit,
) -> Unit {
  self.info_sink = sink
  self.has_info_sink = true
}

///|
pub fn UciSession::is_searching(self : UciSession) -> Bool {
  self.active_search is Some(_)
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
  if name_idx < 0 || name_idx >= tokens.length() {
    return []
  }
  // Support `setoption name Clear Hash` (2-word option name + button without `value`)
  let name_end = if val_idx >= 0 { val_idx - 1 } else { tokens.length() }
  let name_parts : Array[String] = []
  for i in name_idx..<name_end {
    name_parts.push(tokens[i].to_lower())
  }
  let opt_name = join_strings(name_parts, " ")
  if opt_name == "clear hash" {
    self.ab_engine.clear_tt()
    return []
  }
  if val_idx < 0 || val_idx >= tokens.length() {
    return []
  }
  let opt_val = tokens[val_idx].to_lower()
  if opt_name == "depth" {
    match parse_nonneg_int(opt_val) {
      Some(d) =>
        if d >= 1 && d <= 12 {
          self.default_depth = d
          self.ab_engine = @alphabeta.AlphaBetaEngine::new(
            config=@alphabeta.AlphaBetaConfig::new(
              max_depth=d,
              tt_size_pow2=self.tt_pow2,
              top_k=1,
            ),
          )
        }
      None => return ["info string invalid depth value"]
    }
  } else if opt_name == "hash" {
    match parse_nonneg_int(opt_val) {
      Some(mb) =>
        if mb >= 1 && mb <= 64 {
          self.hash_mb = mb
          self.tt_pow2 = hash_mb_to_pow2(mb)
          self.ab_engine = @alphabeta.AlphaBetaEngine::new(
            config=@alphabeta.AlphaBetaConfig::new(
              max_depth=self.default_depth,
              tt_size_pow2=self.tt_pow2,
              top_k=1,
            ),
          )
        }
      None => return ["info string invalid hash value"]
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
fn format_uci_info(res : @core.SearchResult) -> String {
  let score_str = match @core.mate_in_moves(res.score) {
    Some(m) => "mate \{m}"
    None => "cp \{res.score}"
  }
  let pv_str = join_strings(res.pv_notations, " ")
  "info depth \{res.stats.completed_depth} score \{score_str} nodes \{res.stats.nodes} pv \{pv_str}"
}

///|
fn format_uci_final(res : @core.SearchResult) -> Array[String] {
  match res.best_action {
    None => ["bestmove 0000"]
    Some(_) => [format_uci_info(res), "bestmove \{res.best_notation}"]
  }
}

///|
fn UciSession::parse_go_limits(
  self : UciSession,
  tokens : Array[String],
  allow_unbounded_infinite : Bool,
) -> (Int32, Int32, Int32, Bool) {
  let mut depth = self.default_depth
  let mut max_nodes = 500000
  let mut sims = self.mcts_sims
  let mut explicit_depth = false
  let mut explicit_nodes = false
  let mut is_infinite = false
  let mut movetime = -1
  let mut wtime = -1
  let mut btime = -1
  let mut winc = 0
  let mut binc = 0
  let mut movestogo = 25
  let mut i = 1
  while i < tokens.length() {
    let tok = tokens[i]
    if tok == "infinite" {
      is_infinite = true
      i += 1
    } else if tok == "depth" && i + 1 < tokens.length() {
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
  if is_infinite && !explicit_depth {
    if allow_unbounded_infinite {
      depth = 20
      if !explicit_nodes {
        max_nodes = 0
      }
    }
  } else if explicit_nodes && !explicit_depth {
    depth = 20
  } else if !explicit_depth && !explicit_nodes {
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
      if allow_unbounded_infinite {
        // Worker host enforces real wall-clock deadline via SharedArrayBuffer stop_probe
        depth = 12
        max_nodes = 1500000
      } else {
        let (td, tn) = time_budget_to_search_limits(budget_ms)
        depth = td
        max_nodes = tn
      }
    }
  }
  (depth, max_nodes, sims, is_infinite)
}

///|
fn UciSession::run_non_ab(
  self : UciSession,
  sims : Int32,
) -> @core.SearchResult {
  if self.engine_mode == "mcts" {
    @mcts.search_interruptible(
      self.game,
      self.stop_probe,
      config=@mcts.MctsConfig::new(simulations=sims),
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
}

///|
fn UciSession::handle_go(
  self : UciSession,
  tokens : Array[String],
) -> Array[String] {
  self.active_search = None
  let (depth, max_nodes, sims, _) = self.parse_go_limits(
    tokens,
    self.has_stop_probe,
  )
  let last_streamed_nodes = Ref(-1)
  let on_depth = fn(partial : @core.SearchResult) {
    if self.has_info_sink {
      last_streamed_nodes.val = partial.stats.nodes
      (self.info_sink)(format_uci_info(partial))
    }
  }
  let res = if self.engine_mode == "alphabeta" {
    if depth == self.ab_engine.config.max_depth &&
      max_nodes == self.ab_engine.config.max_nodes {
      self.ab_engine.search_interruptible(self.game, self.stop_probe, on_depth~)
    } else {
      let eng = @alphabeta.AlphaBetaEngine::new(
        config=@alphabeta.AlphaBetaConfig::new(
          max_depth=depth,
          max_nodes~,
          tt_size_pow2=self.tt_pow2,
          top_k=1,
        ),
      )
      eng.search_interruptible(self.game, self.stop_probe, on_depth~)
    }
  } else {
    self.run_non_ab(sims)
  }
  if self.has_info_sink && res.stats.nodes == last_streamed_nodes.val {
    match res.best_action {
      None => ["bestmove 0000"]
      Some(_) => ["bestmove \{res.best_notation}"]
    }
  } else {
    format_uci_final(res)
  }
}

///|
/// Stops any active incremental search and immediately returns `[info, bestmove]`.
pub fn UciSession::stop_search(self : UciSession) -> Array[String] {
  match self.active_search {
    Some(inc) => {
      let res = inc.stop()
      self.active_search = None
      format_uci_final(res)
    }
    None => []
  }
}

///|
/// Starts an interruptible search for `go ...` (including `go infinite`), returning
/// `([], false)` while Alpha-Beta searches incrementally, or immediately for fast engines.
pub fn UciSession::begin_line(
  self : UciSession,
  line : String,
) -> (Array[String], Bool) {
  let tokens = split_ws(line)
  if tokens.length() == 0 {
    return ([], false)
  }
  match tokens[0] {
    "go" =>
      if self.engine_mode == "alphabeta" {
        let (depth, max_nodes, _, _) = self.parse_go_limits(tokens, true)
        let cfg = @alphabeta.AlphaBetaConfig::new(
          max_depth=depth,
          max_nodes~,
          top_k=1,
        )
        let eng = if depth == self.ab_engine.config.max_depth &&
          max_nodes == self.ab_engine.config.max_nodes {
          self.ab_engine
        } else {
          @alphabeta.AlphaBetaEngine::new(config=cfg)
        }
        let inc = eng.start_incremental(self.game, stop_probe=self.stop_probe)
        if inc.is_done() {
          (format_uci_final(inc.current_result()), false)
        } else {
          self.active_search = Some(inc)
          ([], false)
        }
      } else {
        let (_, _, sims, _) = self.parse_go_limits(tokens, true)
        (format_uci_final(self.run_non_ab(sims)), false)
      }
    _ => self.handle_line(line)
  }
}

///|
/// Advances an active incremental search by one iterative-deepening depth.
/// Returns `(lines, is_done)` where `lines` includes live `info` and, upon completion, `bestmove`.
pub fn UciSession::step_search(self : UciSession) -> (Array[String], Bool) {
  match self.active_search {
    None => ([], true)
    Some(inc) => {
      let prev_depth = inc.completed_depth
      let done = inc.step_depth()
      let res = inc.current_result()
      if done {
        self.active_search = None
        (format_uci_final(res), true)
      } else if inc.completed_depth > prev_depth {
        ([format_uci_info(res)], false)
      } else {
        ([], false)
      }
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
          "option name Hash type spin default \{self.hash_mb} min 1 max 64",
          "option name Clear Hash type button",
          "uciok",
        ],
        false,
      )
    "isready" => (["readyok"], false)
    "ucinewgame" => {
      self.active_search = None
      self.game = @chess.ChessGame::startpos()
      self.ab_engine.clear_tt()
      ([], false)
    }
    "position" => {
      self.active_search = None
      (self.handle_position(tokens), false)
    }
    "setoption" => (self.handle_setoption(tokens), false)
    "go" => (self.handle_go(tokens), false)
    "stop" => (self.stop_search(), false)
    "ponderhit" => ([], false)
    "d" => ([self.game.render(), "Fen: \{self.game.to_fen()}"], false)
    "quit" => {
      self.active_search = None
      ([], true)
    }
    _ => (["info string unknown command: \{tokens[0]}"], false)
  }
}
