///|
/// Original Vector SVG piece & board renderer and endgame presets for moon-board-ai
/// (MIT License, Copyright (c) 2026 dingyinpc).
/// Compiled natively from MoonBit to ES Module (`bridge/web` -> `web/engine.js`)
/// so the browser frontend requires zero separate piece-rendering JS bundles.

///|
fn chess_piece_label(code : String) -> String {
  match code {
    "K" => "White King"
    "Q" => "White Queen"
    "R" => "White Rook"
    "B" => "White Bishop"
    "N" => "White Knight"
    "P" => "White Pawn"
    "k" => "Black King"
    "q" => "Black Queen"
    "r" => "Black Rook"
    "b" => "Black Bishop"
    "n" => "Black Knight"
    "p" => "Black Pawn"
    _ => code
  }
}

///|
fn xiangqi_hanzi(code : String) -> String {
  match code {
    "K" => "帥"
    "A" => "仕"
    "B" => "相"
    "N" => "傌"
    "R" => "俥"
    "C" => "炮"
    "P" => "兵"
    "k" => "將"
    "a" => "士"
    "b" => "象"
    "n" => "馬"
    "r" => "車"
    "c" => "砲"
    "p" => "卒"
    _ => code
  }
}

///|
/// Returns shared SVG `<defs>` gradients injected once into the host document.
#export_name("svg_defs")
pub fn svg_defs() -> String {
  let b = StringBuilder()
  b.write_string(
    "<svg width=\"0\" height=\"0\" style=\"position:absolute;pointer-events:none\" aria-hidden=\"true\"><defs>",
  )
  b.write_string(
    "<linearGradient id=\"chess-white-fill\" x1=\"0%\" y1=\"0%\" x2=\"100%\" y2=\"100%\">",
  )
  b.write_string("<stop offset=\"0%\" stop-color=\"#fffdf8\" />")
  b.write_string("<stop offset=\"55%\" stop-color=\"#f5ecd8\" />")
  b.write_string("<stop offset=\"100%\" stop-color=\"#d8c7a3\" />")
  b.write_string("</linearGradient>")
  b.write_string(
    "<linearGradient id=\"chess-black-fill\" x1=\"0%\" y1=\"0%\" x2=\"100%\" y2=\"100%\">",
  )
  b.write_string("<stop offset=\"0%\" stop-color=\"#4b5563\" />")
  b.write_string("<stop offset=\"45%\" stop-color=\"#1f2430\" />")
  b.write_string("<stop offset=\"100%\" stop-color=\"#0b0e14\" />")
  b.write_string("</linearGradient>")
  b.write_string(
    "<radialGradient id=\"xq-wood-face\" cx=\"35%\" cy=\"28%\" r=\"72%\">",
  )
  b.write_string("<stop offset=\"0%\" stop-color=\"#fff9eb\" />")
  b.write_string("<stop offset=\"55%\" stop-color=\"#f2ddb4\" />")
  b.write_string("<stop offset=\"88%\" stop-color=\"#d9b77c\" />")
  b.write_string("<stop offset=\"100%\" stop-color=\"#b98e4c\" />")
  b.write_string("</radialGradient>")
  b.write_string(
    "<radialGradient id=\"xq-wood-rim\" cx=\"50%\" cy=\"50%\" r=\"55%\">",
  )
  b.write_string("<stop offset=\"70%\" stop-color=\"#9e6d32\" />")
  b.write_string("<stop offset=\"100%\" stop-color=\"#6b441a\" />")
  b.write_string("</radialGradient>")
  b.write_string(
    "<radialGradient id=\"stone-black-grad\" cx=\"32%\" cy=\"28%\" r=\"70%\">",
  )
  b.write_string("<stop offset=\"0%\" stop-color=\"#6b7280\" />")
  b.write_string("<stop offset=\"30%\" stop-color=\"#272d38\" />")
  b.write_string("<stop offset=\"75%\" stop-color=\"#0e121a\" />")
  b.write_string("<stop offset=\"100%\" stop-color=\"#04060a\" />")
  b.write_string("</radialGradient>")
  b.write_string(
    "<radialGradient id=\"stone-white-grad\" cx=\"32%\" cy=\"28%\" r=\"70%\">",
  )
  b.write_string("<stop offset=\"0%\" stop-color=\"#ffffff\" />")
  b.write_string("<stop offset=\"55%\" stop-color=\"#f1f0ea\" />")
  b.write_string("<stop offset=\"88%\" stop-color=\"#d6d2c4\" />")
  b.write_string("<stop offset=\"100%\" stop-color=\"#b0aa96\" />")
  b.write_string("</radialGradient>")
  b.write_string("</defs></svg>")
  b.to_string()
}

///|
fn write_chess_pedestal(
  b : StringBuilder,
  half_width : Double,
  fill : String,
  stroke : String,
  accent : String,
) -> Unit {
  let x1 = 32.0 - half_width
  let w = half_width * 2.0
  let bx1 = x1 + 3.0
  let bx2 = x1 + w - 3.0
  let tx1 = x1 + 6.0
  let tx2 = x1 + w - 6.0
  let lx1 = x1 + 3.5
  let lx2 = x1 + w - 3.5
  b.write_string(
    "<path d=\"M\{bx1} 49 L\{tx1} 43.5 L\{tx2} 43.5 L\{bx2} 49 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.9\" stroke-linejoin=\"round\" />",
  )
  b.write_string(
    "<rect x=\"\{x1}\" y=\"48.5\" width=\"\{w}\" height=\"6.5\" rx=\"2.6\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.9\" />",
  )
  b.write_string(
    "<line x1=\"\{lx1}\" y1=\"51.75\" x2=\"\{lx2}\" y2=\"51.75\" stroke=\"\{accent}\" stroke-width=\"1.35\" stroke-linecap=\"round\" opacity=\"0.85\" />",
  )
}

///|
/// Renders an original 64x64 architectural Staunton Chess piece SVG.
#export_name("render_chess_svg")
pub fn render_chess_svg(code : String) -> String {
  let is_white = code == code.to_upper()
  let kind = code.to_lower()
  let fill = if is_white {
    "url(#chess-white-fill)"
  } else {
    "url(#chess-black-fill)"
  }
  let stroke = if is_white { "#2c241b" } else { "#0b0e14" }
  let accent = if is_white { "#7c6548" } else { "#cbd5e1" }
  let cls = if is_white { "white" } else { "black" }
  let label = chess_piece_label(code)

  let b = StringBuilder()
  b.write_string(
    "<svg class=\"chess-piece-svg \{cls}\" viewBox=\"0 0 64 64\" aria-label=\"\{label}\">",
  )
  if kind == "k" {
    b.write_string(
      "<rect x=\"30.2\" y=\"5.5\" width=\"3.6\" height=\"10\" rx=\"1.2\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.6\" />",
    )
    b.write_string(
      "<rect x=\"26.5\" y=\"8.2\" width=\"11\" height=\"3.4\" rx=\"1.2\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.6\" />",
    )
    b.write_string(
      "<path d=\"M18.5 43.5 L14 25.5 C13.2 20.5 18.8 18.5 24 22 L32 27.5 L40 22 C45.2 18.5 50.8 20.5 50 25.5 L45.5 43.5 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<path d=\"M25.5 32.5 C24 23.5 26.8 16.2 32 14.8 C37.2 16.2 40 23.5 38.5 32.5 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.9\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<path d=\"M21 39.2 H43 M32 19 V29.5\" fill=\"none\" stroke=\"\{accent}\" stroke-width=\"1.45\" stroke-linecap=\"round\" />",
    )
    write_chess_pedestal(b, 18.5, fill, stroke, accent)
  } else if kind == "q" {
    b.write_string(
      "<path d=\"M20.5 43.5 L13.5 19.5 L21.5 26 L23.5 14 L28.5 24.5 L32 11.5 L35.5 24.5 L40.5 14 L42.5 26 L50.5 19.5 L43.5 43.5 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<circle cx=\"13\" cy=\"18.2\" r=\"2.4\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.6\" />",
    )
    b.write_string(
      "<circle cx=\"23.2\" cy=\"13\" r=\"2.4\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.6\" />",
    )
    b.write_string(
      "<circle cx=\"32\" cy=\"10.4\" r=\"2.6\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.6\" />",
    )
    b.write_string(
      "<circle cx=\"40.8\" cy=\"13\" r=\"2.4\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.6\" />",
    )
    b.write_string(
      "<circle cx=\"51\" cy=\"18.2\" r=\"2.4\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.6\" />",
    )
    b.write_string(
      "<path d=\"M21.5 37.5 Q32 34.8 42.5 37.5 M23.5 40.5 H40.5\" fill=\"none\" stroke=\"\{accent}\" stroke-width=\"1.4\" stroke-linecap=\"round\" />",
    )
    write_chess_pedestal(b, 18.0, fill, stroke, accent)
  } else if kind == "r" {
    b.write_string(
      "<path d=\"M20.5 43.5 L22.2 22.5 L41.8 22.5 L43.5 43.5 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<path d=\"M16 20 L16 10.5 L22.5 10.5 L22.5 15.2 L28.5 15.2 L28.5 10.5 L35.5 10.5 L35.5 15.2 L41.5 15.2 L41.5 10.5 L48 10.5 L48 20 L42 23.5 L22 23.5 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<path d=\"M22.8 28.5 H41.2 M22 36 H42\" fill=\"none\" stroke=\"\{accent}\" stroke-width=\"1.35\" stroke-linecap=\"round\" />",
    )
    write_chess_pedestal(b, 17.5, fill, stroke, accent)
  } else if kind == "b" {
    b.write_string(
      "<path d=\"M21.5 43.5 C23 36.5 25 32.5 25 32.5 H39 C39 32.5 41 36.5 42.5 43.5 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<circle cx=\"32\" cy=\"9.5\" r=\"2.8\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.7\" />",
    )
    b.write_string(
      "<path d=\"M32 12.2 C22.5 17.5 21.5 26 25 30.5 H39 C42.5 26 41.5 17.5 32 12.2 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<rect x=\"22.5\" y=\"29.5\" width=\"19\" height=\"3.6\" rx=\"1.8\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.8\" />",
    )
    b.write_string(
      "<line x1=\"34.5\" y1=\"16.5\" x2=\"38.5\" y2=\"20.5\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linecap=\"round\" />",
    )
    b.write_string(
      "<path d=\"M32 19.5 V25.5 M29 22.5 H35\" fill=\"none\" stroke=\"\{accent}\" stroke-width=\"1.65\" stroke-linecap=\"round\" />",
    )
    write_chess_pedestal(b, 17.0, fill, stroke, accent)
  } else if kind == "n" {
    b.write_string(
      "<path d=\"M21.5 43.5 C21.5 36.8 23.8 31.8 27.5 28.2 L21 26.5 L15.5 28.6 C13.4 29.2 12 27.4 13 25 L18 17 L21.8 13.5 L22.2 8.8 L27 12.2 C35.8 12.4 45.2 19 46 31.5 C46.4 36.8 45 40.5 44 43.5 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<path d=\"M29.5 14.5 C36.5 16.5 42 22.5 42.5 35.5\" fill=\"none\" stroke=\"\{accent}\" stroke-width=\"1.65\" stroke-linecap=\"round\" opacity=\"0.85\" />",
    )
    b.write_string(
      "<circle cx=\"20.8\" cy=\"18.2\" r=\"1.45\" fill=\"\{accent}\" />",
    )
    b.write_string(
      "<circle cx=\"15.4\" cy=\"25.8\" r=\"0.95\" fill=\"\{accent}\" />",
    )
    write_chess_pedestal(b, 17.5, fill, stroke, accent)
  } else {
    b.write_string(
      "<path d=\"M23 43.5 C24.5 35.5 26 29.5 27.2 25.5 H36.8 C38 29.5 39.5 35.5 41 43.5 Z\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" stroke-linejoin=\"round\" />",
    )
    b.write_string(
      "<rect x=\"24\" y=\"23\" width=\"16\" height=\"3.2\" rx=\"1.6\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"1.8\" />",
    )
    b.write_string(
      "<circle cx=\"32\" cy=\"16.5\" r=\"7\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\" />",
    )
    b.write_string(
      "<path d=\"M28.8 13.5 A 4.2 4.2 0 0 1 33.8 12.2\" fill=\"none\" stroke=\"\{accent}\" stroke-width=\"1.35\" stroke-linecap=\"round\" opacity=\"0.8\" />",
    )
    write_chess_pedestal(b, 15.5, fill, stroke, accent)
  }
  b.write_string("</svg>")
  b.to_string()
}

///|
/// Renders a carved dual-ring beveled wooden Xiangqi piece SVG.
#export_name("render_xiangqi_svg")
pub fn render_xiangqi_svg(code : String) -> String {
  let is_red = code == code.to_upper()
  let hanzi = xiangqi_hanzi(code)
  let ink = if is_red { "#b81d18" } else { "#151a24" }
  let ring = if is_red { "#a31814" } else { "#222938" }
  let cls = if is_red { "red" } else { "black" }
  let b = StringBuilder()
  b.write_string(
    "<svg class=\"xq-piece-svg \{cls}\" viewBox=\"0 0 64 64\" aria-label=\"\{hanzi}\">",
  )
  b.write_string(
    "<circle cx=\"32\" cy=\"35\" r=\"28\" fill=\"rgba(42,22,6,0.45)\" />",
  )
  b.write_string(
    "<circle cx=\"32\" cy=\"32\" r=\"28\" fill=\"url(#xq-wood-rim)\" />",
  )
  b.write_string(
    "<circle cx=\"32\" cy=\"30.5\" r=\"25.5\" fill=\"url(#xq-wood-face)\" />",
  )
  b.write_string(
    "<circle cx=\"32\" cy=\"30.5\" r=\"22.8\" fill=\"none\" stroke=\"\{ring}\" stroke-width=\"1.9\" opacity=\"0.92\" />",
  )
  b.write_string(
    "<circle cx=\"32\" cy=\"30.5\" r=\"19.6\" fill=\"none\" stroke=\"\{ring}\" stroke-width=\"0.9\" stroke-dasharray=\"2.5 1.5\" opacity=\"0.55\" />",
  )
  b.write_string(
    "<path d=\"M16 19 A 22 22 0 0 1 46 16\" fill=\"none\" stroke=\"rgba(255,255,255,0.55)\" stroke-width=\"1.8\" stroke-linecap=\"round\" />",
  )
  b.write_string(
    "<text x=\"32\" y=\"39.5\" text-anchor=\"middle\" fill=\"\{ink}\" font-family=\"'KaiTi','STKaiti','Kaiti SC','Songti SC',serif\" font-size=\"27\" font-weight=\"800\">\{hanzi}</text>",
  )
  b.write_string("</svg>")
  b.to_string()
}

///|
/// Renders a 3D glossy Slate / Shell Gomoku stone SVG.
#export_name("render_gomoku_svg")
pub fn render_gomoku_svg(code : String, is_last : Bool) -> String {
  let is_black = code == "X"
  let grad = if is_black {
    "url(#stone-black-grad)"
  } else {
    "url(#stone-white-grad)"
  }
  let cls = if is_black { "black" } else { "white" }
  let rim = if is_black { "#05070c" } else { "#a39c88" }
  let spec = if is_black { "0.26" } else { "0.68" }
  let b = StringBuilder()
  b.write_string("<svg class=\"gm-stone-svg \{cls}\" viewBox=\"0 0 64 64\">")
  b.write_string(
    "<ellipse cx=\"34\" cy=\"36\" rx=\"26\" ry=\"25\" fill=\"rgba(0,0,0,0.36)\" />",
  )
  b.write_string(
    "<circle cx=\"32\" cy=\"32\" r=\"26\" fill=\"\{grad}\" stroke=\"\{rim}\" stroke-width=\"1.2\" />",
  )
  b.write_string(
    "<ellipse cx=\"23\" cy=\"21\" rx=\"8\" ry=\"5\" transform=\"rotate(-28 23 21)\" fill=\"rgba(255,255,255,\{spec})\" />",
  )
  if is_last {
    let ring = if is_black { "#f59e0b" } else { "#dc2626" }
    b.write_string(
      "<circle cx=\"32\" cy=\"32\" r=\"9\" fill=\"none\" stroke=\"\{ring}\" stroke-width=\"3.2\" />",
    )
  }
  b.write_string("</svg>")
  b.to_string()
}

///|
fn write_xq_star_mark(b : StringBuilder, col : Int32, row : Int32) -> Unit {
  let x = 50 + col * 100
  let y = 50 + row * 100
  let g = 10
  let len = 18
  let draw_corner = fn(sx : Int32, sy : Int32) {
    let x0 = x + sx * (g + len)
    let y0 = y + sy * g
    let x1 = x + sx * g
    let y2 = y + sy * (g + len)
    b.write_string(
      "<path d=\"M \{x0} \{y0} L \{x1} \{y0} L \{x1} \{y2}\" fill=\"none\" stroke=\"#4a2a10\" stroke-width=\"2.4\" />",
    )
  }
  if col > 0 {
    draw_corner(-1, -1)
    draw_corner(-1, 1)
  }
  if col < 8 {
    draw_corner(1, -1)
    draw_corner(1, 1)
  }
}

///|
/// Renders the complete 9x10 Chinese Chess (Xiangqi) board grid, palaces, star marks & river SVG.
#export_name("render_xiangqi_board_svg")
pub fn render_xiangqi_board_svg() -> String {
  let b = StringBuilder()
  b.write_string("<svg class=\"xiangqi-svg\" viewBox=\"0 0 900 1000\">")
  b.write_string(
    "<rect x=\"38\" y=\"38\" width=\"824\" height=\"924\" fill=\"none\" stroke=\"#4a2a10\" stroke-width=\"4\" />",
  )
  for r in 0..<10 {
    let y = 50 + r * 100
    b.write_string(
      "<line x1=\"50\" y1=\"\{y}\" x2=\"850\" y2=\"\{y}\" stroke=\"#4a2a10\" stroke-width=\"2.4\" />",
    )
  }
  for c in 0..<9 {
    let x = 50 + c * 100
    if c == 0 || c == 8 {
      b.write_string(
        "<line x1=\"\{x}\" y1=\"50\" x2=\"\{x}\" y2=\"950\" stroke=\"#4a2a10\" stroke-width=\"2.4\" />",
      )
    } else {
      b.write_string(
        "<line x1=\"\{x}\" y1=\"50\" x2=\"\{x}\" y2=\"450\" stroke=\"#4a2a10\" stroke-width=\"2.4\" />",
      )
      b.write_string(
        "<line x1=\"\{x}\" y1=\"550\" x2=\"\{x}\" y2=\"950\" stroke=\"#4a2a10\" stroke-width=\"2.4\" />",
      )
    }
  }
  b.write_string(
    "<line x1=\"350\" y1=\"50\" x2=\"550\" y2=\"250\" stroke=\"#4a2a10\" stroke-width=\"2.2\" />",
  )
  b.write_string(
    "<line x1=\"550\" y1=\"50\" x2=\"350\" y2=\"250\" stroke=\"#4a2a10\" stroke-width=\"2.2\" />",
  )
  b.write_string(
    "<line x1=\"350\" y1=\"750\" x2=\"550\" y2=\"950\" stroke=\"#4a2a10\" stroke-width=\"2.2\" />",
  )
  b.write_string(
    "<line x1=\"550\" y1=\"750\" x2=\"350\" y2=\"950\" stroke=\"#4a2a10\" stroke-width=\"2.2\" />",
  )
  let stars : Array[(Int32, Int32)] = [
    (1, 2),
    (7, 2),
    (1, 7),
    (7, 7),
    (0, 3),
    (2, 3),
    (4, 3),
    (6, 3),
    (8, 3),
    (0, 6),
    (2, 6),
    (4, 6),
    (6, 6),
    (8, 6),
  ]
  for pt in stars {
    write_xq_star_mark(b, pt.0, pt.1)
  }
  b.write_string(
    "<text x=\"450\" y=\"516\" text-anchor=\"middle\" fill=\"#522f10\" font-size=\"46\" font-family=\"'KaiTi','STKaiti','Songti SC',serif\" letter-spacing=\"14\">楚河    漢界</text>",
  )
  b.write_string("</svg>")
  b.to_string()
}

///|
/// Renders the Gomoku grid lines & star points SVG for `size x size` boards.
#export_name("render_gomoku_board_svg")
pub fn render_gomoku_board_svg(size : Int32) -> String {
  let s = if size < 5 { 9 } else if size > 19 { 15 } else { size }
  let total = s * 100
  let end_pos = total - 50
  let b = StringBuilder()
  b.write_string("<svg class=\"gomoku-svg\" viewBox=\"0 0 \{total} \{total}\">")
  for i in 0..<s {
    let pos = 50 + i * 100
    let sw = if i == 0 || i == s - 1 { "4.5" } else { "2.8" }
    b.write_string(
      "<line x1=\"50\" y1=\"\{pos}\" x2=\"\{end_pos}\" y2=\"\{pos}\" stroke=\"#4f3212\" stroke-width=\"\{sw}\" />",
    )
    b.write_string(
      "<line x1=\"\{pos}\" y1=\"50\" x2=\"\{pos}\" y2=\"\{end_pos}\" stroke=\"#4f3212\" stroke-width=\"\{sw}\" />",
    )
  }
  if s == 15 {
    let pts : Array[(Int32, Int32)] = [
      (3, 3),
      (3, 11),
      (7, 7),
      (11, 3),
      (11, 11),
    ]
    for pt in pts {
      let cx = 50 + pt.1 * 100
      let cy = 50 + pt.0 * 100
      b.write_string(
        "<circle cx=\"\{cx}\" cy=\"\{cy}\" r=\"12\" fill=\"#3c240c\" />",
      )
    }
  }
  b.write_string("</svg>")
  b.to_string()
}

///|
/// Returns the JSON array of curated endgame presets for `game_kind`.
#export_name("get_presets")
pub fn get_presets(game_kind : String) -> String {
  let k = game_kind.trim().to_owned().to_lower()
  let items : Array[(String, String)] = if k == "chess" {
    [
      ("标准开局", ""),
      ("强制两步杀 (M2)", "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1"),
      ("底线一步杀 (M1)", "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"),
      ("静态搜索防送后陷阱", "4k3/8/2p5/3p4/3Q4/8/8/4K3 w - - 0 1"),
      ("易位+吃过路兵测试", "r3k2r/8/8/3pP3/8/8/8/R3K2R w Kq d6 0 12"),
    ]
  } else if k == "xiangqi" {
    [
      ("标准开局", ""),
      ("双车错一步杀 (M1)", "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1"),
      ("静态搜索防送车陷阱", "4k4/3r5/9/3p5/9/3R5/9/9/9/5K3 w - - 0 1"),
    ]
  } else {
    [("15×15 标准空盘", "")]
  }
  let buf = StringBuilder()
  buf.write_string("[")
  for i in 0..<items.length() {
    if i > 0 {
      buf.write_string(",")
    }
    let item = items[i]
    buf.write_string(
      "{\"label\":\"\{json_escape(item.0)}\",\"fen\":\"\{json_escape(item.1)}\"}",
    )
  }
  buf.write_string("]")
  buf.to_string()
}
