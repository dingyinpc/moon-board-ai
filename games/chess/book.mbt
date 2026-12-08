///|
/// Built-in classical Chess opening repertoire in pure MoonBit (zero external files).
/// Supports two stylistic profiles (`"neon"` classical balanced vs `"hydrogen"` dynamic tactical)
/// with multiple master-level branches at every ply so games stay rich and varied.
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
/// given stylistic profile (`"neon"` or `"hydrogen"`) and variation `seed`.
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
          ("d2d4", "后兵开局 · 动态控场"),
          ("e2e4", "王兵积极推进"),
          ("c2c4", "英国式侧翼施压"),
          ("g1f3", "雷蒂灵动开局"),
        ]
      } else {
        [
          ("e2e4", "王兵开局 · 抢占中心"),
          ("d2d4", "后兵开局 · 稳健控场"),
          ("g1f3", "雷蒂开局 · 灵活出马"),
          ("c2c4", "英国式开局 · 侧翼控制 d5"),
        ]
      }
    "e2e4" =>
      if is_hydrogen {
        [
          ("c7c5", "西西里防御 · 积极反夺主动权"),
          ("e7e5", "开放对攻中心"),
          ("c7c6", "卡罗-康坚实反击"),
          ("d7d6", "皮尔茨灵动反击"),
        ]
      } else {
        [
          ("c7c5", "西西里防御 · 反击中心"),
          ("e7e5", "开放性对称中心"),
          ("e7e6", "法兰西防御 · 坚实反击"),
          ("c7c6", "卡罗-康防御 · 稳固中心"),
        ]
      }
    "d2d4" =>
      if is_hydrogen {
        [
          ("g8f6", "印度防御 · 灵动控制中心"),
          ("d7d5", "对称稳固中心"),
          ("f7f5", "荷兰防御 · 王翼积极进攻"),
          ("e7e6", "法式转位架构"),
        ]
      } else {
        [
          ("d7d5", "对称后兵中心"),
          ("g8f6", "印度防御 · 灵活控制 e4"),
          ("e7e6", "稳健准备 d5/b4"),
          ("c7c5", "别诺尼积极反击"),
        ]
      }
    "g1f3" =>
      [
        ("d7d5", "占据中心"),
        ("g8f6", "对称发展"),
        ("c7c5", "西西里式控制 d4"),
      ]
    "c2c4" =>
      [
        ("g8f6", "控制 e4 关键格"),
        ("e7e5", "反西西里主动反击"),
        ("c7c5", "对称英国式"),
      ]
    "e2e4 e7e5" =>
      if is_hydrogen {
        [
          ("g1f3", "王马出击威胁 e5"),
          ("b1c3", "维也纳开局 · 灵活构筑进攻"),
          ("f1c4", "象开局 · 直指 f7 弱点"),
          ("d2d4", "中心开局 · 立即打开局面"),
        ]
      } else {
        [
          ("g1f3", "王马出击威胁 e5"),
          ("f1c4", "象开局 · 稳健压制 f7"),
          ("b1c3", "维也纳开局 · 控制 d5"),
        ]
      }
    "e2e4 e7e5 g1f3" =>
      [
        ("b8c6", "护兵发展"),
        ("g8f6", "俄罗斯防御 (Petrov) 对攻 e4"),
        ("d7d6", "菲利道尔防御 · 巩固中心"),
      ]
    "e2e4 e7e5 g1f3 b8c6" =>
      if is_hydrogen {
        [
          ("f1c4", "意大利锐利出象"),
          ("d2d4", "苏格兰开局 · 直接爆破中心"),
          ("f1b5", "西班牙长线压制"),
          ("b1c3", "四马开局 · 稳健展开"),
        ]
      } else {
        [
          ("f1b5", "西班牙开局 (Ruy Lopez)"),
          ("f1c4", "意大利开局"),
          ("d2d4", "苏格兰开局 · 争夺中心"),
        ]
      }
    "e2e4 e7e5 g1f3 b8c6 f1b5" =>
      [
        ("a7a6", "墨菲防御"),
        ("g8f6", "柏林防御"),
        ("f8c5", "古典防御"),
      ]
    "e2e4 e7e5 g1f3 b8c6 f1c4" =>
      [("f8c5", "意大利静局"), ("g8f6", "双马防御 · 积极反击 e4")]
    "e2e4 e7e5 g1f3 b8c6 d2d4" => [("e5d4", "吃兵夺取中心主动")]
    "e2e4 e7e5 g1f3 g8f6" =>
      [("f3e5", "古典主变吃 e5 兵"), ("d2d4", "施泰尼茨突破中心")]
    "e2e4 e7e5 f1c4" =>
      [("g8f6", "柏林式反击 e4"), ("f8c5", "对称发展象")]
    "e2e4 e7e5 b1c3" =>
      [("g8f6", "维也纳对称出马"), ("b8c6", "巩固中心")]
    "e2e4 c7c5" =>
      if is_hydrogen {
        [
          ("g1f3", "开放西西里准备 d4"),
          ("b1c3", "封闭西西里 · 王翼进攻"),
          ("c2c3", "阿拉平变例 · 准备强占中心"),
        ]
      } else {
        [
          ("g1f3", "开放西西里准备 d4"),
          ("c2c3", "阿拉平变例 · 稳健建中"),
          ("b1c3", "封闭西西里 · 控格布局"),
        ]
      }
    "e2e4 c7c5 g1f3" =>
      if is_hydrogen {
        [
          ("b8c6", "西西里加速争控 d4"),
          ("d7d6", "纳道尔夫基础"),
          ("e7e6", "保尔森灵动反击"),
        ]
      } else {
        [
          ("d7d6", "纳道尔夫/龙式架构"),
          ("b8c6", "古典西西里"),
          ("e7e6", "谢维宁根架构"),
        ]
      }
    "e2e4 c7c5 g1f3 d7d6" =>
      [
        ("d2d4", "开放西西里突破中心"),
        ("f1b5", "莫斯科变例牵制"),
      ]
    "e2e4 c7c5 g1f3 b8c6" =>
      [
        ("d2d4", "开放西西里突破中心"),
        ("f1b5", "罗索利莫变例施压"),
      ]
    "e2e4 c7c5 g1f3 e7e6" =>
      [("d2d4", "开放中心"), ("c2c3", "稳固中心")]
    "e2e4 e7e6" => [("d2d4", "建立双兵中心"), ("g1f3", "灵活过渡")]
    "e2e4 e7e6 d2d4" => [("d7d5", "法兰西标准反击中心")]
    "e2e4 e7e6 d2d4 d7d5" =>
      [
        ("b1c3", "法兰西古典主变"),
        ("b1d2", "塔拉什稳健护兵"),
        ("e4e5", "推进变例抢空间"),
      ]
    "e2e4 c7c6" => [("d2d4", "建立双兵中心"), ("b1c3", "双马变例")]
    "e2e4 c7c6 d2d4" => [("d7d5", "卡罗-康标准中心反击")]
    "e2e4 c7c6 d2d4 d7d5" =>
      [
        ("b1c3", "卡罗-康古典主变"),
        ("e4e5", "推进变例压制空间"),
        ("e4d5", "兑换变例开放线路"),
      ]
    "d2d4 d7d5" =>
      if is_hydrogen {
        [
          ("c2c4", "后翼弃兵 (Queen's Gambit)"),
          ("c1f4", "伦敦体系 · 稳中带攻"),
          ("g1f3", "先出马保留多种变化"),
        ]
      } else {
        [
          ("c2c4", "后翼弃兵 (Queen's Gambit)"),
          ("g1f3", "稳健发展出马"),
          ("c1f4", "伦敦体系 · 控制 e5"),
        ]
      }
    "d2d4 d7d5 c2c4" =>
      [
        ("e7e6", "拒后翼弃兵 (QGD)"),
        ("c7c6", "斯拉夫防御"),
        ("d5c4", "接受后翼弃兵 (QGA)"),
      ]
    "d2d4 g8f6" =>
      [
        ("c2c4", "扩展后翼空间"),
        ("g1f3", "稳健出马控制 e5"),
        ("c1f4", "伦敦体系先手出象"),
      ]
    "d2d4 g8f6 c2c4" =>
      if is_hydrogen {
        [
          ("g7g6", "王翼印度堡垒反击"),
          ("e7e6", "尼姆佐防御架构"),
          ("c7c5", "别诺尼锐利反击"),
        ]
      } else {
        [
          ("e7e6", "尼姆佐/后翼印度"),
          ("g7g6", "王翼印度防御"),
          ("d7d5", "格林菲尔德/后兵转位"),
        ]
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
