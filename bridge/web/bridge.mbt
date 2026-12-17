///|
priv enum ActiveSession {
  Chess(@sdk.GameSession[@chess.ChessGame])
  Xiangqi(@sdk.GameSession[@xiangqi.XiangqiGame])
  Gomoku(@sdk.GameSession[@gomoku.GomokuGame])
}

///|
let active : Ref[ActiveSession] = Ref(
  ActiveSession::Chess(@sdk.GameSession::new(@chess.ChessGame::startpos())),
)

///|
let active_from_custom_fen : Ref[Bool] = Ref(false)

///|
/// Variety seed (`0` = deterministic for tests; non-zero = fresh per-game variation
/// across opening book lines & zero-blunder near-equal Top-K moves).
let variety_seed : Ref[UInt64] = Ref(0UL)

///|
let variety_rng : Ref[@core.Rng] = Ref(@core.Rng::new(0x9E3779B97F4A7C15UL))

///|
/// Configures opening & near-equal move variety (`seed == 0` forces deterministic mode).
#export_name("set_variety_seed")
pub fn set_variety_seed(seed : Int32) -> Unit {
  if seed == 0 {
    variety_seed.val = 0UL
  } else {
    let s = seed.to_uint64() ^ 0xA5A55A5A13579BDFUL
    variety_seed.val = if s == 0UL { 1UL } else { s }
    variety_rng.val = @core.Rng::new(variety_seed.val)
  }
}

///|
fn next_book_seed(ply : Int32) -> UInt64 {
  if variety_seed.val == 0UL {
    ply.to_uint64()
  } else {
    variety_rng.val.next_u64()
  }
}

///|
/// Zero-blunder variety selection: when `variety_seed != 0` and multiple Top-K moves
/// evaluate within `margin_cp` of the #1 best move (and no forced mate/blunder),
/// picks freshly among those near-equal candidates so games never feel robotic.
fn[G : @core.BoardGame] apply_near_equal_variety(
  game : G,
  res : @core.SearchResult,
  margin_cp : Int32,
  allow_variety : Bool,
) -> @core.SearchResult {
  if !allow_variety || variety_seed.val == 0UL || res.top_moves.length() <= 1 {
    return res
  }
  let best_sc = res.top_moves[0].score
  if best_sc >= 8000 || best_sc <= -8000 {
    return res
  }
  let near : Array[@core.ScoredMove] = []
  for m in res.top_moves {
    if best_sc - m.score <= margin_cp {
      near.push(m)
    }
  }
  if near.length() <= 1 {
    return res
  }
  let pick_idx = (variety_rng.val.next_u64() % near.length().to_uint64()).to_int()
  if pick_idx == 0 {
    return res
  }
  let chosen = near[pick_idx]
  let pv_actions = if chosen.pv.length() > 0 {
    chosen.pv
  } else {
    [chosen.action]
  }
  let pv_notations : Array[String] = []
  let mut cur = game
  for act in pv_actions {
    pv_notations.push(@core.BoardGame::format_move(cur, act))
    cur = @core.BoardGame::apply_move(cur, act)
  }
  {
    best_action: Some(chosen.action),
    best_notation: chosen.notation,
    score: chosen.score,
    pv: pv_actions,
    pv_notations,
    top_moves: res.top_moves,
    stats: res.stats,
  }
}

///|
/// Classic Gomoku early opening replies (diagonal & direct adjacent around occupied stones)
/// so early play varies naturally like authentic Gomoku openings instead of repeating one move.
fn gomoku_opening_variety(
  g : @gomoku.GomokuGame,
  ply : Int32,
) -> (@core.Action, String, String)? {
  if variety_seed.val == 0UL || ply > 2 {
    return None
  }
  let s = g.board_size()
  let c = s / 2
  if ply == 0 {
    let act = @core.Action::new(c * s + c)
    return Some((act, g.format_move(act), "天元开局"))
  }
  let candidates : Array[(Int32, Int32, String)] = []
  for r in 0..<s {
    for col in 0..<s {
      if g.cell_at(r, col) != 0 {
        let offsets : Array[(Int32, Int32, String)] = [
          (-1, -1, "斜指开局（花月/浦月型）"),
          (-1, 1, "斜指开局（斜月/峡月型）"),
          (1, -1, "斜指开局（恒星/水月型）"),
          (1, 1, "斜指开局（明星/岚月型）"),
          (-1, 0, "直指开局（寒星/溪月型）"),
          (0, 1, "直指开局（疏星/残月型）"),
          (1, 0, "直指开局（长星/瑞星型）"),
          (0, -1, "直指开局（银月/游星型）"),
        ]
        for off in offsets {
          let nr = r + off.0
          let nc = col + off.1
          if nr >= 1 &&
            nr < s - 1 &&
            nc >= 1 &&
            nc < s - 1 &&
            g.cell_at(nr, nc) == 0 {
            candidates.push((nr, nc, off.2))
          }
        }
      }
    }
  }
  if candidates.length() == 0 {
    return None
  }
  let pick = (variety_rng.val.next_u64() % candidates.length().to_uint64()).to_int()
  let chosen = candidates[pick]
  let act = @core.Action::new(chosen.0 * s + chosen.1)
  Some((act, g.format_move(act), chosen.2))
}

///|
let web_ab : Ref[@alphabeta.AlphaBetaEngine] = Ref(
  @alphabeta.AlphaBetaEngine::new(
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=4,
      max_nodes=350000,
      tt_size_pow2=16,
      top_k=3,
    ),
  ),
)

///|
/// Dedicated transposition tables so `Gemini 4 Neon` and `Gemini 4 Hydrogen`
/// never share search cache when playing head-to-head.
let neon_ab : Ref[@alphabeta.AlphaBetaEngine] = Ref(
  @alphabeta.AlphaBetaEngine::new(
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=4,
      max_nodes=350000,
      tt_size_pow2=16,
      top_k=3,
    ),
  ),
)

///|
let hydrogen_ab : Ref[@alphabeta.AlphaBetaEngine] = Ref(
  @alphabeta.AlphaBetaEngine::new(
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=2,
      max_nodes=60000,
      tt_size_pow2=15,
      top_k=4,
    ),
  ),
)

///|
/// Neutral referee engine dedicated strictly to live win-rate bar calibration
/// so the eval bar never ping-pongs when asymmetric engines (e.g. Neon d=4 vs Hydrogen d=2,
/// MCTS, opening books, or Python bots) alternate turns.
let eval_ref_ab : Ref[@alphabeta.AlphaBetaEngine] = Ref(
  @alphabeta.AlphaBetaEngine::new(
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=3,
      max_nodes=35000,
      use_quiescence=true,
      max_qdepth=5,
      tt_size_pow2=15,
      top_k=1,
    ),
  ),
)

///|
/// Calibrated logistic win probability for `First` side in `[1, 99]` using game-specific
/// evaluation scales (Chess: Lichess/Stockfish WDL `k=0.00368208`; Xiangqi: `1/380`; Gomoku: `1/1400`).
fn logistic_win_pct(first_score : Int32, scale_k : Double) -> Int32 {
  let z = first_score.to_double() * scale_k
  let clamped_z = if z > 10.0 { 10.0 } else if z < -10.0 { -10.0 } else { z }
  let prob = 100.0 / (1.0 + @math.exp(-clamped_z))
  let pct = (prob + 0.5).to_int()
  if pct < 1 {
    1
  } else if pct > 99 {
    99
  } else {
    pct
  }
}

///|
fn is_reverse_move_notation(a : String, b : String) -> Bool {
  a.length() >= 4 &&
  b.length() >= 4 &&
  a[0] == b[2] &&
  a[1] == b[3] &&
  a[2] == b[0] &&
  a[3] == b[1]
}

///|
/// Heavy anti-repetition & anti-shuffling penalty (in centipawns) for Web Arena play.
/// Strongly discourages repeating prior board hashes, immediate draw outcomes,
/// 2-ply ping-pong backtracking (`g1f3 -> f3g1`), and sterile repeated piece shuffles.
fn[G : @core.BoardGame] move_repetition_penalty(
  sess : @sdk.GameSession[G],
  act : @core.Action,
  notation : String,
) -> Int32 {
  let child = @core.BoardGame::apply_move(sess.current(), act)
  let mut penalty : Int32 = 0
  if @core.BoardGame::outcome(child) is Draw {
    penalty += 950
  }
  let target_hash = @core.BoardGame::position_hash(child)
  let mut hash_hits : Int32 = 0
  for st in sess.states {
    if @core.BoardGame::position_hash(st) == target_hash {
      hash_hits += 1
    }
  }
  if hash_hits >= 2 {
    penalty += 900
  } else if hash_hits == 1 {
    penalty += 480
  }
  let hist = sess.history()
  let hlen = hist.length()
  if hlen >= 2 {
    if is_reverse_move_notation(notation, hist[hlen - 2].notation) {
      penalty += 320
    }
  }
  if hlen >= 4 {
    if hist[hlen - 4].notation == notation {
      penalty += 380
    }
  }
  let mut step = 2
  while step <= 12 && hlen >= step {
    if hist[hlen - step].notation == notation {
      penalty += 180
    }
    step += 2
  }
  penalty
}

///|
fn[G : @core.BoardGame] rebuild_result_for_choice(
  game : G,
  res : @core.SearchResult,
  chosen : @core.ScoredMove,
) -> @core.SearchResult {
  let pv_actions = if chosen.pv.length() > 0 {
    chosen.pv
  } else {
    [chosen.action]
  }
  let pv_notations : Array[String] = []
  let mut cur = game
  for act in pv_actions {
    pv_notations.push(@core.BoardGame::format_move(cur, act))
    cur = @core.BoardGame::apply_move(cur, act)
  }
  {
    best_action: Some(chosen.action),
    best_notation: chosen.notation,
    score: chosen.score,
    pv: pv_actions,
    pv_notations,
    top_moves: res.top_moves,
    stats: res.stats,
  }
}

///|
/// Two-stage heavy anti-repetition search for Web Arena AI vs AI and Human vs AI play:
/// 1) Reranks Top-K candidates with heavy penalties on state repeats, draws & ping-pong shuffles
///    (while preserving forced checkmates `score >= 8000` untouched).
/// 2) If even the best Top-K move still repeats/shuffles and we are not getting crushed,
///    runs a targeted `root_moves_filter` search strictly over constructive non-repeating moves.
fn[G : @core.EvaluatableGame] search_with_heavy_anti_rep(
  sess : @sdk.GameSession[G],
  eng : @alphabeta.AlphaBetaEngine,
  margin_cp : Int32,
  apply_move : Bool,
) -> (@core.SearchResult, Bool) {
  let cur = sess.current()
  let raw = eng.search(cur)
  if !apply_move || raw.top_moves.length() == 0 {
    return (raw, false)
  }
  let top0_score = raw.top_moves[0].score
  if top0_score >= 8000 {
    return (raw, false)
  }
  let mut best_idx = 0
  let mut best_adj : Int32 = -2000000000
  let mut best_pen : Int32 = 0
  let adjusted : Array[(Int32, Int32, Int32)] = []
  for i in 0..<raw.top_moves.length() {
    let m = raw.top_moves[i]
    let pen = if m.score >= 8000 {
      0
    } else {
      move_repetition_penalty(sess, m.action, m.notation)
    }
    let adj = m.score - pen
    adjusted.push((i, adj, pen))
    if adj > best_adj {
      best_adj = adj
      best_idx = i
      best_pen = pen
    }
  }
  // Stage 2: if all Top-K moves want to repeat/backtrack and we are not losing decisively,
  // explicitly search constructive non-repeating root moves to break the deadlock!
  if best_pen > 0 && top0_score > -400 {
    let legal = @core.BoardGame::legal_moves(cur)
    let constructive : Array[@core.Action] = []
    for act in legal {
      let mv_str = @core.BoardGame::format_move(cur, act)
      if move_repetition_penalty(sess, act, mv_str) == 0 {
        constructive.push(act)
      }
    }
    if constructive.length() > 0 && constructive.length() < legal.length() {
      let c_res = eng.search_interruptible(
        cur,
        fn() { false },
        root_moves_filter=Some(constructive),
      )
      if c_res.best_action is Some(_) &&
        c_res.score > -7000 &&
        c_res.score >= top0_score - 350 {
        return (c_res, true)
      }
    }
  }
  // Apply optional near-equal variety only among equally clean (non-penalized) moves
  if variety_seed.val != 0UL && margin_cp > 0 && best_adj > -8000 {
    let near : Array[Int32] = []
    for item in adjusted {
      if best_adj - item.1 <= margin_cp && item.2 == best_pen {
        near.push(item.0)
      }
    }
    if near.length() > 1 {
      let pick = (variety_rng.val.next_u64() % near.length().to_uint64()).to_int()
      best_idx = near[pick]
    }
  }
  let chosen = raw.top_moves[best_idx]
  if best_idx == 0 {
    (raw, false)
  } else {
    (rebuild_result_for_choice(cur, raw, chosen), best_pen == 0)
  }
}

///|
fn json_escape(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    if ch == '"' {
      buf.write_string("\\\"")
    } else if ch == '\\' {
      buf.write_string("\\\\")
    } else if ch == '\n' {
      buf.write_string("\\n")
    } else if ch == '\r' {
      buf.write_string("\\r")
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn json_str_array(items : Array[String]) -> String {
  let buf = StringBuilder()
  buf.write_string("[")
  for i in 0..<items.length() {
    if i > 0 {
      buf.write_string(",")
    }
    buf.write_string("\"\{json_escape(items[i])}\"")
  }
  buf.write_string("]")
  buf.to_string()
}

///|
fn side_str(side : @core.Side) -> String {
  match side {
    First => "First"
    Second => "Second"
  }
}

///|
fn outcome_str(out : @core.GameOutcome) -> String {
  match out {
    Ongoing => "Ongoing"
    Win(First) => "WinFirst"
    Win(Second) => "WinSecond"
    Draw => "Draw"
  }
}

///|
fn build_engine(
  engine_name : String,
  param : Int32,
  top_k : Int32,
) -> @baselines.EngineKind {
  let k = if top_k < 1 { 1 } else if top_k > 8 { 8 } else { top_k }
  let name = engine_name.trim().to_owned().to_lower()
  if name == "beginner" {
    @sdk.Difficulty::Beginner.to_engine(top_k=k)
  } else if name == "intermediate" {
    @sdk.Difficulty::Intermediate.to_engine(top_k=k)
  } else if name == "hard" {
    @sdk.Difficulty::Hard.to_engine(top_k=k)
  } else if name == "master" {
    @sdk.Difficulty::Master.to_engine(top_k=k)
  } else if name == "mcts" {
    let sims = if param < 20 { 20 } else if param > 1500 { 1500 } else { param }
    @baselines.EngineKind::Mcts(
      @mcts.MctsConfig::new(simulations=sims, max_rollout_steps=60, top_k=k),
    )
  } else if name == "greedy" {
    let noise = if param < 0 { 0 } else { param }
    @baselines.EngineKind::Greedy(
      @baselines.GreedyConfig::new(noise_cp=noise, top_k=k),
    )
  } else if name == "random" {
    let seed = if param <= 0 { 42UL } else { param.to_uint64() }
    @baselines.EngineKind::Random(@baselines.RandomConfig::new(seed~))
  } else {
    let depth = if param < 1 { 2 } else if param > 5 { 5 } else { param }
    @baselines.EngineKind::AlphaBeta(
      @alphabeta.AlphaBetaConfig::new(
        max_depth=depth,
        max_nodes=350000,
        use_quiescence=true,
        max_qdepth=6,
        top_k=k,
      ),
    )
  }
}

///|
fn chess_cells(g : @chess.ChessGame) -> Array[String] {
  let out : Array[String] = Array(capacity=64)
  let p = g.position()
  // Visual order: rank 7 (row 0 = rank 8) down to rank 0 (row 7 = rank 1)
  for r in 0..<8 {
    let rank = 7 - r
    for file in 0..<8 {
      let sq = @moonchess.Square::make(file, rank)
      match p.piece_at(sq) {
        Some(piece) => out.push(piece.fen_char().to_string())
        None => out.push("")
      }
    }
  }
  out
}

///|
fn xiangqi_piece_code(p : @xq.Piece) -> String {
  let ch = match p.kind {
    King => "k"
    Advisor => "a"
    Elephant => "b"
    Horse => "n"
    Rook => "r"
    Cannon => "c"
    Pawn => "p"
  }
  match p.side {
    Red => ch.to_upper()
    Black => ch
  }
}

///|
fn xiangqi_cells(g : @xiangqi.XiangqiGame) -> Array[String] {
  let out : Array[String] = Array(capacity=90)
  let b = g.board()
  // Visual order: rank 9 (row 0 = Black back rank) down to rank 0 (row 9 = Red back rank)
  for r in 0..<10 {
    let rank = 9 - r
    for file in 0..<9 {
      match b.squares[rank * 9 + file] {
        Some(piece) => out.push(xiangqi_piece_code(piece))
        None => out.push("")
      }
    }
  }
  out
}

///|
fn gomoku_cells(g : @gomoku.GomokuGame) -> Array[String] {
  let s = g.board_size()
  let out : Array[String] = Array(capacity=s * s)
  for r in 0..<s {
    for c in 0..<s {
      let v = g.cell_at(r, c)
      out.push(if v == 1 { "X" } else if v == 2 { "O" } else { "" })
    }
  }
  out
}

///|
fn serialize_state() -> String {
  match active.val {
    Chess(sess) => {
      let g = sess.current()
      let hist : Array[String] = []
      for rec in sess.history() {
        hist.push(rec.notation)
      }
      "{\"game\":\"chess\",\"rows\":8,\"cols\":8,\"turn\":\"\{side_str(sess.side_to_move())}\",\"outcome\":\"\{outcome_str(sess.outcome())}\",\"in_check\":\{g.in_check()},\"fen\":\"\{json_escape(g.to_fen())}\",\"ply\":\{sess.ply_count()},\"can_undo\":\{sess.can_undo()},\"can_redo\":\{sess.can_redo()},\"cells\":\{json_str_array(chess_cells(g))},\"legal_moves\":\{json_str_array(sess.legal_notations())},\"history\":\{json_str_array(hist)}}"
    }
    Xiangqi(sess) => {
      let g = sess.current()
      let hist : Array[String] = []
      let mut replay = sess.states[0]
      for rec in sess.history() {
        let cn = replay.format_move_chinese(rec.action)
        hist.push("\{cn} (\{rec.notation})")
        replay = replay.apply_move(rec.action)
      }
      "{\"game\":\"xiangqi\",\"rows\":10,\"cols\":9,\"turn\":\"\{side_str(sess.side_to_move())}\",\"outcome\":\"\{outcome_str(sess.outcome())}\",\"in_check\":\{g.in_check()},\"fen\":\"\{json_escape(g.to_fen())}\",\"ply\":\{sess.ply_count()},\"can_undo\":\{sess.can_undo()},\"can_redo\":\{sess.can_redo()},\"cells\":\{json_str_array(xiangqi_cells(g))},\"legal_moves\":\{json_str_array(sess.legal_notations())},\"history\":\{json_str_array(hist)}}"
    }
    Gomoku(sess) => {
      let g = sess.current()
      let s = g.board_size()
      let hist : Array[String] = []
      for rec in sess.history() {
        hist.push(rec.notation)
      }
      "{\"game\":\"gomoku\",\"rows\":\{s},\"cols\":\{s},\"turn\":\"\{side_str(sess.side_to_move())}\",\"outcome\":\"\{outcome_str(sess.outcome())}\",\"in_check\":false,\"fen\":\"\",\"ply\":\{sess.ply_count()},\"can_undo\":\{sess.can_undo()},\"can_redo\":\{sess.can_redo()},\"cells\":\{json_str_array(gomoku_cells(g))},\"legal_moves\":\{json_str_array(sess.legal_notations())},\"history\":\{json_str_array(hist)}}"
    }
  }
}

///|
fn serialize_search_response(
  res : @core.SearchResult,
  note~ : String = "",
) -> String {
  let mate_json = match @core.mate_in_moves(res.score) {
    Some(m) => "\{m}"
    None => "null"
  }
  let top_buf = StringBuilder()
  top_buf.write_string("[")
  for i in 0..<res.top_moves.length() {
    if i > 0 {
      top_buf.write_string(",")
    }
    let m = res.top_moves[i]
    let wr_pct = (m.win_rate * 100.0).to_int()
    top_buf.write_string(
      "{\"notation\":\"\{json_escape(m.notation)}\",\"score\":\{m.score},\"visits\":\{m.visits},\"win_rate_pct\":\{wr_pct}}",
    )
  }
  top_buf.write_string("]")
  "{\"best_notation\":\"\{json_escape(res.best_notation)}\",\"score\":\{res.score},\"mate_in\":\{mate_json},\"note\":\"\{json_escape(note)}\",\"pv\":\{json_str_array(res.pv_notations)},\"top_moves\":\{top_buf.to_string()},\"stats\":{\"nodes\":\{res.stats.nodes},\"qnodes\":\{res.stats.qnodes},\"tt_hits\":\{res.stats.tt_hits},\"tt_cutoffs\":\{res.stats.tt_cutoffs},\"completed_depth\":\{res.stats.completed_depth},\"simulations\":\{res.stats.simulations}},\"state\":\{serialize_state()}}"
}

///|
/// Creates a new interactive session (`"chess"`, `"xiangqi"`, `"gomoku"`, or `"gomoku9"`),
/// optionally initialized from a FEN / XiangqiFEN string.
#export_name("create_game")
pub fn create_game(kind : String, fen : String) -> String {
  let k = kind.trim().to_owned().to_lower()
  let clean_fen = fen.trim().to_owned()
  web_ab.val.clear_tt()
  neon_ab.val.clear_tt()
  hydrogen_ab.val.clear_tt()
  eval_ref_ab.val.clear_tt()
  active_from_custom_fen.val = clean_fen.length() > 0
  if k == "chess" {
    if clean_fen.length() > 0 {
      match @chess.ChessGame::from_fen(clean_fen) {
        Ok(g) => active.val = ActiveSession::Chess(@sdk.GameSession::new(g))
        Err(e) => return "{\"error\":\"Invalid Chess FEN: \{json_escape(e)}\"}"
      }
    } else {
      active.val = ActiveSession::Chess(
        @sdk.GameSession::new(@chess.ChessGame::startpos()),
      )
    }
  } else if k == "xiangqi" {
    if clean_fen.length() > 0 {
      match @xiangqi.XiangqiGame::from_fen(clean_fen) {
        Ok(g) => active.val = ActiveSession::Xiangqi(@sdk.GameSession::new(g))
        Err(e) =>
          return "{\"error\":\"Invalid Xiangqi FEN: \{json_escape(e)}\"}"
      }
    } else {
      active.val = ActiveSession::Xiangqi(
        @sdk.GameSession::new(@xiangqi.XiangqiGame::initial()),
      )
    }
  } else if k == "gomoku9" {
    active.val = ActiveSession::Gomoku(
      @sdk.GameSession::new(@gomoku.GomokuGame::new(size=9, candidate_radius=0)),
    )
  } else {
    active.val = ActiveSession::Gomoku(
      @sdk.GameSession::new(
        @gomoku.GomokuGame::new(size=15, candidate_radius=2),
      ),
    )
  }
  serialize_state()
}

///|
/// Returns the current board state JSON.
#export_name("get_state")
pub fn get_state() -> String {
  serialize_state()
}

///|
/// Renders the current board as clean ASCII text (used by zero-Python terminal Human-vs-MoonBit play).
#export_name("render_ascii")
pub fn render_ascii() -> String {
  match active.val {
    Chess(sess) => sess.current().render()
    Xiangqi(sess) => sess.current().render()
    Gomoku(sess) => sess.current().render()
  }
}

///|
/// Applies a player move in notation (`"e2e4"`, `"h2e2"`, `"炮二平五"`, `"h8"`).
#export_name("play_move")
pub fn play_move(notation : String) -> String {
  let res : Result[Unit, String] = match active.val {
    Chess(sess) =>
      match sess.play_notation(notation) {
        Ok(_) => Ok(())
        Err(_) => Err("Illegal Chess move: \{notation}")
      }
    Xiangqi(sess) =>
      match sess.play_notation(notation) {
        Ok(_) => Ok(())
        Err(_) => Err("Illegal Xiangqi move: \{notation}")
      }
    Gomoku(sess) =>
      match sess.play_notation(notation) {
        Ok(_) => Ok(())
        Err(_) => Err("Illegal Gomoku move: \{notation}")
      }
  }
  match res {
    Ok(_) => serialize_state()
    Err(e) => "{\"error\":\"\{json_escape(e)}\"}"
  }
}

///|
/// Undoes `steps` plies (1 for single ply, 2 for human+AI turn).
#export_name("undo_move")
pub fn undo_move(steps : Int32) -> String {
  let count = if steps <= 1 { 1 } else { 2 }
  match active.val {
    Chess(sess) =>
      if count == 2 {
        ignore(sess.undo_turn())
      } else {
        ignore(sess.undo())
      }
    Xiangqi(sess) =>
      if count == 2 {
        ignore(sess.undo_turn())
      } else {
        ignore(sess.undo())
      }
    Gomoku(sess) =>
      if count == 2 {
        ignore(sess.undo_turn())
      } else {
        ignore(sess.undo())
      }
  }
  serialize_state()
}

///|
/// Redoes one undone ply.
#export_name("redo_move")
pub fn redo_move() -> String {
  match active.val {
    Chess(sess) => ignore(sess.redo())
    Xiangqi(sess) => ignore(sess.redo())
    Gomoku(sess) => ignore(sess.redo())
  }
  serialize_state()
}

///|
fn make_instant_result(
  act : @core.Action,
  notation : String,
  score : Int32,
) -> @core.SearchResult {
  {
    best_action: Some(act),
    best_notation: notation,
    score,
    pv: [act],
    pv_notations: [notation],
    top_moves: [@core.ScoredMove::new(act, notation, score)],
    stats: {
      nodes: 1,
      qnodes: 0,
      tt_hits: 0,
      tt_cutoffs: 0,
      completed_depth: 1,
      simulations: 0,
    },
  }
}

///|
/// Computes an AI move or Top-K hint using native MoonBit engines:
/// `"neon"` / `"hydrogen"` (flagship PVS+LMR+History + Opening Books + Gomoku VCF),
/// `"alphabeta"`, `"mcts"`, `"greedy"`, `"random"`, or 4 SDK difficulty presets.
#export_name("compute_ai")
pub fn compute_ai(
  engine_name : String,
  param : Int32,
  top_k : Int32,
  apply_move : Bool,
) -> String {
  let name = engine_name.trim().to_owned().to_lower()
  let k = if top_k < 1 { 1 } else if top_k > 8 { 8 } else { top_k }
  let is_flagship = name == "neon" || name == "hydrogen"
  let flagship_depth = if param < 1 {
    if name == "hydrogen" {
      4
    } else {
      3
    }
  } else if param > 6 {
    6
  } else {
    param
  }
  let engine = build_engine(engine_name, param, k)
  let (res, note) : (@core.SearchResult, String) = match active.val {
    Chess(sess) => {
      if is_flagship && !active_from_custom_fen.val && sess.ply_count() <= 10 {
        let hist : Array[String] = []
        for rec in sess.history() {
          hist.push(rec.notation)
        }
        match
          sess
          .current()
          .opening_book_move(
            hist,
            style=name,
            seed=next_book_seed(hist.length()),
          ) {
          Some((act, uci, book_note)) => {
            let book_res = make_instant_result(act, uci, 15)
            if apply_move {
              ignore(sess.play_action(act))
            }
            return serialize_search_response(
              book_res,
              note="开局库：\{book_note}",
            )
          }
          None => ()
        }
      }
      if is_flagship || name == "alphabeta" {
        let base_eng = if name == "neon" {
          neon_ab.val
        } else if name == "hydrogen" {
          hydrogen_ab.val
        } else {
          web_ab.val
        }
        let ch_depth = if name == "neon" {
          let d = flagship_depth + 1
          if d < 3 {
            3
          } else if d > 4 {
            4
          } else {
            d
          }
        } else if name == "hydrogen" {
          let d = flagship_depth - 1
          if d < 2 {
            2
          } else if d > 3 {
            3
          } else {
            d
          }
        } else {
          flagship_depth
        }
        let ch_nodes = if name == "neon" {
          380000
        } else if name == "hydrogen" {
          65000
        } else {
          280000
        }
        let search_k = if apply_move { if k < 4 { 4 } else { k } } else { k }
        let eng = base_eng.with_config(
          @alphabeta.AlphaBetaConfig::new(
            max_depth=ch_depth,
            max_nodes=ch_nodes,
            use_quiescence=true,
            max_qdepth=if name == "hydrogen" { 4 } else { 6 },
            tt_size_pow2=16,
            top_k=search_k,
          ),
        )
        let margin = if name == "hydrogen" {
          35
        } else if name == "neon" {
          0
        } else {
          10
        }
        let (r, broke_rep) = search_with_heavy_anti_rep(
          sess, eng, margin, apply_move,
        )
        if apply_move {
          match r.best_action {
            Some(act) => ignore(sess.play_action(act))
            None => ()
          }
        }
        let rep_tag = if broke_rep { " · 强力破和" } else { "" }
        (
          r,
          if name == "neon" {
            "Gemini 4 Neon 旗舰 d=\{ch_depth}\{rep_tag}"
          } else if name == "hydrogen" {
            "Gemini 4 Hydrogen 速攻 d=\{ch_depth}\{rep_tag}"
          } else {
            "MoonBit Alpha-Beta PVS+LMR\{rep_tag}"
          },
        )
      } else if apply_move {
        match sess.ai_move(engine) {
          Ok((_, r)) => (r, "")
          Err(_) => (@core.SearchResult::empty(), "")
        }
      } else {
        (sess.hint(engine), "")
      }
    }
    Xiangqi(sess) => {
      if is_flagship && !active_from_custom_fen.val && sess.ply_count() <= 8 {
        let hist : Array[String] = []
        for rec in sess.history() {
          hist.push(rec.notation)
        }
        match
          sess
          .current()
          .opening_book_move(
            hist,
            style=name,
            seed=next_book_seed(hist.length()),
          ) {
          Some((act, iccs, book_note)) => {
            let book_res = make_instant_result(act, iccs, 15)
            if apply_move {
              ignore(sess.play_action(act))
            }
            return serialize_search_response(
              book_res,
              note="象棋开局库：\{book_note}",
            )
          }
          None => ()
        }
      }
      if is_flagship || name == "alphabeta" {
        let base_eng = if name == "neon" {
          neon_ab.val
        } else if name == "hydrogen" {
          hydrogen_ab.val
        } else {
          web_ab.val
        }
        let xq_d = if name == "neon" {
          let d = flagship_depth + 1
          if d < 3 {
            3
          } else if d > 4 {
            4
          } else {
            d
          }
        } else if name == "hydrogen" {
          let d = flagship_depth - 1
          if d < 2 {
            2
          } else if d > 3 {
            3
          } else {
            d
          }
        } else if flagship_depth > 4 {
          4
        } else {
          flagship_depth
        }
        let xq_nodes = if name == "neon" {
          150000
        } else if name == "hydrogen" {
          50000
        } else {
          140000
        }
        let search_k = if apply_move { if k < 4 { 4 } else { k } } else { k }
        let eng = base_eng.with_config(
          @alphabeta.AlphaBetaConfig::new(
            max_depth=xq_d,
            max_nodes=xq_nodes,
            use_quiescence=true,
            max_qdepth=if name == "hydrogen" { 4 } else { 6 },
            tt_size_pow2=16,
            top_k=search_k,
          ),
        )
        let margin = if name == "hydrogen" {
          35
        } else if name == "neon" {
          0
        } else {
          10
        }
        let (r, broke_rep) = search_with_heavy_anti_rep(
          sess, eng, margin, apply_move,
        )
        if apply_move {
          match r.best_action {
            Some(act) => ignore(sess.play_action(act))
            None => ()
          }
        }
        let rep_tag = if broke_rep { " · 强力破和" } else { "" }
        (
          r,
          if name == "neon" {
            "Gemini 4 Neon 象棋旗舰 d=\{xq_d}\{rep_tag}"
          } else if name == "hydrogen" {
            "Gemini 4 Hydrogen 象棋速攻 d=\{xq_d}\{rep_tag}"
          } else {
            "MoonBit Alpha-Beta PVS+LMR\{rep_tag}"
          },
        )
      } else if apply_move {
        match sess.ai_move(engine) {
          Ok((_, r)) => (r, "")
          Err(_) => (@core.SearchResult::empty(), "")
        }
      } else {
        (sess.hint(engine), "")
      }
    }
    Gomoku(sess) => {
      let cur = sess.current()
      let use_vcf = is_flagship ||
        (match engine {
          AlphaBeta(_) => true
          _ => false
        })
      if use_vcf {
        let vcf_d = if name == "neon" {
          12
        } else if name == "hydrogen" {
          4
        } else {
          10
        }
        match cur.find_tactical_move(vcf_depth=vcf_d) {
          Some((act, sc, reason)) => {
            let notation = cur.format_move(act)
            let vcf_res = make_instant_result(act, notation, sc)
            if apply_move {
              ignore(sess.play_action(act))
            }
            return serialize_search_response(
              vcf_res,
              note="MoonBit 战术/VCF：\{reason}",
            )
          }
          None => ()
        }
      }
      if is_flagship && apply_move && sess.ply_count() <= 2 {
        match gomoku_opening_variety(cur, sess.ply_count()) {
          Some((act, notation, open_note)) => {
            let open_res = make_instant_result(act, notation, 10)
            ignore(sess.play_action(act))
            return serialize_search_response(
              open_res,
              note="五子棋开局：\{open_note}",
            )
          }
          None => ()
        }
      }
      if is_flagship || name == "alphabeta" {
        let base_eng = if name == "neon" {
          neon_ab.val
        } else if name == "hydrogen" {
          hydrogen_ab.val
        } else {
          web_ab.val
        }
        let gm_d = if name == "neon" {
          3
        } else if name == "hydrogen" {
          2
        } else if flagship_depth > 3 {
          3
        } else {
          flagship_depth
        }
        let search_k = if apply_move && variety_seed.val != 0UL && k < 3 {
          3
        } else {
          k
        }
        let eng = base_eng.with_config(
          @alphabeta.AlphaBetaConfig::new(
            max_depth=gm_d,
            max_nodes=if name == "hydrogen" { 45000 } else { 200000 },
            use_quiescence=true,
            max_qdepth=4,
            tt_size_pow2=16,
            top_k=search_k,
          ),
        )
        let margin = if name == "hydrogen" {
          30
        } else if name == "neon" {
          0
        } else {
          12
        }
        let r = apply_near_equal_variety(
          cur,
          eng.search(cur),
          margin,
          apply_move,
        )
        if apply_move {
          match r.best_action {
            Some(act) => ignore(sess.play_action(act))
            None => ()
          }
        }
        (
          r,
          if name == "neon" {
            "Gemini 4 Neon 五子棋旗舰 d=\{gm_d}"
          } else if name == "hydrogen" {
            "Gemini 4 Hydrogen 五子棋速攻 d=\{gm_d}"
          } else {
            ""
          },
        )
      } else if apply_move {
        match sess.ai_move(engine) {
          Ok((_, r)) => (r, "")
          Err(_) => (@core.SearchResult::empty(), "")
        }
      } else {
        (sess.hint(engine), "")
      }
    }
  }
  serialize_search_response(res, note~)
}

///|
/// Returns a neutral, game-calibrated win-rate evaluation JSON for the current position
/// from `First` side's perspective (White / Red / Black), eliminating eval-bar ping-pong
/// across opening books, asymmetric AI depths, MCTS, and external Python scripts.
#export_name("evaluate_position")
pub fn evaluate_position() -> String {
  let (outcome, turn, is_start_zero) : (@core.GameOutcome, @core.Side, Bool) = match
    active.val {
    Chess(sess) =>
      (
        sess.outcome(),
        sess.side_to_move(),
        !active_from_custom_fen.val && sess.ply_count() == 0,
      )
    Xiangqi(sess) =>
      (
        sess.outcome(),
        sess.side_to_move(),
        !active_from_custom_fen.val && sess.ply_count() == 0,
      )
    Gomoku(sess) => (sess.outcome(), sess.side_to_move(), sess.ply_count() == 0)
  }
  match outcome {
    Win(First) =>
      return "{\"first_score\":10000,\"first_win_pct\":100,\"badge\":\"胜\",\"mate_in\":null,\"depth\":0}"
    Win(Second) =>
      return "{\"first_score\":-10000,\"first_win_pct\":0,\"badge\":\"胜\",\"mate_in\":null,\"depth\":0}"
    Draw =>
      return "{\"first_score\":0,\"first_win_pct\":50,\"badge\":\"和\",\"mate_in\":null,\"depth\":0}"
    Ongoing => ()
  }
  if is_start_zero {
    // Standard symmetric initial position: neutral 50/50 (avoids noisy depth-1 tempo bias)
    return "{\"first_score\":0,\"first_win_pct\":50,\"badge\":\"0\",\"mate_in\":null,\"depth\":0}"
  }
  let (side_score, mate_opt, completed_d, scale_k, forced_tag) : (
    Int32,
    Int32?,
    Int32,
    Double,
    String,
  ) = match active.val {
    Chess(sess) => {
      let eng = eval_ref_ab.val.with_config(
        @alphabeta.AlphaBetaConfig::new(
          max_depth=3,
          max_nodes=35000,
          use_quiescence=true,
          max_qdepth=5,
          tt_size_pow2=15,
          top_k=1,
        ),
      )
      let r = eng.search(sess.current())
      (
        r.score,
        @core.mate_in_moves(r.score),
        r.stats.completed_depth,
        0.00368208,
        "",
      )
    }
    Xiangqi(sess) => {
      let eng = eval_ref_ab.val.with_config(
        @alphabeta.AlphaBetaConfig::new(
          max_depth=3,
          max_nodes=30000,
          use_quiescence=true,
          max_qdepth=5,
          tt_size_pow2=15,
          top_k=1,
        ),
      )
      let r = eng.search(sess.current())
      (
        r.score,
        @core.mate_in_moves(r.score),
        r.stats.completed_depth,
        0.00263158,
        "",
      )
    }
    Gomoku(sess) => {
      let cur = sess.current()
      match cur.find_tactical_move(vcf_depth=8) {
        Some((_, sc, _)) if sc >= 15000 => (sc, None, 1, 0.00071429, "VCF")
        _ => {
          let eng = eval_ref_ab.val.with_config(
            @alphabeta.AlphaBetaConfig::new(
              max_depth=2,
              max_nodes=25000,
              use_quiescence=true,
              max_qdepth=3,
              tt_size_pow2=15,
              top_k=1,
            ),
          )
          let r = eng.search(cur)
          let tag = if r.score >= 15000 || r.score <= -15000 {
            "绝杀"
          } else {
            ""
          }
          (
            r.score,
            @core.mate_in_moves(r.score),
            r.stats.completed_depth,
            0.00071429,
            tag,
          )
        }
      }
    }
  }
  let first_score = match turn {
    First => side_score
    Second => -side_score
  }
  let (first_pct, badge, mate_json) : (Int32, String, String) = match mate_opt {
    Some(m) => {
      let first_wins = match turn {
        First => m > 0
        Second => m < 0
      }
      let abs_m = if m < 0 { -m } else { m }
      let signed_m = if first_wins { abs_m } else { -abs_m }
      (if first_wins { 99 } else { 1 }, "M\{abs_m}", "\{signed_m}")
    }
    None =>
      if forced_tag.length() > 0 {
        let first_wins = first_score >= 0
        (if first_wins { 99 } else { 1 }, forced_tag, "null")
      } else {
        let pct = logistic_win_pct(first_score, scale_k)
        let b = if first_score > 0 {
          "+\{first_score}"
        } else {
          "\{first_score}"
        }
        (pct, b, "null")
      }
  }
  "{\"first_score\":\{first_score},\"first_win_pct\":\{first_pct},\"badge\":\"\{json_escape(badge)}\",\"mate_in\":\{mate_json},\"depth\":\{completed_d}}"
}

///|
/// Runs a quick 4-algorithm round-robin Arena benchmark in the browser and returns JSON report.
#export_name("run_arena_quick")
pub fn run_arena_quick(game_kind : String, games_per_pair : Int32) -> String {
  let gpp = if games_per_pair < 1 {
    1
  } else if games_per_pair > 4 {
    4
  } else {
    games_per_pair
  }
  let competitors : Array[@arena.NamedEngine] = [
    @arena.NamedEngine::new(
      "AlphaBeta-d2",
      @baselines.EngineKind::AlphaBeta(
        @alphabeta.AlphaBetaConfig::new(max_depth=2, max_nodes=30000, top_k=1),
      ),
    ),
    @arena.NamedEngine::new(
      "MCTS-40",
      @baselines.EngineKind::Mcts(
        @mcts.MctsConfig::new(simulations=40, max_rollout_steps=20, seed=7UL),
      ),
    ),
    @arena.NamedEngine::new(
      "Greedy",
      @baselines.EngineKind::Greedy(@baselines.GreedyConfig::new(top_k=1)),
    ),
    @arena.NamedEngine::new(
      "Random",
      @baselines.EngineKind::Random(@baselines.RandomConfig::new(seed=11UL)),
    ),
  ]
  let cfg = @arena.ArenaConfig::new(
    games_per_pair=gpp,
    swap_sides=true,
    max_plies=40,
  )
  let k = game_kind.trim().to_owned().to_lower()
  if k == "chess" {
    @arena.run_round_robin(
      @chess.ChessGame::startpos(),
      competitors,
      config=cfg,
    ).to_json()
  } else if k == "xiangqi" {
    @arena.run_round_robin(
      @xiangqi.XiangqiGame::initial(),
      competitors,
      config=cfg,
    ).to_json()
  } else {
    @arena.run_round_robin(
      @gomoku.GomokuGame::new(size=9),
      competitors,
      config=cfg,
    ).to_json()
  }
}
