///|
/// Built-in classical Chinese Chess (Xiangqi) opening repertoire in pure MoonBit.
/// Supports `"neon"` (classical central-cannon / screen-horse) and `"hydrogen"` (dynamic flank/flying-elephant)
/// with rich multi-branch variations so every game plays fresh lines.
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
          ("c0e2", "飞相局 · 稳健反击"),
          ("h2e2", "当头炮 · 锐利攻中"),
          ("c3c4", "仙人指路（兵七进一）"),
          ("h0g2", "起马局（马二进三）"),
          ("h2d2", "过宫炮（炮二平六）"),
        ]
      } else {
        [
          ("h2e2", "当头炮（炮二平五）"),
          ("b2e2", "当头炮（炮八平五）"),
          ("g3g4", "仙人指路（兵三进一）"),
          ("c0e2", "飞相局（相七进五）"),
          ("b0c2", "起马局（马八进七）"),
        ]
      }
    "h2e2" =>
      if is_hydrogen {
        [
          ("h7e7", "顺手炮对攻（炮8平5）"),
          ("h9g7", "屏风马正招（马8进7）"),
          ("b9c7", "反宫马/左屏风马（马2进3）"),
          ("b7e7", "列手炮激烈对攻（炮2平5）"),
        ]
      } else {
        [
          ("h9g7", "屏风马（马8进7）"),
          ("b9c7", "屏风马（马2进3）"),
          ("h7e7", "顺手炮（炮8平5）"),
          ("b7e7", "列手炮（炮2平5）"),
        ]
      }
    "b2e2" =>
      [
        ("b9c7", "屏风马（马2进3）"),
        ("h9g7", "屏风马（马8进7）"),
        ("b7e7", "顺手炮（炮2平5）"),
        ("h7e7", "列手炮（炮8平5）"),
      ]
    "h2e2 h9g7" =>
      [
        ("h0g2", "正马护兵（马二进三）"),
        ("b0c2", "左正马灵活出动（马八进七）"),
        ("g3g4", "挺三兵活马路（兵三进一）"),
      ]
    "h2e2 b9c7" =>
      [
        ("h0g2", "正马护中兵（马二进三）"),
        ("b0c2", "马八进七均衡出子"),
      ]
    "h2e2 h7e7" =>
      [
        ("h0g2", "顺炮正马（马二进三）"),
        ("b0c2", "顺炮左马（马八进七）"),
      ]
    "h2e2 h9g7 h0g2" =>
      [
        ("i9h9", "出直车抢先（车9平8）"),
        ("b9c7", "双屏风马（马2进3）"),
        ("g6g5", "挺7卒制马（卒7进1）"),
      ]
    "h2e2 h9g7 h0g2 i9h9" =>
      [
        ("i0h0", "亮直车对峙（车一平二）"),
        ("i0i1", "横车灵活调动（车一进一）"),
        ("c3c4", "挺七兵进击（兵七进一）"),
      ]
    "b2e2 b9c7" =>
      [
        ("b0c2", "正马护兵（马八进七）"),
        ("h0g2", "右正马均衡展开（马二进三）"),
      ]
    "b2e2 b9c7 b0c2" =>
      [
        ("a9b9", "出直车（车1平2）"),
        ("h9g7", "双屏风马（马8进7）"),
        ("c6c5", "挺3卒抢活马（卒3进1）"),
      ]
    "c0e2" =>
      [
        ("h7e7", "过宫/中炮反攻"),
        ("g6g5", "挺卒制马"),
        ("b7e7", "左中炮反击"),
        ("h9g7", "先出马稳健应对"),
      ]
    "g3g4" =>
      [
        ("c6c5", "对挺卒争先"),
        ("h7g7", "卒底炮反击"),
        ("g9e7", "飞象稳固"),
      ]
    "c3c4" =>
      [
        ("g6g5", "对挺卒争先"),
        ("b7c7", "卒底炮反击"),
        ("c9e7", "飞象稳固"),
      ]
    "h0g2" | "b0c2" =>
      [
        ("g6g5", "挺卒制马"),
        ("c6c5", "挺3卒开路"),
        ("h7e7", "架中炮反先"),
      ]
    "h2d2" =>
      [
        ("h9g7", "挺马应对过宫炮"),
        ("h7e7", "中炮反击"),
        ("g6g5", "挺7卒稳健"),
      ]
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
