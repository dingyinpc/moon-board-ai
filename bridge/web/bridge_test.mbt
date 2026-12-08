///|
test "Web bridge creates Chess, Xiangqi, and Gomoku sessions and returns valid JSON" {
  let s1 = @web.create_game("chess", "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1")
  assert_true(s1.contains("\"game\":\"chess\""))
  let ai1 = @web.compute_ai("alphabeta", 2, 3, true)
  assert_true(ai1.contains("\"best_notation\":\"d1d8\""))
  assert_true(ai1.contains("\"outcome\":\"WinFirst\""))
  let s2 = @web.create_game("xiangqi", "")
  assert_true(s2.contains("\"game\":\"xiangqi\""))
  let after_xq = @web.play_move("h2e2")
  assert_true(after_xq.contains("炮二平五"))
  let s3 = @web.create_game("gomoku", "")
  assert_true(s3.contains("\"game\":\"gomoku\""))
  let after_gm = @web.play_move("h8")
  assert_true(after_gm.contains("\"ply\":1"))
  let undone = @web.undo_move(1)
  assert_true(undone.contains("\"ply\":0"))
  let redone = @web.redo_move()
  assert_true(redone.contains("\"ply\":1"))
  // Native MoonBit flagship Neon & Hydrogen work directly in web bridge (zero Python!)
  ignore(@web.create_game("chess", ""))
  let neon_open = @web.compute_ai("neon", 3, 3, false)
  assert_true(neon_open.contains("\"best_notation\":\"e2e4\""))
  assert_true(neon_open.contains("开局库"))
  let hydro_open = @web.compute_ai("hydrogen", 3, 3, false)
  assert_true(hydro_open.contains("\"best_notation\":\"d2d4\""))
  assert_true(@web.render_ascii().length() > 20)
}

///|
test "Web bridge natively renders SVG pieces, boards, and presets in MoonBit" {
  assert_true(@web.svg_defs().contains("chess-white-fill"))
  assert_true(@web.render_chess_svg("K").contains("White King"))
  assert_true(@web.render_chess_svg("n").contains("Black Knight"))
  assert_true(@web.render_xiangqi_svg("K").contains("帥"))
  assert_true(@web.render_xiangqi_svg("c").contains("砲"))
  assert_true(@web.render_gomoku_svg("X", true).contains("#f59e0b"))
  assert_true(@web.render_xiangqi_board_svg().contains("楚河"))
  assert_true(
    @web.render_gomoku_board_svg(15).contains("viewBox=\"0 0 1500 1500\""),
  )
  assert_true(@web.get_presets("chess").contains("强制两步杀"))
  assert_true(@web.get_presets("xiangqi").contains("双车错"))
}

///|
test "Variety seed diversifies openings across games without breaking forced mates" {
  // Across 8 different seeds after 1. e2e4, Neon should produce at least 2 distinct responses
  let seen : Array[String] = []
  for s in 1..<=8 {
    @web.set_variety_seed(s * 7919)
    ignore(@web.create_game("chess", ""))
    ignore(@web.play_move("e2e4"))
    let resp = @web.compute_ai("neon", 3, 3, true)
    let mut dup = false
    for prev in seen {
      if prev == resp {
        dup = true
      }
    }
    if !dup {
      seen.push(resp)
    }
  }
  assert_true(seen.length() >= 2)
  // Forced mate-in-1 must NEVER be diversified away even with non-zero variety seed
  @web.set_variety_seed(12345)
  ignore(@web.create_game("chess", "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
  let m1 = @web.compute_ai("neon", 2, 3, true)
  assert_true(m1.contains("\"best_notation\":\"d1d8\""))
  // Reset back to deterministic mode for any subsequent tests
  @web.set_variety_seed(0)
}
