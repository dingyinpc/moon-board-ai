///|
/// Pure MoonBit AI-vs-AI match tracker, Elo estimator, and Markdown/JSON report formatter.
/// Used by `bin/moon-duel.mjs` to replace the legacy Python `tools/ai_duel.py` referee.

///|
priv struct DuelGameRecord {
  index : Int32
  first_name : String
  second_name : String
  winner : String // "A" | "B" | "Draw"
  plies : Int32
  reason : String
  forfeit_by : String
}

///|
priv struct DuelTracker {
  game : String
  name_a : String
  name_b : String
  mut a_wins : Int32
  mut b_wins : Int32
  mut draws : Int32
  mut first_wins : Int32
  mut a_forfeits : Int32
  mut b_forfeits : Int32
  mut a_moves : Int32
  mut b_moves : Int32
  mut a_ms : Int32
  mut b_ms : Int32
  mut total_plies : Int32
  records : Array[DuelGameRecord]
}

///|
let duel_tracker : Ref[DuelTracker] = Ref({
  game: "chess",
  name_a: "Bot-A",
  name_b: "Bot-B",
  a_wins: 0,
  b_wins: 0,
  draws: 0,
  first_wins: 0,
  a_forfeits: 0,
  b_forfeits: 0,
  a_moves: 0,
  b_moves: 0,
  a_ms: 0,
  b_ms: 0,
  total_plies: 0,
  records: [],
})

///|
/// Starts a fresh head-to-head duel series in MoonBit.
#export_name("duel_start")
pub fn duel_start(game : String, name_a : String, name_b : String) -> Unit {
  duel_tracker.val = {
    game,
    name_a,
    name_b,
    a_wins: 0,
    b_wins: 0,
    draws: 0,
    first_wins: 0,
    a_forfeits: 0,
    b_forfeits: 0,
    a_moves: 0,
    b_moves: 0,
    a_ms: 0,
    b_ms: 0,
    total_plies: 0,
    records: [],
  }
}

///|
/// Records one completed duel game and updates cumulative W/D/L, Elo & latency stats.
#export_name("duel_record_game")
pub fn duel_record_game(
  winner : String,
  a_is_first : Bool,
  plies : Int32,
  reason : String,
  a_moves : Int32,
  a_ms : Int32,
  b_moves : Int32,
  b_ms : Int32,
  forfeit_by : String,
) -> Unit {
  let t = duel_tracker.val
  let w = winner.trim().to_owned()
  if w == "A" {
    t.a_wins += 1
    if a_is_first {
      t.first_wins += 1
    }
  } else if w == "B" {
    t.b_wins += 1
    if !a_is_first {
      t.first_wins += 1
    }
  } else {
    t.draws += 1
  }
  if forfeit_by == "A" {
    t.a_forfeits += 1
  } else if forfeit_by == "B" {
    t.b_forfeits += 1
  }
  t.a_moves += a_moves
  t.a_ms += a_ms
  t.b_moves += b_moves
  t.b_ms += b_ms
  t.total_plies += plies
  let first_name = if a_is_first { t.name_a } else { t.name_b }
  let second_name = if a_is_first { t.name_b } else { t.name_a }
  t.records.push({
    index: t.records.length() + 1,
    first_name,
    second_name,
    winner: w,
    plies,
    reason,
    forfeit_by,
  })
}

///|
fn calc_elo_diff(wins : Int32, draws : Int32, total : Int32) -> Int32 {
  if total <= 0 {
    return 0
  }
  let s = (wins.to_double() + 0.5 * draws.to_double()) / total.to_double()
  if s >= 0.999 {
    return 400
  }
  if s <= 0.001 {
    return -400
  }
  let ratio = 1.0 / s - 1.0
  let raw = -400.0 * @math.ln(ratio) / 2.302585092994046
  if raw > 400.0 {
    400
  } else if raw < -400.0 {
    -400
  } else {
    raw.to_int()
  }
}

///|
fn avg_tenth_str(total_ms : Int32, moves : Int32) -> String {
  if moves <= 0 {
    return "0.0"
  }
  let tenths = (total_ms * 10 + moves / 2) / moves
  let whole = tenths / 10
  let frac = tenths % 10
  "\{whole}.\{frac}"
}

///|
/// Returns a human-readable summary & Elo report for the recorded duel series.
#export_name("duel_summary_text")
pub fn duel_summary_text() -> String {
  let t = duel_tracker.val
  let total = t.a_wins + t.b_wins + t.draws
  let elo = calc_elo_diff(t.a_wins, t.draws, total)
  let elo_str = if elo >= 0 { "+\{elo}" } else { "\{elo}" }
  let a_pct = if total == 0 {
    0
  } else {
    ((t.a_wins.to_double() + 0.5 * t.draws.to_double()) *
    100.0 /
    total.to_double()).to_int()
  }
  let avg_plies = if total == 0 { 0 } else { t.total_plies / total }
  let a_avg = avg_tenth_str(t.a_ms, t.a_moves)
  let b_avg = avg_tenth_str(t.b_ms, t.b_moves)

  let b = StringBuilder()
  b.write_string(
    "============================================================\n",
  )
  b.write_string("moon-board-ai | MoonBit Duel Referee Summary (\{t.game})\n")
  b.write_string(
    "============================================================\n",
  )
  b.write_string(
    "Matchup     : \{t.name_a} vs \{t.name_b} (\{total} games, avg \{avg_plies} plies)\n",
  )
  b.write_string(
    "Score (W-D-L): \{t.name_a} \{t.a_wins} - \{t.draws} - \{t.b_wins} \{t.name_b} (\{a_pct}%)\n",
  )
  b.write_string("Estimated Elo: \{t.name_a} \{elo_str} Elo vs \{t.name_b}\n")
  b.write_string(
    "Avg Time/Move: \{t.name_a} \{a_avg} ms (\{t.a_moves} moves) | \{t.name_b} \{b_avg} ms (\{t.b_moves} moves)\n",
  )
  b.write_string(
    "Forfeits     : \{t.name_a}=\{t.a_forfeits} | \{t.name_b}=\{t.b_forfeits} | First-mover wins=\{t.first_wins}/\{total}\n",
  )
  b.write_string(
    "------------------------------------------------------------\n",
  )
  for rec in t.records {
    let win_label = if rec.winner == "A" {
      "\{t.name_a} WIN"
    } else if rec.winner == "B" {
      "\{t.name_b} WIN"
    } else {
      "DRAW"
    }
    let ff = if rec.forfeit_by.length() > 0 {
      ", forfeit=\{rec.forfeit_by}"
    } else {
      ""
    }
    b.write_string(
      "  Game #\{rec.index}: [1st] \{rec.first_name} vs [2nd] \{rec.second_name} => \{win_label} (\{rec.plies} plies, \{rec.reason}\{ff})\n",
    )
  }
  b.write_string("============================================================")
  b.to_string()
}

///|
/// Returns the duel series report as structured JSON.
#export_name("duel_summary_json")
pub fn duel_summary_json() -> String {
  let t = duel_tracker.val
  let total = t.a_wins + t.b_wins + t.draws
  let elo = calc_elo_diff(t.a_wins, t.draws, total)
  "{\"game\":\"\{escape_json(t.game)}\",\"name_a\":\"\{escape_json(t.name_a)}\",\"name_b\":\"\{escape_json(t.name_b)}\",\"games\":\{total},\"a_wins\":\{t.a_wins},\"b_wins\":\{t.b_wins},\"draws\":\{t.draws},\"elo_diff\":\{elo},\"a_forfeits\":\{t.a_forfeits},\"b_forfeits\":\{t.b_forfeits},\"a_moves\":\{t.a_moves},\"a_ms\":\{t.a_ms},\"b_moves\":\{t.b_moves},\"b_ms\":\{t.b_ms},\"first_wins\":\{t.first_wins}}"
}
