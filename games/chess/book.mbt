///|
/// Built-in classical Chess opening repertoire in pure MoonBit (zero external files).
/// Supports two stylistic profiles (`"neon"` classical balanced vs `"hydrogen"` dynamic tactical).
fn join_moves_key(moves : Array[String]) -> String {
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
/// Looks up a verified opening book response `(uci_move, chinese_note)` for `history`
/// given stylistic profile (`"neon"` or `"hydrogen"`) and deterministic variation `seed`.
pub fn lookup_opening_book(
  history : Array[String],
  style~ : String = "neon",
  seed~ : UInt64 = 0UL,
) -> (String, String)? {
  let key = join_moves_key(history)
  let is_hydrogen = style.to_lower() == "hydrogen"
  let options : Array[(String, String)] = match key {
    "" =>
      if is_hydrogen {
        [
          ("d2d4", "后翼兵控制中心（Hydrogen 动态开局）"),
          ("e2e4", "王兵积极推进"),
          ("c2c4", "英国式侧翼施压"),
        ]
      } else {
        [
          ("e2e4", "王兵开局 · 抢占中心（Neon 经典开局）"),
          ("d2d4", "后兵开局 · 稳健控场"),
          ("g1f3", "雷蒂开局 · 灵活出马"),
        ]
      }
    "e2e4" =>
      if is_hydrogen {
        [
          ("c7c5", "西西里防御 · 积极反夺主动权"),
          ("e7e5", "开放对攻中心"),
          ("c7c6", "卡罗-康坚实反击"),
        ]
      } else {
        [
          ("c7c5", "西西里防御 · 反击中心"),
          ("e7e5", "开放性对称中心"),
          ("e7e6", "法兰西防御"),
          ("c7c6", "卡罗-康防御"),
        ]
      }
    "d2d4" =>
      if is_hydrogen {
        [
          ("g8f6", "印度防御 · 灵动控制中心"),
          ("d7d5", "对称稳固中心"),
        ]
      } else {
        [
          ("d7d5", "对称后兵中心"),
          ("g8f6", "印度防御 · 灵活控制 e4"),
        ]
      }
    "g1f3" => [("d7d5", "占据中心"), ("g8f6", "对称发展")]
    "c2c4" =>
      [("g8f6", "控制 e4 关键格"), ("e7e5", "反西西里主动反击")]
    "e2e4 e7e5" => [("g1f3", "王马出击威胁 e5")]
    "e2e4 e7e5 g1f3" => [("b8c6", "护兵发展")]
    "e2e4 e7e5 g1f3 b8c6" =>
      if is_hydrogen {
        [("f1c4", "意大利锐利出象"), ("f1b5", "西班牙长线压制")]
      } else {
        [("f1b5", "西班牙开局 (Ruy Lopez)"), ("f1c4", "意大利开局")]
      }
    "e2e4 e7e5 g1f3 b8c6 f1b5" =>
      [("a7a6", "墨菲防御"), ("g8f6", "柏林防御")]
    "e2e4 e7e5 g1f3 b8c6 f1c4" =>
      [("f8c5", "意大利静局"), ("g8f6", "双马防御")]
    "e2e4 c7c5" => [("g1f3", "开放西西里准备 d4")]
    "e2e4 c7c5 g1f3" =>
      if is_hydrogen {
        [("b8c6", "西西里加速争控 d4"), ("d7d6", "纳道尔夫基础")]
      } else {
        [
          ("d7d6", "纳道尔夫/龙式架构"),
          ("b8c6", "古典西西里"),
          ("e7e6", "保尔森/谢维宁根"),
        ]
      }
    "e2e4 c7c5 g1f3 d7d6" | "e2e4 c7c5 g1f3 b8c6" =>
      [("d2d4", "开放西西里突破中心")]
    "e2e4 e7e6" | "e2e4 c7c6" => [("d2d4", "建立双兵中心")]
    "d2d4 d7d5" => [("c2c4", "后翼弃兵 (Queen's Gambit)")]
    "d2d4 d7d5 c2c4" =>
      [("e7e6", "拒后翼弃兵 (QGD)"), ("c7c6", "斯拉夫防御")]
    "d2d4 g8f6" => [("c2c4", "扩展后翼空间")]
    "d2d4 g8f6 c2c4" =>
      if is_hydrogen {
        [
          ("g7g6", "王翼印度堡垒反击"),
          ("e7e6", "尼姆佐防御架构"),
        ]
      } else {
        [("e7e6", "尼姆佐/后翼印度"), ("g7g6", "王翼印度防御")]
      }
    _ => []
  }
  if options.length() == 0 {
    return None
  }
  let pick = (seed % options.length().to_uint64()).to_int()
  Some(options[pick])
}

///|
/// Queries the built-in opening book and validates that the recommended move is legal
/// in the current `ChessGame` position.
pub fn ChessGame::opening_book_move(
  self : ChessGame,
  history : Array[String],
  style~ : String = "neon",
  seed~ : UInt64 = 0UL,
) -> (@core.Action, String, String)? {
  match lookup_opening_book(history, style~, seed~) {
    Some((uci, note)) =>
      match self.parse_move(uci) {
        Some(act) => Some((act, uci, note))
        None => None
      }
    None => None
  }
}
