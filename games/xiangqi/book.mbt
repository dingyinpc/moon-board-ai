///|
/// Built-in classical Chinese Chess (Xiangqi) opening repertoire in pure MoonBit.
/// Supports `"neon"` (classical central-cannon / screen-horse) and `"hydrogen"` (dynamic flank/flying-elephant) profiles.
fn join_xq_key(moves : Array[String]) -> String {
  let buf = StringBuilder()
  for i in 0..<moves.length() {
    if i > 0 {
      buf.write_string(" ")
    }
    buf.write_string(moves[i].to_lower())
  }
  buf.to_string()
}

///|
/// Looks up a verified ICCS opening move `(iccs_move, chinese_note)` for `history`.
pub fn lookup_opening_book(
  history : Array[String],
  style~ : String = "neon",
  seed~ : UInt64 = 0UL,
) -> (String, String)? {
  let key = join_xq_key(history)
  let is_hydrogen = style.to_lower() == "hydrogen"
  let options : Array[(String, String)] = match key {
    "" =>
      if is_hydrogen {
        [
          ("c0e2", "飞相局 · 稳健反击（Hydrogen 开局）"),
          ("h2e2", "当头炮 · 锐利攻中"),
          ("c3c4", "仙人指路 · 灵活试探"),
        ]
      } else {
        [
          ("h2e2", "当头炮（炮二平五 · Neon 经典开局）"),
          ("b2e2", "当头炮（炮八平五）"),
          ("g3g4", "仙人指路（兵三进一）"),
          ("c0e2", "飞相局（相七进五）"),
        ]
      }
    "h2e2" =>
      if is_hydrogen {
        [
          ("h7e7", "顺手炮对攻（炮8平5）"),
          ("h9g7", "屏风马正招（马8进7）"),
        ]
      } else {
        [
          ("h9g7", "屏风马（马8进7）"),
          ("b9c7", "屏风马（马2进3）"),
          ("h7e7", "顺手炮（炮8平5）"),
        ]
      }
    "b2e2" =>
      [
        ("b9c7", "屏风马（马2进3）"),
        ("h9g7", "屏风马（马8进7）"),
        ("b7e7", "顺手炮（炮2平5）"),
      ]
    "h2e2 h9g7" => [("h0g2", "正马护兵（马二进三）")]
    "h2e2 h9g7 h0g2" =>
      [("i9h9", "出直车抢先（车9平8）"), ("b9c7", "双屏风马")]
    "h2e2 h9g7 h0g2 i9h9" => [("i0h0", "亮直车对峙（车一平二）")]
    "b2e2 b9c7" => [("b0c2", "正马护兵（马八进七）")]
    "b2e2 b9c7 b0c2" =>
      [("a9b9", "出直车（车1平2）"), ("h9g7", "双屏风马")]
    "c0e2" => [("h7e7", "过宫/中炮反攻"), ("g6g5", "挺卒制马")]
    "g3g4" => [("c6c5", "卒底炮/对挺卒"), ("h7g7", "卒底炮反击")]
    "c3c4" => [("g6g5", "对挺卒"), ("b7c7", "卒底炮")]
    _ => []
  }
  if options.length() == 0 {
    return None
  }
  let pick = (seed % options.length().to_uint64()).to_int()
  Some(options[pick])
}

///|
/// Queries the built-in Xiangqi opening book and validates legality in the current position.
pub fn XiangqiGame::opening_book_move(
  self : XiangqiGame,
  history : Array[String],
  style~ : String = "neon",
  seed~ : UInt64 = 0UL,
) -> (@core.Action, String, String)? {
  match lookup_opening_book(history, style~, seed~) {
    Some((iccs, note)) =>
      match self.parse_move(iccs) {
        Some(act) => Some((act, iccs, note))
        None => None
      }
    None => None
  }
}
