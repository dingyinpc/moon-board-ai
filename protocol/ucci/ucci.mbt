///|
/// Stateful Universal Chinese Chess Interface (UCCI 3.0 core) session for `XiangqiGame`.
/// Supports synchronous `handle_line`, cooperative `set_stop_probe` / `set_info_sink`
/// for worker-backed async `stop`, and pure step-by-step `begin_line` / `step_search`.
pub struct UcciSession {
  mut game : @xiangqi.XiangqiGame
  mut ab_engine : @alphabeta.AlphaBetaEngine
  mut default_depth : Int32
  mut engine_mode : String // "alphabeta" | "mcts" | "greedy" | "random"
  mut mcts_sims : Int32
  mut banned_moves : Array[String]
  mut stop_probe : () -> Bool
  mut has_stop_probe : Bool
  mut info_sink : (String) -> Unit
  mut has_info_sink : Bool
  mut active_search : @alphabeta.IncrementalSearch[@xiangqi.XiangqiGame]?
}

///|
pub fn UcciSession::new(
  default_depth~ : Int32 = 3,
  mcts_sims~ : Int32 = 200,
) -> UcciSession {
  let d = if default_depth < 1 { 1 } else { default_depth }
  {
    game: @xiangqi.XiangqiGame::initial(),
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
    banned_moves: [],
    stop_probe: fn() { false },
    has_stop_probe: false,
    info_sink: fn(_) { () },
    has_info_sink: false,
    active_search: None,
  }
}

///|
pub fn UcciSession::set_stop_probe(
  self : UcciSession,
  probe : () -> Bool,
) -> Unit {
  self.stop_probe = probe
  self.has_stop_probe = true
}

///|
pub fn UcciSession::set_info_sink(
  self : UcciSession,
  sink : (String) -> Unit,
) -> Unit {
  self.info_sink = sink
  self.has_info_sink = true
}

///|
pub fn UcciSession::is_searching(self : UcciSession) -> Bool {
  self.active_search is Some(_)
}

///|
pub fn UcciSession::current_fen(self : UcciSession) -> String {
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
fn ucci_time_to_limits(budget_ms : Int32) -> (Int32, Int32) {
  if budget_ms <= 250 {
    (2, 12000)
  } else if budget_ms <= 1000 {
    (3, 55000)
  } else {
    (3, 180000)
  }
}

///|
fn is_banned(banned : Array[String], mv : String) -> Bool {
  for b in banned {
    if b == mv {
      return true
    }
  }
  false
}

///|
fn UcciSession::handle_position(
  self : UcciSession,
  tokens : Array[String],
) -> Array[String] {
  if tokens.length() < 2 {
    return ["info string invalid position command"]
  }
  let mut idx = 1
  let mut base_game = @xiangqi.XiangqiGame::initial()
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
    match @xiangqi.XiangqiGame::from_fen(fen) {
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
  self.banned_moves = []
  []
}

///|
fn UcciSession::handle_setoption(
  self : UcciSession,
  tokens : Array[String],
) -> Array[String] {
  let (opt_name, opt_val) = if tokens.length() >= 5 &&
    tokens[1] == "name" &&
    tokens[3] == "value" {
    (tokens[2].to_lower(), tokens[4].to_lower())
  } else if tokens.length() >= 3 {
    (tokens[1].to_lower(), tokens[2].to_lower())
  } else if tokens.length() == 2 &&
    (tokens[1].to_lower() == "newgame" || tokens[1].to_lower() == "clearhash") {
    (tokens[1].to_lower(), "")
  } else {
    return []
  }
  if opt_name == "depth" {
    match parse_nonneg_int(opt_val) {
      Some(d) =>
        if d >= 1 && d <= 10 {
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
  } else if opt_name == "clearhash" {
    self.ab_engine.clear_tt()
  } else if opt_name == "newgame" {
    self.active_search = None
    self.game = @xiangqi.XiangqiGame::initial()
    self.ab_engine.clear_tt()
    self.banned_moves = []
  }
  []
}

///|
fn UcciSession::pick_unbanned(
  self : UcciSession,
  res : @core.SearchResult,
) -> (String, Int32, String)? {
  match res.best_action {
    None => None
    Some(_) => {
      let mut chosen_notation = res.best_notation
      let mut chosen_score = res.score
      let mut pv_str = join_strings(res.pv_notations, " ")
      if self.banned_moves.length() > 0 &&
        is_banned(self.banned_moves, chosen_notation) {
        let mut found = false
        for cand in res.top_moves {
          if !is_banned(self.banned_moves, cand.notation) {
            chosen_notation = cand.notation
            chosen_score = cand.score
            pv_str = cand.notation
            found = true
            break
          }
        }
        if !found {
          for mv in self.game.legal_moves() {
            let s = self.game.format_move(mv)
            if !is_banned(self.banned_moves, s) {
              chosen_notation = s
              pv_str = s
              found = true
              break
            }
          }
        }
        if !found {
          return None
        }
      }
      Some((chosen_notation, chosen_score, pv_str))
    }
  }
}

///|
fn UcciSession::format_info(
  self : UcciSession,
  res : @core.SearchResult,
) -> String? {
  match self.pick_unbanned(res) {
    None => None
    Some((_, chosen_score, pv_str)) => {
      let score_str = match @core.mate_in_moves(chosen_score) {
        Some(m) => "mate \{m}"
        None => "\{chosen_score}"
      }
      Some(
        "info depth \{res.stats.completed_depth} score \{score_str} nodes \{res.stats.nodes} pv \{pv_str}",
      )
    }
  }
}

///|
fn UcciSession::format_final(
  self : UcciSession,
  res : @core.SearchResult,
) -> Array[String] {
  match self.pick_unbanned(res) {
    None => ["nobestmove"]
    Some((chosen_notation, chosen_score, pv_str)) => {
      let score_str = match @core.mate_in_moves(chosen_score) {
        Some(m) => "mate \{m}"
        None => "\{chosen_score}"
      }
      let info = "info depth \{res.stats.completed_depth} score \{score_str} nodes \{res.stats.nodes} pv \{pv_str}"
      [info, "bestmove \{chosen_notation}"]
    }
  }
}

///|
fn UcciSession::parse_go_limits(
  self : UcciSession,
  tokens : Array[String],
  allow_unbounded_infinite : Bool,
) -> (Int32, Int32, Int32, Int32) {
  let mut depth = self.default_depth
  let mut max_nodes = 400000
  let mut sims = self.mcts_sims
  let mut explicit_depth = false
  let mut explicit_nodes = false
  let mut is_infinite = false
  let mut time_ms = -1
  let mut movetime = -1
  let mut inc_ms = 0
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
    } else if tok == "time" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(ms) => time_ms = ms
        None => ()
      }
      i += 2
    } else if (tok == "increment" || tok == "oppincrement" || tok == "opptime") &&
      i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(ms) => if tok == "increment" { inc_ms = ms }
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
      depth = 16
      if !explicit_nodes {
        max_nodes = 0
      }
    }
  } else if explicit_nodes && !explicit_depth {
    depth = 16
  } else if !explicit_depth && !explicit_nodes {
    let budget = if movetime >= 0 {
      movetime
    } else if time_ms >= 0 {
      time_ms / movestogo + inc_ms / 2
    } else {
      -1
    }
    if budget >= 0 {
      if allow_unbounded_infinite {
        // Worker host enforces real wall-clock deadline via SharedArrayBuffer stop_probe
        depth = 10
        max_nodes = 1200000
      } else {
        let (td, tn) = ucci_time_to_limits(budget)
        depth = td
        max_nodes = tn
      }
    }
  }
  let top_k = if self.banned_moves.length() > 0 {
    self.banned_moves.length() + 3
  } else {
    1
  }
  (depth, max_nodes, sims, top_k)
}

///|
fn UcciSession::run_non_ab(
  self : UcciSession,
  sims : Int32,
  top_k : Int32,
) -> @core.SearchResult {
  if self.engine_mode == "mcts" {
    @mcts.search_interruptible(
      self.game,
      self.stop_probe,
      config=@mcts.MctsConfig::new(simulations=sims, top_k~),
    )
  } else if self.engine_mode == "greedy" {
    @baselines.search_best(
      self.game,
      @baselines.EngineKind::Greedy(@baselines.GreedyConfig::new(top_k~)),
    )
  } else {
    @baselines.search_best(
      self.game,
      @baselines.EngineKind::Random(@baselines.RandomConfig::new()),
    )
  }
}

///|
fn UcciSession::handle_go(
  self : UcciSession,
  tokens : Array[String],
) -> Array[String] {
  self.active_search = None
  let (depth, max_nodes, sims, top_k) = self.parse_go_limits(
    tokens,
    self.has_stop_probe,
  )
  let last_streamed_nodes = Ref(-1)
  let on_depth = fn(partial : @core.SearchResult) {
    if self.has_info_sink {
      match self.format_info(partial) {
        Some(line) => {
          last_streamed_nodes.val = partial.stats.nodes
          (self.info_sink)(line)
        }
        None => ()
      }
    }
  }
  let res = if self.engine_mode == "alphabeta" {
    if top_k == 1 &&
      depth == self.ab_engine.config.max_depth &&
      max_nodes == self.ab_engine.config.max_nodes {
      self.ab_engine.search_interruptible(self.game, self.stop_probe, on_depth~)
    } else {
      let eng = @alphabeta.AlphaBetaEngine::new(
        config=@alphabeta.AlphaBetaConfig::new(
          max_depth=depth,
          max_nodes~,
          top_k~,
        ),
      )
      eng.search_interruptible(self.game, self.stop_probe, on_depth~)
    }
  } else {
    self.run_non_ab(sims, top_k)
  }
  if self.has_info_sink && res.stats.nodes == last_streamed_nodes.val {
    match self.pick_unbanned(res) {
      None => ["nobestmove"]
      Some((chosen_notation, _, _)) => ["bestmove \{chosen_notation}"]
    }
  } else {
    self.format_final(res)
  }
}

///|
/// Stops any active incremental UCCI search and immediately returns `[info, bestmove]`.
pub fn UcciSession::stop_search(self : UcciSession) -> Array[String] {
  match self.active_search {
    Some(inc) => {
      let res = inc.stop()
      self.active_search = None
      self.format_final(res)
    }
    None => []
  }
}

///|
/// Starts an interruptible UCCI search for `go ...` (including `go infinite`), returning
/// `([], false)` while Alpha-Beta searches incrementally, or immediately for fast engines.
pub fn UcciSession::begin_line(
  self : UcciSession,
  line : String,
) -> (Array[String], Bool) {
  let tokens = split_ws(line)
  if tokens.length() == 0 {
    return ([], false)
  }
  match tokens[0] {
    "go" =>
      if self.engine_mode == "alphabeta" {
        let (depth, max_nodes, _, top_k) = self.parse_go_limits(tokens, true)
        let eng = if top_k == 1 &&
          depth == self.ab_engine.config.max_depth &&
          max_nodes == self.ab_engine.config.max_nodes {
          self.ab_engine
        } else {
          @alphabeta.AlphaBetaEngine::new(
            config=@alphabeta.AlphaBetaConfig::new(
              max_depth=depth,
              max_nodes~,
              top_k~,
            ),
          )
        }
        let inc = eng.start_incremental(self.game, stop_probe=self.stop_probe)
        if inc.is_done() {
          (self.format_final(inc.current_result()), false)
        } else {
          self.active_search = Some(inc)
          ([], false)
        }
      } else {
        let (_, _, sims, top_k) = self.parse_go_limits(tokens, true)
        (self.format_final(self.run_non_ab(sims, top_k)), false)
      }
    _ => self.handle_line(line)
  }
}

///|
/// Advances an active incremental UCCI search by one iterative-deepening depth.
/// Returns `(lines, is_done)` where `lines` includes live `info` and, upon completion, `bestmove`.
pub fn UcciSession::step_search(self : UcciSession) -> (Array[String], Bool) {
  match self.active_search {
    None => ([], true)
    Some(inc) => {
      let prev_depth = inc.completed_depth
      let done = inc.step_depth()
      let res = inc.current_result()
      if done {
        self.active_search = None
        (self.format_final(res), true)
      } else if inc.completed_depth > prev_depth {
        match self.format_info(res) {
          Some(line) => ([line], false)
          None => ([], false)
        }
      } else {
        ([], false)
      }
    }
  }
}

///|
/// Processes a single UCCI command line and returns `(output_lines, should_quit)`.
pub fn UcciSession::handle_line(
  self : UcciSession,
  line : String,
) -> (Array[String], Bool) {
  let tokens = split_ws(line)
  if tokens.length() == 0 {
    return ([], false)
  }
  match tokens[0] {
    "ucci" =>
      (
        [
          "id name moon-board-ai-xiangqi 0.1.0",
          "id author dingyinpc",
          "option depth type spin min 1 max 10 default \{self.default_depth}",
          "option engine type combo var alphabeta var mcts var greedy var random default alphabeta",
          "option clearhash type button",
          "ucciok",
        ],
        false,
      )
    "isready" => (["readyok"], false)
    "uccinewgame" => {
      self.active_search = None
      self.game = @xiangqi.XiangqiGame::initial()
      self.ab_engine.clear_tt()
      self.banned_moves = []
      ([], false)
    }
    "position" => {
      self.active_search = None
      (self.handle_position(tokens), false)
    }
    "banmoves" => {
      let banned : Array[String] = []
      for i in 1..<tokens.length() {
        banned.push(tokens[i].to_lower())
      }
      self.banned_moves = banned
      ([], false)
    }
    "setoption" => (self.handle_setoption(tokens), false)
    "go" => (self.handle_go(tokens), false)
    "stop" => (self.stop_search(), false)
    "ponderhit" => ([], false)
    "d" => ([self.game.render(), "Fen: \{self.game.to_fen()}"], false)
    "quit" => {
      self.active_search = None
      (["bye"], true)
    }
    _ => (["info string unknown command: \{tokens[0]}"], false)
  }
}
