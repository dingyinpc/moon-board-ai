///|
test "Stdio bridge encodes UCI and UCCI replies cleanly as JSON" {
  let r1 = @stdio.uci_handle_line("isready")
  assert_eq(r1, "{\"lines\":[\"readyok\"],\"quit\":false}")
  let r2 = @stdio.ucci_handle_line("isready")
  assert_eq(r2, "{\"lines\":[\"readyok\"],\"quit\":false}")
  let r3 = @stdio.ucci_handle_line("quit")
  assert_eq(r3, "{\"lines\":[\"bye\"],\"quit\":true}")
}

///|
test "Stdio referee validates legal moves, detects mate, and rejects illegal moves" {
  let init = @stdio.referee_new(
    "chess", "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1",
  )
  assert_true(init.contains("\"ok\":true"))
  assert_true(init.contains("\"outcome\":\"Ongoing\""))
  // Illegal move rejected
  let bad = @stdio.referee_step("a1a8")
  assert_true(bad.contains("\"ok\":false"))
  // Legal mate-in-1 move accepted & ends game
  let win = @stdio.referee_step("d1d8")
  assert_true(win.contains("\"ok\":true"))
  assert_true(win.contains("\"outcome\":\"WinFirst\""))
  // Gomoku referee
  let gm = @stdio.referee_new("gomoku9", "")
  assert_true(gm.contains("\"game\":\"gomoku\""))
  let gm1 = @stdio.referee_step("e5")
  assert_true(gm1.contains("\"ok\":true"))
  assert_true(gm1.contains("\"ply\":1"))
}

///|
test "Native MoonBit flagship multi-game engine handles Chess, Xiangqi, and Gomoku VCF" {
  @stdio.engine_reset("neon")
  // Chess opening book hit for Neon vs Hydrogen
  let ch_n = @stdio.engine_search_chess("", "", false, "neon", 3, 100000)
  assert_true(ch_n.contains("\"move\":\"e2e4\""))
  let ch_h = @stdio.engine_search_chess("", "", false, "hydrogen", 3, 100000)
  assert_true(ch_h.contains("\"move\":\"d2d4\""))
  // Chess forced mate search
  let ch_m = @stdio.engine_search_chess(
    "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1", "", false, "neon", 2, 100000,
  )
  assert_true(ch_m.contains("\"move\":\"d1d8\""))
  // Xiangqi opening book & tactical search
  let xq_b = @stdio.engine_search_xiangqi("", "", false, "neon", 2, 100000)
  assert_true(xq_b.contains("\"move\":\"h2e2\""))
  let xq_m = @stdio.engine_search_xiangqi(
    "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1", "", false, "neon", 2, 100000,
  )
  assert_true(xq_m.contains("\"move\":\"b0b9\""))
  // Gomoku instant center opening
  let empty81 = String::make(81, '.')
  let gm_o = @stdio.engine_search_gomoku(9, empty81, true, "neon", 2, 50000)
  assert_true(gm_o.contains("\"move\":\"e5\""))
}

///|
test "MoonBit duel tracker computes Elo, avg latency, and structured reports" {
  @stdio.duel_start("chess", "MoonBit-Neon", "PyAlphaBeta")
  @stdio.duel_record_game("A", true, 57, "checkmate", 29, 1950, 28, 4040, "")
  @stdio.duel_record_game("A", false, 46, "checkmate", 23, 1550, 23, 3320, "")
  let txt = @stdio.duel_summary_text()
  assert_true(txt.contains("MoonBit-Neon 2 - 0 - 0 PyAlphaBeta"))
  assert_true(txt.contains("+400 Elo"))
  let js = @stdio.duel_summary_json()
  assert_true(js.contains("\"elo_diff\":400"))
  assert_true(js.contains("\"a_wins\":2"))
}
