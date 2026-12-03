///|
test "Stdio bridge encodes UCI and UCCI replies cleanly as JSON" {
  let r1 = @stdio.uci_handle_line("isready")
  assert_eq(r1, "{\"lines\":[\"readyok\"],\"quit\":false}")
  let r2 = @stdio.ucci_handle_line("isready")
  assert_eq(r2, "{\"lines\":[\"readyok\"],\"quit\":false}")
  let r3 = @stdio.ucci_handle_line("quit")
  assert_eq(r3, "{\"lines\":[\"bye\"],\"quit\":true}")
}
