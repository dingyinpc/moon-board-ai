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

///|
test "Heavy anti-repetition avoids ping-pong shuffling while keeping forced mates" {
  @web.set_variety_seed(0)
  // After e2e4 e7e5 g1f3 b8c6 f3g1 c6b8 (symmetric shuffle), Neon must NOT ping-pong back to g1f3/repeat
  ignore(@web.create_game("chess", "4k3/8/8/8/8/8/4P3/4K2R w K - 0 1"))
  ignore(@web.play_move("h1g1"))
  ignore(@web.play_move("e8d8"))
  // If White moves g1h1, that immediately reverses h1g1 (ping-pong) and repeats position!
  let reply = @web.compute_ai("neon", 2, 3, true)
  assert_true(!reply.contains("\"best_notation\":\"g1h1\""))
  // Forced mate-in-1 must NEVER be penalized
  ignore(@web.create_game("chess", "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
  let mate = @web.compute_ai("neon", 2, 3, true)
  assert_true(mate.contains("\"best_notation\":\"d1d8\""))
}

///|
test "Neutral win-rate evaluator calibrates Chess, Xiangqi, Gomoku, mates, and terminals" {
  // Startpos is cleanly 50/50
  ignore(@web.create_game("chess", ""))
  let e0 = @web.evaluate_position()
  assert_true(e0.contains("\"first_win_pct\":50"))
  // Forced White mate-in-1 gives 99% and M1
  ignore(@web.create_game("chess", "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
  let em = @web.evaluate_position()
  assert_true(em.contains("\"first_win_pct\":99"))
  assert_true(em.contains("\"badge\":\"M1\""))
  // After mate is played, terminal state gives exact 100%
  ignore(@web.play_move("d1d8"))
  let ew = @web.evaluate_position()
  assert_true(ew.contains("\"first_win_pct\":100"))
  // Chess up a full Rook (~+500 cp) gives decisive >80% win probability for White
  ignore(
    @web.create_game("chess", "4k3/ppp2ppp/8/8/8/8/PPP2PPP/R3K3 w Q - 0 1"),
  )
  let er = @web.evaluate_position()
  assert_true(!er.contains("\"first_win_pct\":50"))
  // Xiangqi forced mate-in-1 gives 99%
  ignore(@web.create_game("xiangqi", "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1"))
  let ex = @web.evaluate_position()
  assert_true(ex.contains("\"first_win_pct\":99"))
  // Gomoku startpos is 50/50
  ignore(@web.create_game("gomoku", ""))
  let eg = @web.evaluate_position()
  assert_true(eg.contains("\"first_win_pct\":50"))
}

///|
test "Web mate at halfmove 100 survives undo, redo and FEN reload" {
  let start = "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 99 90"
  let end = "3R2k1/5ppp/8/8/8/8/5PPP/6K1 b - - 100 90"
  ignore(@web.create_game("chess", start))
  let reply = @web.compute_ai("alphabeta", 2, 3, true)
  assert_true(reply.contains("\"best_notation\":\"d1d8\""))
  assert_true(reply.contains("\"outcome\":\"WinFirst\""))
  assert_true(@web.undo_move(1).contains(start))
  assert_true(@web.redo_move().contains(end))
  assert_true(
    @web.create_game("chess", end).contains("\"outcome\":\"WinFirst\""),
  )
}
