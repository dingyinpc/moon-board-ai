///|
fn pct_int(num : Int32, den : Int32) -> Int32 {
  if den <= 0 {
    0
  } else {
    num * 100 / den
  }
}

///|
fn json_escape(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    if ch == '"' {
      buf.write_string("\\\"")
    } else if ch == '\\' {
      buf.write_string("\\\\")
    } else if ch == '\n' {
      buf.write_string("\\n")
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
/// Formats a head-to-head match summary as a GitHub-flavored Markdown report.
pub fn MatchStats::to_markdown(self : MatchStats) -> String {
  let total = self.total_games()
  let score_pct = (self.a_score_rate() * 100.0).to_int()
  let first_pct = pct_int(self.first_mover_wins, total)
  let elo = self.elo_diff()
  let elo_str = if elo >= 0 { "+\{elo}" } else { "\{elo}" }
  let buf = StringBuilder()
  buf.write_string(
    "### Arena Match: \{self.player_a} vs \{self.player_b} (\{self.game_name})\n\n",
  )
  buf.write_string("| Metric | Value |\n| :--- | :--- |\n")
  buf.write_string(
    "| Games | \{total} (W=\{self.a_wins} / D=\{self.draws} / L=\{self.b_wins}) |\n",
  )
  buf.write_string(
    "| \{self.player_a} Score | \{score_pct}% (Est. Elo Δ: \{elo_str}) |\n",
  )
  buf.write_string(
    "| First-Mover Wins | \{self.first_mover_wins}/\{total} (\{first_pct}%) |\n",
  )
  buf.write_string("| Avg Plies / Game | \{self.avg_plies()} |\n")
  buf.write_string(
    "| Avg Nodes / Move | \{self.player_a}: \{self.a_avg_nodes()}, \{self.player_b}: \{self.b_avg_nodes()} |\n",
  )
  buf.to_string()
}

///|
/// Formats a complete round-robin tournament report as GitHub-flavored Markdown tables.
pub fn TournamentReport::to_markdown(self : TournamentReport) -> String {
  let buf = StringBuilder()
  buf.write_string("## Arena Round-Robin Report (\{self.game_name})\n\n")
  buf.write_string("### Standings\n\n")
  buf.write_string(
    "| Rank | Engine | Games | W | D | L | Score% | Avg Nodes/Move |\n",
  )
  buf.write_string("| :-: | :--- | :-: | :-: | :-: | :-: | :-: | :-: |\n")
  for i in 0..<self.standings.length() {
    let row = self.standings[i]
    let pct = pct_int(row.points_x2, row.games * 2)
    buf.write_string(
      "| \{i + 1} | \{row.name} | \{row.games} | \{row.wins} | \{row.draws} | \{row.losses} | \{pct}% | \{row.avg_nodes} |\n",
    )
  }
  buf.write_string("\n### Pairwise Matches\n\n")
  buf.write_string(
    "| Matchup | W-D-L | Est. Elo Δ | Avg Plies | Avg Nodes (A / B) |\n",
  )
  buf.write_string("| :--- | :-: | :-: | :-: | :-: |\n")
  for m in self.matches {
    let elo = m.elo_diff()
    let elo_str = if elo >= 0 { "+\{elo}" } else { "\{elo}" }
    buf.write_string(
      "| \{m.player_a} vs \{m.player_b} | \{m.a_wins}-\{m.draws}-\{m.b_wins} | \{elo_str} | \{m.avg_plies()} | \{m.a_avg_nodes()} / \{m.b_avg_nodes()} |\n",
    )
  }
  buf.to_string()
}

///|
/// Serializes a tournament report into a compact JSON string for dashboards and automation.
pub fn TournamentReport::to_json(self : TournamentReport) -> String {
  let buf = StringBuilder()
  buf.write_string(
    "{\"game\":\"\{json_escape(self.game_name)}\",\"standings\":[",
  )
  for i in 0..<self.standings.length() {
    if i > 0 {
      buf.write_string(",")
    }
    let row = self.standings[i]
    buf.write_string(
      "{\"name\":\"\{json_escape(row.name)}\",\"games\":\{row.games},\"wins\":\{row.wins},\"draws\":\{row.draws},\"losses\":\{row.losses},\"points_x2\":\{row.points_x2},\"avg_nodes\":\{row.avg_nodes}}",
    )
  }
  buf.write_string("],\"matches\":[")
  for i in 0..<self.matches.length() {
    if i > 0 {
      buf.write_string(",")
    }
    let m = self.matches[i]
    buf.write_string(
      "{\"player_a\":\"\{json_escape(m.player_a)}\",\"player_b\":\"\{json_escape(m.player_b)}\",\"a_wins\":\{m.a_wins},\"draws\":\{m.draws},\"b_wins\":\{m.b_wins},\"elo_diff\":\{m.elo_diff()},\"avg_plies\":\{m.avg_plies()}}",
    )
  }
  buf.write_string("]}")
  buf.to_string()
}
