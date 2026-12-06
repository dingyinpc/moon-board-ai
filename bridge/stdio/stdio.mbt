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
