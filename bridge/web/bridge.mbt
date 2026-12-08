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
        let search_k = if apply_move && variety_seed.val != 0UL && k < 3 {
          3
        } else {
          k
        }
        let eng = web_ab.val.with_config(
          @alphabeta.AlphaBetaConfig::new(
            max_depth=flagship_depth,
            max_nodes=350000,
            use_quiescence=true,
            max_qdepth=6,
            tt_size_pow2=16,
            top_k=search_k,
          ),
        )
        let margin = if name == "hydrogen" {
          22
        } else if name == "neon" {
          15
        } else {
          10
        }
        let r = apply_near_equal_variety(
          sess.current(),
          eng.search(sess.current()),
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
          if is_flagship {
            "MoonBit \{name} PVS+LMR"
          } else {
            "MoonBit Alpha-Beta PVS+LMR"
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
        let xq_d = if flagship_depth > 4 { 4 } else { flagship_depth }
        let search_k = if apply_move && variety_seed.val != 0UL && k < 3 {
          3
        } else {
          k
        }
        let eng = web_ab.val.with_config(
          @alphabeta.AlphaBetaConfig::new(
            max_depth=xq_d,
            max_nodes=300000,
            use_quiescence=true,
            max_qdepth=6,
            tt_size_pow2=16,
            top_k=search_k,
          ),
        )
        let margin = if name == "hydrogen" {
          20
        } else if name == "neon" {
          14
        } else {
          10
        }
        let r = apply_near_equal_variety(
          sess.current(),
          eng.search(sess.current()),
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
          if is_flagship {
            "MoonBit \{name} 象棋 PVS+LMR"
          } else {
            "MoonBit Alpha-Beta PVS+LMR"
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
        let vcf_d = if name == "hydrogen" { 12 } else { 10 }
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
        let gm_d = if flagship_depth > 3 { 3 } else { flagship_depth }
        let search_k = if apply_move && variety_seed.val != 0UL && k < 3 {
          3
        } else {
          k
        }
        let eng = web_ab.val.with_config(
          @alphabeta.AlphaBetaConfig::new(
            max_depth=gm_d,
            max_nodes=200000,
            use_quiescence=true,
            max_qdepth=4,
            tt_size_pow2=16,
            top_k=search_k,
          ),
        )
        let r = apply_near_equal_variety(cur, eng.search(cur), 15, apply_move)
        if apply_move {
          match r.best_action {
            Some(act) => ignore(sess.play_action(act))
            None => ()
          }
        }
        (r, if is_flagship { "MoonBit \{name} 五子棋 PVS" } else { "" })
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
