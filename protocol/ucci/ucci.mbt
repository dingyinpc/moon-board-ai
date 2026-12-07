///|
/// Stateful Universal Chinese Chess Interface (UCCI 3.0 full command set) session for `XiangqiGame`.
/// Supports synchronous `handle_line`, cooperative `set_stop_probe` / `set_info_sink`
/// for worker-backed async `stop` / `ponderhit`, root-level `banmoves` & `searchmoves`,
/// `probe` -> `pophash`, and pure step-by-step `begin_line` / `step_search`.
pub struct UcciSession {
  mut game : @xiangqi.XiangqiGame
  mut ab_engine : @alphabeta.AlphaBetaEngine
  mut default_depth : Int32
  mut hash_mb : Int32
  mut tt_pow2 : Int32
  mut use_millisec : Bool
  mut ponder_enabled : Bool
  mut debug_mode : Bool
  mut engine_mode : String // "alphabeta" | "mcts" | "greedy" | "random"
  mut mcts_sims : Int32
  mut banned_moves : Array[String]
  mut active_draw_offer : Bool
  mut stop_probe : () -> Bool
  mut has_stop_probe : Bool
  mut info_sink : (String) -> Unit
  mut has_info_sink : Bool
  mut active_search : @alphabeta.IncrementalSearch[@xiangqi.XiangqiGame]?
  mut active_is_ponder : Bool
  mut ponder_target_depth : Int32
  mut ponder_target_nodes : Int32
}

///|
priv struct UcciGoParams {
  depth : Int32
  max_nodes : Int32
  sims : Int32
  draw_offered : Bool
  is_ponder : Bool
  ponder_depth : Int32
  ponder_nodes : Int32
  root_filter : Array[@core.Action]?
}

///|
fn xq_hash_mb_to_pow2(mb : Int32) -> Int32 {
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
    hash_mb: 2,
    tt_pow2: 15,
    use_millisec: true,
    ponder_enabled: false,
    debug_mode: false,
    engine_mode: "alphabeta",
    mcts_sims: if mcts_sims < 10 {
      10
    } else {
      mcts_sims
    },
    banned_moves: [],
    active_draw_offer: false,
    stop_probe: fn() { false },
    has_stop_probe: false,
    info_sink: fn(_) { () },
    has_info_sink: false,
    active_search: None,
    active_is_ponder: false,
    ponder_target_depth: d,
    ponder_target_nodes: 400000,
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
fn is_ucci_go_keyword(tok : String) -> Bool {
  tok == "searchmoves" ||
  tok == "ponder" ||
  tok == "draw" ||
  tok == "depth" ||
  tok == "nodes" ||
  tok == "time" ||
  tok == "opptime" ||
  tok == "increment" ||
  tok == "oppincrement" ||
  tok == "movestogo" ||
  tok == "movetime" ||
  tok == "infinite" ||
  tok == "simulations"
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
fn UcciSession::rebuild_ab_engine(self : UcciSession) -> Unit {
  self.ab_engine = @alphabeta.AlphaBetaEngine::new(
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=self.default_depth,
      tt_size_pow2=self.tt_pow2,
      top_k=1,
    ),
  )
}

///|
fn parse_xiangqi_position(
  tokens : Array[String],
) -> Result[@xiangqi.XiangqiGame, String] {
  if tokens.length() < 2 {
    return Err("invalid position command")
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
      Err(err) => return Err("bad fen: \{err}")
    }
  } else {
    return Err("expected startpos or fen")
  }
  if idx < tokens.length() && tokens[idx] == "moves" {
    idx += 1
    while idx < tokens.length() {
      let mv_str = tokens[idx]
      match base_game.parse_move(mv_str) {
        Some(act) => base_game = base_game.apply_move(act)
        None => return Err("illegal move in position: \{mv_str}")
      }
      idx += 1
    }
  }
  Ok(base_game)
}

///|
fn UcciSession::handle_position(
  self : UcciSession,
  tokens : Array[String],
) -> Array[String] {
  match parse_xiangqi_position(tokens) {
    Ok(g) => {
      self.game = g
      self.banned_moves = []
      []
    }
    Err(err) => ["info string \{err}"]
  }
}

///|
/// UCCI 3.0 `probe [startpos | fen <fen>] [moves ...]` -> `pophash ...`.
fn UcciSession::handle_probe(
  self : UcciSession,
  tokens : Array[String],
) -> Array[String] {
  let target = if tokens.length() < 2 {
    self.game
  } else {
    match parse_xiangqi_position(tokens) {
      Ok(g) => g
      Err(err) => return ["info string \{err}"]
    }
  }
  match self.ab_engine.probe_tt(target.position_hash()) {
    None => ["pophash"]
    Some(entry) => {
      let bound_tag = match entry.bound {
        @tt.Bound::Exact => "exact"
        @tt.Bound::Lower => "lowerbound"
        @tt.Bound::Upper => "upperbound"
      }
      if entry.best_action.is_valid() {
        let mv_str = target.format_move(entry.best_action)
        [
          "pophash bestmove \{mv_str} \{bound_tag} \{entry.score} depth \{entry.depth}",
        ]
      } else {
        ["pophash \{bound_tag} \{entry.score} depth \{entry.depth}"]
      }
    }
  }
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
          self.rebuild_ab_engine()
        }
      None => return ["info string invalid depth value"]
    }
  } else if opt_name == "hashsize" || opt_name == "hash" {
    match parse_nonneg_int(opt_val) {
      Some(mb) =>
        if mb >= 1 && mb <= 64 {
          self.hash_mb = mb
          self.tt_pow2 = xq_hash_mb_to_pow2(mb)
          self.rebuild_ab_engine()
        }
      None => return ["info string invalid hashsize value"]
    }
  } else if opt_name == "usemillisec" {
    if opt_val == "true" {
      self.use_millisec = true
    } else if opt_val == "false" {
      self.use_millisec = false
    }
  } else if opt_name == "ponder" {
    if opt_val == "true" {
      self.ponder_enabled = true
    } else if opt_val == "false" {
      self.ponder_enabled = false
    }
  } else if opt_name == "debug" {
    if opt_val == "true" || opt_val == "on" {
      self.debug_mode = true
    } else if opt_val == "false" || opt_val == "off" {
      self.debug_mode = false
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
/// Builds the effective root move filter combining optional `searchmoves` (whitelist)
/// and active UCCI `banmoves` (blacklist) BEFORE search starts.
fn UcciSession::build_root_filter(
  self : UcciSession,
  searchmoves : Array[@core.Action]?,
) -> Array[@core.Action]? {
  match searchmoves {
    None =>
      if self.banned_moves.length() == 0 {
        None
      } else {
        let allowed : Array[@core.Action] = []
        for mv in self.game.legal_moves() {
          if !is_banned(self.banned_moves, self.game.format_move(mv)) {
            allowed.push(mv)
          }
        }
        Some(allowed)
      }
    Some(wanted) => {
      let allowed : Array[@core.Action] = []
      for mv in wanted {
        if !is_banned(self.banned_moves, self.game.format_move(mv)) {
          allowed.push(mv)
        }
      }
      Some(allowed)
    }
  }
}

///|
fn UcciSession::format_info(
  _self : UcciSession,
  res : @core.SearchResult,
) -> String? {
  match res.best_action {
    None => None
    Some(_) => {
      let score_str = match @core.mate_in_moves(res.score) {
        Some(m) => "mate \{m}"
        None => "\{res.score}"
      }
      let pv_str = join_strings(res.pv_notations, " ")
      Some(
        "info depth \{res.stats.completed_depth} score \{score_str} nodes \{res.stats.nodes} pv \{pv_str}",
      )
    }
  }
}

///|
fn UcciSession::format_bestmove_line(
  self : UcciSession,
  res : @core.SearchResult,
  draw_offered : Bool,
) -> String {
  match res.best_action {
    None => "nobestmove"
    Some(_) => {
      let buf = StringBuilder()
      buf.write_string("bestmove \{res.best_notation}")
      if self.ponder_enabled && res.pv_notations.length() >= 2 {
        buf.write_string(" ponder \{res.pv_notations[1]}")
      }
      if draw_offered && res.score <= 0 {
        buf.write_string(" draw")
      }
      buf.to_string()
    }
  }
}

///|
fn UcciSession::format_final(
  self : UcciSession,
  res : @core.SearchResult,
  draw_offered : Bool,
) -> Array[String] {
  match self.format_info(res) {
    None => ["nobestmove"]
    Some(info) => [info, self.format_bestmove_line(res, draw_offered)]
  }
}

///|
fn UcciSession::parse_go_params(
  self : UcciSession,
  tokens : Array[String],
  allow_unbounded_infinite : Bool,
) -> UcciGoParams {
  let mut depth = self.default_depth
  let mut max_nodes = 400000
  let mut sims = self.mcts_sims
  let mut explicit_depth = false
  let mut explicit_nodes = false
  let mut is_infinite = false
  let mut is_ponder = false
  let mut draw_offered = false
  let mut time_raw = -1
  let mut movetime = -1
  let mut inc_raw = 0
  let mut movestogo = 25
  let mut has_searchmoves = false
  let search_actions : Array[@core.Action] = []
  let mut i = 1
  while i < tokens.length() {
    let tok = tokens[i]
    if tok == "infinite" {
      is_infinite = true
      i += 1
    } else if tok == "ponder" {
      is_ponder = true
      i += 1
    } else if tok == "draw" {
      draw_offered = true
      i += 1
    } else if tok == "searchmoves" {
      has_searchmoves = true
      i += 1
      while i < tokens.length() && !is_ucci_go_keyword(tokens[i]) {
        match self.game.parse_move(tokens[i]) {
          Some(act) => search_actions.push(act)
          None => ()
        }
        i += 1
      }
    } else if tok == "depth" && i + 1 < tokens.length() {
      if tokens[i + 1] == "infinite" {
        is_infinite = true
      } else {
        match parse_nonneg_int(tokens[i + 1]) {
          Some(d) =>
            if d >= 1 {
              depth = d
              explicit_depth = true
            }
          None => ()
        }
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
        Some(v) => time_raw = v
        None => ()
      }
      i += 2
    } else if (tok == "increment" || tok == "oppincrement" || tok == "opptime") &&
      i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(v) => if tok == "increment" { inc_raw = v }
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
  let unit = if self.use_millisec { 1 } else { 1000 }
  let time_ms = if time_raw >= 0 { time_raw * unit } else { -1 }
  let inc_ms = inc_raw * unit
  let clock_budget = if movetime >= 0 {
    movetime * unit
  } else if time_ms >= 0 {
    time_ms / movestogo + inc_ms / 2
  } else {
    -1
  }
  let mut ponder_depth = self.default_depth
  let mut ponder_nodes = 180000
  if explicit_depth {
    ponder_depth = depth
    ponder_nodes = max_nodes
  } else if clock_budget >= 0 {
    let (td, tn) = ucci_time_to_limits(clock_budget)
    ponder_depth = td
    ponder_nodes = tn
  }
  if (is_infinite || is_ponder) && !explicit_depth {
    if allow_unbounded_infinite {
      depth = 16
      if !explicit_nodes {
        max_nodes = 0
      }
    }
  } else if explicit_nodes && !explicit_depth {
    depth = 16
  } else if !explicit_depth && !explicit_nodes && clock_budget >= 0 {
    if allow_unbounded_infinite {
      depth = 10
      max_nodes = 1200000
    } else {
      let (td, tn) = ucci_time_to_limits(clock_budget)
      depth = td
      max_nodes = tn
    }
  }
  let search_opt = if has_searchmoves { Some(search_actions) } else { None }
  let root_filter = self.build_root_filter(search_opt)
  {
    depth,
    max_nodes,
    sims,
    draw_offered,
    is_ponder,
    ponder_depth,
    ponder_nodes,
    root_filter,
  }
}

///|
fn UcciSession::run_non_ab(
  self : UcciSession,
  sims : Int32,
  root_moves_filter : Array[@core.Action]?,
) -> @core.SearchResult {
  if self.engine_mode == "mcts" {
    @mcts.search_interruptible(
      self.game,
      self.stop_probe,
      config=@mcts.MctsConfig::new(simulations=sims, top_k=1),
      root_moves_filter~,
    )
  } else if self.engine_mode == "greedy" {
    @baselines.search_greedy(
      self.game,
      config=@baselines.GreedyConfig::new(top_k=1),
      root_moves_filter~,
    )
  } else {
    @baselines.search_random(self.game, root_moves_filter~)
  }
}

///|
fn UcciSession::select_ab_engine(
  self : UcciSession,
  params : UcciGoParams,
) -> @alphabeta.AlphaBetaEngine {
  self.ab_engine.with_config(
    @alphabeta.AlphaBetaConfig::new(
      max_depth=params.depth,
      max_nodes=params.max_nodes,
      tt_size_pow2=self.tt_pow2,
      top_k=1,
    ),
  )
}

///|
fn UcciSession::handle_go(
  self : UcciSession,
  tokens : Array[String],
) -> Array[String] {
  self.active_search = None
  let params = self.parse_go_params(tokens, self.has_stop_probe)
  self.active_draw_offer = params.draw_offered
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
    let eng = self.select_ab_engine(params)
    eng.search_interruptible(
      self.game,
      self.stop_probe,
      on_depth~,
      root_moves_filter=params.root_filter,
    )
  } else {
    self.run_non_ab(params.sims, params.root_filter)
  }
  if self.has_info_sink && res.stats.nodes == last_streamed_nodes.val {
    [self.format_bestmove_line(res, params.draw_offered)]
  } else {
    self.format_final(res, params.draw_offered)
  }
}

///|
/// Stops any active incremental UCCI search and immediately returns `[info, bestmove]`.
pub fn UcciSession::stop_search(self : UcciSession) -> Array[String] {
  match self.active_search {
    Some(inc) => {
      let res = inc.stop()
      self.active_search = None
      let draw_flag = self.active_draw_offer
      self.active_draw_offer = false
      self.format_final(res, draw_flag)
    }
    None => []
  }
}

///|
/// Starts an interruptible UCCI search for `go ...` (including `go infinite`, `go ponder`,
/// `banmoves`, and `searchmoves`), returning `([], false)` while Alpha-Beta searches incrementally.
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
        let params = self.parse_go_params(tokens, true)
        self.active_draw_offer = params.draw_offered
        let eng = self.select_ab_engine(params)
        let inc = eng.start_incremental(
          self.game,
          stop_probe=self.stop_probe,
          root_moves_filter=params.root_filter,
        )
        if inc.is_done() {
          self.active_draw_offer = false
          self.active_is_ponder = false
          (self.format_final(inc.current_result(), params.draw_offered), false)
        } else {
          self.active_search = Some(inc)
          self.active_is_ponder = params.is_ponder
          self.ponder_target_depth = params.ponder_depth
          self.ponder_target_nodes = params.ponder_nodes
          ([], false)
        }
      } else {
        let params = self.parse_go_params(tokens, true)
        (
          self.format_final(
            self.run_non_ab(params.sims, params.root_filter),
            params.draw_offered,
          ),
          false,
        )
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
        let draw_flag = self.active_draw_offer
        self.active_draw_offer = false
        (self.format_final(res, draw_flag), true)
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
  let dbg_prefix : Array[String] = if self.debug_mode &&
    tokens[0] != "debug" &&
    tokens[0] != "quit" {
    ["info string debug: \{line}"]
  } else {
    []
  }
  let (reply, should_quit) = match tokens[0] {
    "ucci" =>
      (
        [
          "id name moon-board-ai-xiangqi 0.1.0",
          "id copyright MIT License (c) 2026 dingyinpc",
          "id author dingyinpc",
          "option depth type spin min 1 max 10 default \{self.default_depth}",
          "option engine type combo var alphabeta var mcts var greedy var random default alphabeta",
          "option hashsize type spin min 1 max 64 default \{self.hash_mb}",
          "option clearhash type button",
          "option usemillisec type check default \{self.use_millisec}",
          "option ponder type check default \{self.ponder_enabled}",
          "option newgame type button",
          "ucciok",
        ],
        false,
      )
    "debug" => {
      if tokens.length() >= 2 {
        let mode = tokens[1].to_lower()
        if mode == "on" || mode == "true" {
          self.debug_mode = true
        } else if mode == "off" || mode == "false" {
          self.debug_mode = false
        }
      }
      ([], false)
    }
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
    "probe" => (self.handle_probe(tokens), false)
    "setoption" => (self.handle_setoption(tokens), false)
    "go" => (self.handle_go(tokens), false)
    "stop" => {
      self.active_is_ponder = false
      (self.stop_search(), false)
    }
    "ponderhit" => {
      if tokens.length() >= 2 && tokens[1].to_lower() == "draw" {
        self.active_draw_offer = true
      }
      match self.active_search {
        Some(inc) =>
          if self.active_is_ponder {
            self.active_is_ponder = false
            inc.update_limits(
              self.ponder_target_depth,
              self.ponder_target_nodes,
            )
            if inc.is_done() {
              let res = inc.current_result()
              let draw_flag = self.active_draw_offer
              self.active_search = None
              self.active_draw_offer = false
              (self.format_final(res, draw_flag), false)
            } else {
              ([], false)
            }
          } else {
            ([], false)
          }
        None => ([], false)
      }
    }
    "d" => ([self.game.render(), "Fen: \{self.game.to_fen()}"], false)
    "quit" => {
      self.active_search = None
      (["bye"], true)
    }
    _ => (["info string unknown command: \{tokens[0]}"], false)
  }
  if dbg_prefix.length() > 0 {
    for l in reply {
      dbg_prefix.push(l)
    }
    (dbg_prefix, should_quit)
  } else {
    (reply, should_quit)
  }
}
