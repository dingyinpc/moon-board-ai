///|
let uci_state : Ref[@uci.UciSession] = Ref(
  @uci.UciSession::new(default_depth=3),
)

///|
let ucci_state : Ref[@ucci.UcciSession] = Ref(
  @ucci.UcciSession::new(default_depth=3),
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
fn encode_reply(lines : Array[String], should_quit : Bool) -> String {
  let buf = StringBuilder()
  buf.write_string("{\"lines\":[")
  for i in 0..<lines.length() {
    if i > 0 {
      buf.write_string(",")
    }
    buf.write_string("\"\{escape_json(lines[i])}\"")
  }
  buf.write_string("],\"quit\":\{should_quit}}")
  buf.to_string()
}

///|
/// Processes one UCI protocol line and returns JSON `{"lines":[...],"quit":bool}`.
#export_name("uci_handle_line")
pub fn uci_handle_line(line : String) -> String {
  let (lines, should_quit) = uci_state.val.handle_line(line)
  encode_reply(lines, should_quit)
}

///|
/// Processes one UCCI protocol line and returns JSON `{"lines":[...],"quit":bool}`.
#export_name("ucci_handle_line")
pub fn ucci_handle_line(line : String) -> String {
  let (lines, should_quit) = ucci_state.val.handle_line(line)
  encode_reply(lines, should_quit)
}
