///|
priv enum RefereeState {
  Chess(@sdk.GameSession[@chess.ChessGame])
  Xiangqi(@sdk.GameSession[@xiangqi.XiangqiGame])
  Gomoku(@sdk.GameSession[@gomoku.GomokuGame])
}

///|
let uci_state : Ref[@uci.UciSession] = Ref(
  @uci.UciSession::new(default_depth=3),
)

///|
let ucci_state : Ref[@ucci.UcciSession] = Ref(
  @ucci.UcciSession::new(default_depth=3),
)

///|
let ref_state : Ref[RefereeState] = Ref(
  RefereeState::Chess(@sdk.GameSession::new(@chess.ChessGame::startpos())),
)

///|
let neon_ab : Ref[@alphabeta.AlphaBetaEngine] = Ref(
  @alphabeta.AlphaBetaEngine::new(
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=4,
      max_nodes=350000,
      tt_size_pow2=16,
      top_k=1,
      use_pvs=true,
      use_lmr=true,
      use_aspiration=true,
    ),
  ),
)

///|
let hydrogen_ab : Ref[@alphabeta.AlphaBetaEngine] = Ref(
  @alphabeta.AlphaBetaEngine::new(
    config=@alphabeta.AlphaBetaConfig::new(
      max_depth=4,
      max_nodes=400000,
      tt_size_pow2=16,
      top_k=1,
      use_pvs=true,
      use_lmr=true,
      use_aspiration=true,
    ),
  ),
)

///|
fn escape_json(s : String) -> String {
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
    buf.write_string("\"\{escape_json(items[i])}\"")
  }
  buf.write_string("]")
  buf.to_string()
}

///|
fn encode_reply(lines : Array[String], should_quit : Bool) -> String {
  "{\"lines\":\{json_str_array(lines)},\"quit\":\{should_quit}}"
}

///|
fn ref_side_str(side : @core.Side) -> String {
  match side {
    First => "First"
    Second => "Second"
  }
}

///|
fn ref_outcome_str(out : @core.GameOutcome) -> String {
  match out {
    Ongoing => "Ongoing"
    Win(First) => "WinFirst"
    Win(Second) => "WinSecond"
    Draw => "Draw"
  }
}

///|
fn serialize_referee_state(
  ok : Bool,
  err_msg : String,
  played : String,
) -> String {
  let (game_name, turn, outcome, fen, legal_moves, ply, board_ascii) = match
    ref_state.val {
    Chess(sess) => {
      let g = sess.current()
      (
        "chess",
        ref_side_str(sess.side_to_move()),
        ref_outcome_str(sess.outcome()),
        g.to_fen(),
        sess.legal_notations(),
        sess.ply_count(),
        g.render(),
      )
    }
    Xiangqi(sess) => {
      let g = sess.current()
      (
        "xiangqi",
        ref_side_str(sess.side_to_move()),
        ref_outcome_str(sess.outcome()),
        g.to_fen(),
        sess.legal_notations(),
        sess.ply_count(),
        g.render(),
      )
    }
    Gomoku(sess) => {
      let g = sess.current()
      (
        "gomoku",
        ref_side_str(sess.side_to_move()),
        ref_outcome_str(sess.outcome()),
        "",
        sess.legal_notations(),
        sess.ply_count(),
        g.render(),
      )
    }
  }
  "{\"ok\":\{ok},\"error\":\"\{escape_json(err_msg)}\",\"played\":\"\{escape_json(played)}\",\"game\":\"\{game_name}\",\"turn\":\"\{turn}\",\"outcome\":\"\{outcome}\",\"ply\":\{ply},\"fen\":\"\{escape_json(fen)}\",\"legal_moves\":\{json_str_array(legal_moves)},\"board\":\"\{escape_json(board_ascii)}\"}"
}

///|
/// Registers a cooperative stop probe checked inside search loops (used by worker threads).
#export_name("uci_set_stop_probe")
pub fn uci_set_stop_probe(probe : () -> Bool) -> Unit {
  uci_state.val.set_stop_probe(probe)
}

///|
/// Registers a live depth-progress info callback for streaming UCI `info` lines.
#export_name("uci_set_info_sink")
pub fn uci_set_info_sink(sink : (String) -> Unit) -> Unit {
  uci_state.val.set_info_sink(sink)
}

///|
/// Processes one UCI protocol line and returns JSON `{"lines":[...],"quit":bool}`.
#export_name("uci_handle_line")
pub fn uci_handle_line(line : String) -> String {
  let (lines, should_quit) = uci_state.val.handle_line(line)
  encode_reply(lines, should_quit)
}

///|
/// Registers a cooperative stop probe checked inside Xiangqi UCCI search loops.
#export_name("ucci_set_stop_probe")
pub fn ucci_set_stop_probe(probe : () -> Bool) -> Unit {
  ucci_state.val.set_stop_probe(probe)
}

///|
/// Registers a live depth-progress info callback for streaming UCCI `info` lines.
#export_name("ucci_set_info_sink")
pub fn ucci_set_info_sink(sink : (String) -> Unit) -> Unit {
  ucci_state.val.set_info_sink(sink)
}

///|
/// Processes one UCCI protocol line and returns JSON `{"lines":[...],"quit":bool}`.
#export_name("ucci_handle_line")
pub fn ucci_handle_line(line : String) -> String {
  let (lines, should_quit) = ucci_state.val.handle_line(line)
  encode_reply(lines, should_quit)
}

///|
/// Initializes a strict MoonBit rule referee session (`"chess"`, `"xiangqi"`, `"gomoku"`, or `"gomoku9"`).
#export_name("referee_new")
pub fn referee_new(kind : String, fen : String) -> String {
  let k = kind.trim().to_owned().to_lower()
  let clean_fen = fen.trim().to_owned()
  if k == "chess" {
    if clean_fen.length() > 0 {
      match @chess.ChessGame::from_fen(clean_fen) {
        Ok(g) => ref_state.val = RefereeState::Chess(@sdk.GameSession::new(g))
        Err(e) => return serialize_referee_state(false, e, "")
      }
    } else {
      ref_state.val = RefereeState::Chess(
        @sdk.GameSession::new(@chess.ChessGame::startpos()),
      )
    }
  } else if k == "xiangqi" {
    if clean_fen.length() > 0 {
      match @xiangqi.XiangqiGame::from_fen(clean_fen) {
        Ok(g) => ref_state.val = RefereeState::Xiangqi(@sdk.GameSession::new(g))
        Err(e) => return serialize_referee_state(false, e, "")
      }
    } else {
      ref_state.val = RefereeState::Xiangqi(
        @sdk.GameSession::new(@xiangqi.XiangqiGame::initial()),
      )
    }
  } else if k == "gomoku9" {
    ref_state.val = RefereeState::Gomoku(
      @sdk.GameSession::new(@gomoku.GomokuGame::new(size=9, candidate_radius=0)),
    )
  } else {
    ref_state.val = RefereeState::Gomoku(
      @sdk.GameSession::new(
        @gomoku.GomokuGame::new(size=15, candidate_radius=0),
      ),
    )
  }
  serialize_referee_state(true, "", "")
}

///|
/// Validates and applies a move in the active referee session, returning updated state & outcome.
#export_name("referee_step")
pub fn referee_step(notation : String) -> String {
  let res : Result[String, String] = match ref_state.val {
    Chess(sess) =>
      match sess.play_notation(notation) {
        Ok(rec) => Ok(rec.notation)
        Err(_) => Err("Illegal Chess move: \{notation}")
      }
    Xiangqi(sess) =>
      match sess.play_notation(notation) {
        Ok(rec) => Ok(rec.notation)
        Err(_) => Err("Illegal Xiangqi move: \{notation}")
      }
    Gomoku(sess) =>
      match sess.play_notation(notation) {
        Ok(rec) => Ok(rec.notation)
        Err(_) => Err("Illegal Gomoku move: \{notation}")
      }
  }
  match res {
    Ok(mv) => serialize_referee_state(true, "", mv)
    Err(err) => serialize_referee_state(false, err, "")
  }
}

///|
fn split_csv(csv : String) -> Array[String] {
  let out : Array[String] = []
  let cur = StringBuilder()
  let mut has_ch = false
  for ch in csv {
    if ch == ',' || ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
      if has_ch {
        out.push(cur.to_string())
        cur.reset()
        has_ch = false
      }
    } else {
      cur.write_char(ch)
      has_ch = true
    }
  }
  if has_ch {
    out.push(cur.to_string())
  }
  out
}

///|
fn join_pv(items : Array[String]) -> String {
  let buf = StringBuilder()
  for i in 0..<items.length() {
    if i > 0 {
      buf.write_string(" ")
    }
    buf.write_string(items[i])
  }
  buf.to_string()
}

///|
fn encode_engine_move(
  mv : String,
  score : Int32,
  depth : Int32,
  nodes : Int32,
  pv : String,
  thought : String,
) -> String {
  "{\"move\":\"\{escape_json(mv)}\",\"score\":\{score},\"depth\":\{depth},\"nodes\":\{nodes},\"pv\":\"\{escape_json(pv)}\",\"thought\":\"\{escape_json(thought)}\"}"
}

///|
fn select_profile_engine(
  profile : String,
  depth : Int32,
  max_nodes : Int32,
) -> @alphabeta.AlphaBetaEngine {
  let is_h = profile.trim().to_owned().to_lower() == "hydrogen"
  let base = if is_h { hydrogen_ab.val } else { neon_ab.val }
  let d = if depth < 1 { 3 } else if depth > 10 { 10 } else { depth }
  let n = if max_nodes <= 0 { 350000 } else { max_nodes }
  base.with_config(
    @alphabeta.AlphaBetaConfig::new(
      max_depth=d,
      max_nodes=n,
      tt_size_pow2=16,
      top_k=1,
      use_pvs=true,
      use_lmr=true,
      use_aspiration=true,
    ),
  )
}

///|
/// Clears persistent transposition tables for a named flagship profile (`"neon"` / `"hydrogen"`).
#export_name("engine_reset")
pub fn engine_reset(profile : String) -> Unit {
  let p = profile.trim().to_owned().to_lower()
  if p == "hydrogen" {
    hydrogen_ab.val.clear_tt()
  } else if p == "neon" {
    neon_ab.val.clear_tt()
  } else {
    neon_ab.val.clear_tt()
    hydrogen_ab.val.clear_tt()
  }
}

///|
/// Native MoonBit flagship Chess search (Opening Book + PVS + Aspiration + LMR + History + Bitboard Eval).
#export_name("engine_search_chess")
pub fn engine_search_chess(
  fen : String,
  history_csv : String,
  apply_history : Bool,
  profile : String,
  depth : Int32,
  max_nodes : Int32,
) -> String {
  let clean_fen = fen.trim().to_owned()
  let mut game = if clean_fen.length() > 0 {
    match @chess.ChessGame::from_fen(clean_fen) {
      Ok(g) => g
      Err(e) =>
        return encode_engine_move("", 0, 0, 0, "", "Invalid Chess FEN: \{e}")
    }
  } else {
    @chess.ChessGame::startpos()
  }
  let hist = split_csv(history_csv)
  if apply_history {
    for mv_s in hist {
      match game.parse_move(mv_s) {
        Some(act) => game = game.apply_move(act)
        None => ()
      }
    }
  }
  let tag = if profile.to_lower() == "hydrogen" {
    "MoonBit Hydrogen"
  } else {
    "MoonBit Neon"
  }
  if hist.length() <= 10 {
    match
      game.opening_book_move(
        hist,
        style=profile,
        seed=hist.length().to_uint64(),
      ) {
      Some((_, uci, note)) =>
        return encode_engine_move(
          uci,
          15,
          0,
          1,
          uci,
          "[\{tag} 开局库] \{note} -> \{uci}",
        )
      None => ()
    }
  }
  let eng = select_profile_engine(profile, depth, max_nodes)
  let res = eng.search(game)
  let pv = join_pv(res.pv_notations)
  let thought = "[\{tag} PVS+LMR] depth=\{res.stats.completed_depth} nodes=\{res.stats.nodes} score=\{res.score} pv=\{pv}"
  encode_engine_move(
    res.best_notation,
    res.score,
    res.stats.completed_depth,
    res.stats.nodes,
    pv,
    thought,
  )
}

///|
/// Native MoonBit flagship Xiangqi search (Opening Book + PVS + LMR + History + Strategic Eval).
#export_name("engine_search_xiangqi")
pub fn engine_search_xiangqi(
  fen : String,
  history_csv : String,
  apply_history : Bool,
  profile : String,
  depth : Int32,
  max_nodes : Int32,
) -> String {
  let clean_fen = fen.trim().to_owned()
  let mut game = if clean_fen.length() > 0 {
    match @xiangqi.XiangqiGame::from_fen(clean_fen) {
      Ok(g) => g
      Err(e) =>
        return encode_engine_move("", 0, 0, 0, "", "Invalid Xiangqi FEN: \{e}")
    }
  } else {
    @xiangqi.XiangqiGame::initial()
  }
  let hist = split_csv(history_csv)
  if apply_history {
    for mv_s in hist {
      match game.parse_move(mv_s) {
        Some(act) => game = game.apply_move(act)
        None => ()
      }
    }
  }
  let tag = if profile.to_lower() == "hydrogen" {
    "MoonBit Hydrogen"
  } else {
    "MoonBit Neon"
  }
  if hist.length() <= 8 {
    match
      game.opening_book_move(
        hist,
        style=profile,
        seed=hist.length().to_uint64(),
      ) {
      Some((_, iccs, note)) =>
        return encode_engine_move(
          iccs,
          15,
          0,
          1,
          iccs,
          "[\{tag} 象棋开局库] \{note} -> \{iccs}",
        )
      None => ()
    }
  }
  let eng = select_profile_engine(profile, depth, max_nodes)
  let res = eng.search(game)
  let pv = join_pv(res.pv_notations)
  let cn = match res.best_action {
    Some(act) => game.format_move_chinese(act)
    None => ""
  }
  let thought = "[\{tag} 象棋 PVS+LMR] \{cn} (\{res.best_notation}) depth=\{res.stats.completed_depth} nodes=\{res.stats.nodes} score=\{res.score}"
  encode_engine_move(
    res.best_notation,
    res.score,
    res.stats.completed_depth,
    res.stats.nodes,
    pv,
    thought,
  )
}

///|
/// Native MoonBit flagship Gomoku search (Instant Threat + VCF Solver + PVS + LMR + History).
#export_name("engine_search_gomoku")
pub fn engine_search_gomoku(
  size : Int32,
  cells_str : String,
  first_to_move : Bool,
  profile : String,
  depth : Int32,
  max_nodes : Int32,
) -> String {
  let turn : @core.Side = if first_to_move { First } else { Second }
  let game = @gomoku.GomokuGame::from_cells(size, cells_str, turn)
  let tag = if profile.to_lower() == "hydrogen" {
    "MoonBit Hydrogen"
  } else {
    "MoonBit Neon"
  }
  let vcf_d = if profile.to_lower() == "hydrogen" { 12 } else { 10 }
  match game.find_tactical_move(vcf_depth=vcf_d) {
    Some((act, sc, reason)) => {
      let mv = game.format_move(act)
      return encode_engine_move(
        mv,
        sc,
        1,
        1,
        mv,
        "[\{tag} 战术/VCF] \{reason} -> \{mv}",
      )
    }
    None => ()
  }
  let eng = select_profile_engine(profile, depth, max_nodes)
  let res = eng.search(game)
  let pv = join_pv(res.pv_notations)
  let thought = "[\{tag} 五子棋 PVS] depth=\{res.stats.completed_depth} nodes=\{res.stats.nodes} score=\{res.score} pv=\{pv}"
  encode_engine_move(
    res.best_notation,
    res.score,
    res.stats.completed_depth,
    res.stats.nodes,
    pv,
    thought,
  )
}
