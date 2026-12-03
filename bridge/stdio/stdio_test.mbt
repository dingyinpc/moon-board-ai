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
