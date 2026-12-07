///|
/// Stateful Universal Chess Interface (UCI, April 2006 full command set) session for `ChessGame`.
/// Supports synchronous `handle_line`, cooperative `set_stop_probe` / `set_info_sink`
/// for worker-backed async `stop` / `ponderhit`, and pure step-by-step `begin_line` / `step_search`.
pub struct UciSession {
  mut game : @chess.ChessGame
  mut ab_engine : @alphabeta.AlphaBetaEngine
  mut default_depth : Int32
  mut hash_mb : Int32
  mut tt_pow2 : Int32
  mut multi_pv : Int32
  mut ponder_enabled : Bool
  mut debug_mode : Bool
  mut engine_mode : String // "alphabeta" | "mcts" | "greedy" | "random"
  mut mcts_sims : Int32
  mut stop_probe : () -> Bool
  mut has_stop_probe : Bool
  mut info_sink : (String) -> Unit
  mut has_info_sink : Bool
  mut active_search : @alphabeta.IncrementalSearch[@chess.ChessGame]?
  mut active_is_ponder : Bool
  mut ponder_target_depth : Int32
  mut ponder_target_nodes : Int32
}

///|
priv struct UciGoParams {
  depth : Int32
  max_nodes : Int32
  sims : Int32
  mate_target : Int32
  is_ponder : Bool
  ponder_depth : Int32
  ponder_nodes : Int32
  root_filter : Array[@core.Action]?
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
    multi_pv: 1,
    ponder_enabled: false,
    debug_mode: false,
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
    active_is_ponder: false,
    ponder_target_depth: d,
    ponder_target_nodes: 500000,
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
fn is_uci_go_keyword(tok : String) -> Bool {
  tok == "searchmoves" ||
  tok == "ponder" ||
  tok == "wtime" ||
  tok == "btime" ||
  tok == "winc" ||
  tok == "binc" ||
  tok == "movestogo" ||
  tok == "depth" ||
  tok == "nodes" ||
  tok == "mate" ||
  tok == "movetime" ||
  tok == "infinite" ||
  tok == "simulations"
}

///|
/// Maps a per-move time budget in milliseconds to a safe `(depth, max_nodes)` pair
/// when running synchronously without an external wall-clock timer.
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
fn UciSession::rebuild_ab_engine(self : UciSession) -> Unit {
  self.ab_engine = @alphabeta.AlphaBetaEngine::new(
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=self.default_depth,
      tt_size_pow2=self.tt_pow2,
      top_k=self.multi_pv,
    ),
  )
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
          self.rebuild_ab_engine()
        }
      None => return ["info string invalid depth value"]
    }
  } else if opt_name == "hash" {
    match parse_nonneg_int(opt_val) {
      Some(mb) =>
        if mb >= 1 && mb <= 64 {
          self.hash_mb = mb
          self.tt_pow2 = hash_mb_to_pow2(mb)
          self.rebuild_ab_engine()
        }
      None => return ["info string invalid hash value"]
    }
  } else if opt_name == "multipv" {
    match parse_nonneg_int(opt_val) {
      Some(k) =>
        if k >= 1 && k <= 10 {
          self.multi_pv = k
          self.rebuild_ab_engine()
        }
      None => return ["info string invalid multipv value"]
    }
  } else if opt_name == "ponder" {
    if opt_val == "true" {
      self.ponder_enabled = true
    } else if opt_val == "false" {
      self.ponder_enabled = false
    } else {
      return ["info string invalid ponder value"]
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
fn format_uci_score(score : Int32) -> String {
  match @core.mate_in_moves(score) {
    Some(m) => "mate \{m}"
    None => "cp \{score}"
  }
}

///|
fn UciSession::format_info_lines(
  self : UciSession,
  res : @core.SearchResult,
) -> Array[String] {
  if self.multi_pv <= 1 || res.top_moves.length() <= 1 {
    let score_str = format_uci_score(res.score)
    let pv_str = join_strings(res.pv_notations, " ")
    return [
      "info depth \{res.stats.completed_depth} score \{score_str} nodes \{res.stats.nodes} pv \{pv_str}",
    ]
  }
  let out : Array[String] = []
  let count = if res.top_moves.length() < self.multi_pv {
    res.top_moves.length()
  } else {
    self.multi_pv
  }
  for idx in 0..<count {
    let cand = res.top_moves[idx]
    let pv_tokens : Array[String] = []
    let mut cur = self.game
    if cand.pv.length() > 0 {
      for mv in cand.pv {
        pv_tokens.push(cur.format_move(mv))
        cur = cur.apply_move(mv)
      }
    } else {
      pv_tokens.push(cand.notation)
    }
    let pv_str = join_strings(pv_tokens, " ")
    let score_str = format_uci_score(cand.score)
    out.push(
      "info depth \{res.stats.completed_depth} multipv \{idx + 1} score \{score_str} nodes \{res.stats.nodes} pv \{pv_str}",
    )
  }
  out
}

///|
fn UciSession::format_bestmove_line(
  self : UciSession,
  res : @core.SearchResult,
) -> String {
  match res.best_action {
    None => "bestmove 0000"
    Some(_) =>
      if self.ponder_enabled && res.pv_notations.length() >= 2 {
        "bestmove \{res.best_notation} ponder \{res.pv_notations[1]}"
      } else {
        "bestmove \{res.best_notation}"
      }
  }
}

///|
fn UciSession::format_final(
  self : UciSession,
  res : @core.SearchResult,
) -> Array[String] {
  match res.best_action {
    None => ["bestmove 0000"]
    Some(_) => {
      let out = self.format_info_lines(res)
      out.push(self.format_bestmove_line(res))
      out
    }
  }
}

///|
fn UciSession::parse_go_params(
  self : UciSession,
  tokens : Array[String],
  allow_unbounded_infinite : Bool,
) -> UciGoParams {
  let mut depth = self.default_depth
  let mut max_nodes = 500000
  let mut sims = self.mcts_sims
  let mut explicit_depth = false
  let mut explicit_nodes = false
  let mut is_infinite = false
  let mut is_ponder = false
  let mut mate_target = 0
  let mut movetime = -1
  let mut wtime = -1
  let mut btime = -1
  let mut winc = 0
  let mut binc = 0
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
    } else if tok == "searchmoves" {
      has_searchmoves = true
      i += 1
      while i < tokens.length() && !is_uci_go_keyword(tokens[i]) {
        match self.game.parse_move(tokens[i]) {
          Some(act) => search_actions.push(act)
          None => ()
        }
        i += 1
      }
    } else if tok == "mate" && i + 1 < tokens.length() {
      match parse_nonneg_int(tokens[i + 1]) {
        Some(m) => if m >= 1 { mate_target = m }
        None => ()
      }
      i += 2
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
  let mut ponder_depth = self.default_depth
  let mut ponder_nodes = 350000
  let clock_budget_ms = if movetime >= 0 {
    movetime
  } else if self.game.side_to_move() == @core.Side::First && wtime >= 0 {
    wtime / movestogo + winc / 2
  } else if self.game.side_to_move() == @core.Side::Second && btime >= 0 {
    btime / movestogo + binc / 2
  } else {
    -1
  }
  if explicit_depth {
    ponder_depth = depth
    ponder_nodes = max_nodes
  } else if clock_budget_ms >= 0 {
    let (td, tn) = time_budget_to_search_limits(clock_budget_ms)
    ponder_depth = td
    ponder_nodes = tn
  }
  if mate_target > 0 && !explicit_depth {
    let plies = mate_target * 2
    depth = if plies > 20 { 20 } else { plies }
    if !explicit_nodes {
      max_nodes = 1500000
    }
  } else if (is_infinite || is_ponder) && !explicit_depth {
    if allow_unbounded_infinite {
      depth = 20
      if !explicit_nodes {
        max_nodes = 0
      }
    }
  } else if explicit_nodes && !explicit_depth {
    depth = 20
  } else if !explicit_depth && !explicit_nodes && clock_budget_ms >= 0 {
    if allow_unbounded_infinite {
      depth = 12
      max_nodes = 1500000
    } else {
      let (td, tn) = time_budget_to_search_limits(clock_budget_ms)
      depth = td
      max_nodes = tn
    }
  }
  let root_filter = if has_searchmoves { Some(search_actions) } else { None }
  {
    depth,
    max_nodes,
    sims,
    mate_target,
    is_ponder,
    ponder_depth,
    ponder_nodes,
    root_filter,
  }
}

///|
fn UciSession::run_non_ab(
  self : UciSession,
  sims : Int32,
  root_moves_filter : Array[@core.Action]?,
) -> @core.SearchResult {
  if self.engine_mode == "mcts" {
    @mcts.search_interruptible(
      self.game,
      self.stop_probe,
      config=@mcts.MctsConfig::new(simulations=sims, top_k=self.multi_pv),
      root_moves_filter~,
    )
  } else if self.engine_mode == "greedy" {
    @baselines.search_greedy(
      self.game,
      config=@baselines.GreedyConfig::new(top_k=self.multi_pv),
      root_moves_filter~,
    )
  } else {
    @baselines.search_random(self.game, root_moves_filter~)
  }
}

///|
fn UciSession::select_ab_engine(
  self : UciSession,
  params : UciGoParams,
) -> @alphabeta.AlphaBetaEngine {
  self.ab_engine.with_config(
    @alphabeta.AlphaBetaConfig::new(
      max_depth=params.depth,
      max_nodes=params.max_nodes,
      tt_size_pow2=self.tt_pow2,
      top_k=self.multi_pv,
    ),
  )
}

///|
fn UciSession::handle_go(
  self : UciSession,
  tokens : Array[String],
) -> Array[String] {
  self.active_search = None
  let params = self.parse_go_params(tokens, self.has_stop_probe)
  let last_streamed_nodes = Ref(-1)
  let on_depth = fn(partial : @core.SearchResult) {
    if self.has_info_sink {
      last_streamed_nodes.val = partial.stats.nodes
      for line in self.format_info_lines(partial) {
        (self.info_sink)(line)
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
      mate_target=params.mate_target,
    )
  } else {
    self.run_non_ab(params.sims, params.root_filter)
  }
  if self.has_info_sink && res.stats.nodes == last_streamed_nodes.val {
    [self.format_bestmove_line(res)]
  } else {
    self.format_final(res)
  }
}

///|
/// Stops any active incremental search and immediately returns `[info..., bestmove]`.
pub fn UciSession::stop_search(self : UciSession) -> Array[String] {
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
/// Starts an interruptible search for `go ...` (including `go infinite`, `go ponder`,
/// and `go searchmoves ...`), returning `([], false)` while Alpha-Beta searches incrementally.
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
        let params = self.parse_go_params(tokens, true)
        let eng = self.select_ab_engine(params)
        let inc = eng.start_incremental(
          self.game,
          stop_probe=self.stop_probe,
          root_moves_filter=params.root_filter,
          mate_target=params.mate_target,
        )
        if inc.is_done() {
          self.active_is_ponder = false
          (self.format_final(inc.current_result()), false)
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
          self.format_final(self.run_non_ab(params.sims, params.root_filter)),
          false,
        )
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
        (self.format_final(res), true)
      } else if inc.completed_depth > prev_depth {
        (self.format_info_lines(res), false)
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
  let dbg_prefix : Array[String] = if self.debug_mode &&
    tokens[0] != "debug" &&
    tokens[0] != "quit" {
    ["info string debug: \{line}"]
  } else {
    []
  }
  let (reply, should_quit) = match tokens[0] {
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
          "option name MultiPV type spin default \{self.multi_pv} min 1 max 10",
          "option name Ponder type check default \{self.ponder_enabled}",
          "uciok",
        ],
        false,
      )
    "debug" => {
      if tokens.length() >= 2 {
        let mode = tokens[1].to_lower()
        if mode == "on" {
          self.debug_mode = true
        } else if mode == "off" {
          self.debug_mode = false
        }
      }
      ([], false)
    }
    "isready" => (["readyok"], false)
    "register" => (["registration checking", "registration ok"], false)
    "ucinewgame" => {
      self.active_search = None
      self.active_is_ponder = false
      self.game = @chess.ChessGame::startpos()
      self.ab_engine.clear_tt()
      ([], false)
    }
    "position" => {
      self.active_search = None
      self.active_is_ponder = false
      (self.handle_position(tokens), false)
    }
    "setoption" => (self.handle_setoption(tokens), false)
    "go" => (self.handle_go(tokens), false)
    "stop" => {
      self.active_is_ponder = false
      (self.stop_search(), false)
    }
    "ponderhit" =>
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
              self.active_search = None
              (self.format_final(res), false)
            } else {
              ([], false)
            }
          } else {
            ([], false)
          }
        None => ([], false)
      }
    "d" => ([self.game.render(), "Fen: \{self.game.to_fen()}"], false)
    "quit" => {
      self.active_search = None
      ([], true)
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
