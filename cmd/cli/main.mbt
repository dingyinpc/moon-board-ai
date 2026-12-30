///|
fn format_score(score : Int32) -> String {
  match @core.mate_in_moves(score) {
    Some(m) => if m > 0 { "Mate in +\{m}" } else { "Mated in \{m}" }
    None => "\{score} cp"
  }
}

///|
fn print_search_report(title : String, res : @core.SearchResult) -> Unit {
  println("=== \{title} ===")
  println("Best Move : \{res.best_notation} (\{format_score(res.score)})")
  let pv_buf = StringBuilder()
  for i in 0..<res.pv_notations.length() {
    if i > 0 {
      pv_buf.write_string(" ")
    }
    pv_buf.write_string(res.pv_notations[i])
  }
  println("PV Line   : \{pv_buf.to_string()}")
  println(
    "Stats     : depth=\{res.stats.completed_depth}, nodes=\{res.stats.nodes}, qnodes=\{res.stats.qnodes}, tt_hits=\{res.stats.tt_hits}, tt_cutoffs=\{res.stats.tt_cutoffs}, sims=\{res.stats.simulations}",
  )
  println("Top-K Candidates:")
  for i in 0..<res.top_moves.length() {
    let m = res.top_moves[i]
    println(
      "  #\{i + 1} \{m.notation}  score=\{format_score(m.score)}  visits=\{m.visits}",
    )
  }
  println("")
}

///|
fn parse_int_arg(s : String, fallback : Int32) -> Int32 {
  if s.length() == 0 {
    return fallback
  }
  let mut val = 0
  for ch in s {
    let d = ch.to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      return fallback
    }
    val = val * 10 + d
  }
  if val < 1 {
    fallback
  } else {
    val
  }
}

///|
fn run_chess_showcase() -> Unit {
  println("moon-board-ai | International Chess Showcase\n")
  let m2_fen = "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1"
  match @chess.ChessGame::from_fen(m2_fen) {
    Ok(g) => {
      println(g.render())
      let res = @board_ai.search_best(
        g,
        @board_ai.alphabeta_engine(max_depth=4, top_k=3),
      )
      print_search_report("Chess Forced Mate-in-2 (FEN: \{m2_fen})", res)
    }
    Err(e) => println("FEN error: \{e}")
  }
  let trap_fen = "4k3/8/2p5/3p4/3Q4/8/8/4K3 w - - 0 1"
  match @chess.ChessGame::from_fen(trap_fen) {
    Ok(g) => {
      let res = @board_ai.search_best(
        g,
        @board_ai.alphabeta_engine(max_depth=2, top_k=3),
      )
      print_search_report("Chess Quiescence Trap Avoidance (depth=2)", res)
    }
    Err(e) => println("FEN error: \{e}")
  }
}

///|
fn run_xiangqi_showcase() -> Unit {
  println("moon-board-ai | Chinese Chess (Xiangqi) Showcase\n")
  let mate_fen = "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1"
  match @xiangqi.XiangqiGame::from_fen(mate_fen) {
    Ok(g) => {
      println(g.render())
      let res = @board_ai.search_best(
        g,
        @board_ai.alphabeta_engine(max_depth=2, top_k=3),
      )
      match res.best_action {
        Some(act) => println("Chinese Notation: \{g.format_move_chinese(act)}")
        None => ()
      }
      print_search_report("Xiangqi Double-Rook Mate-in-1", res)
    }
    Err(e) => println("Xiangqi FEN error: \{e}")
  }
}

///|
fn run_gomoku_showcase() -> Unit {
  println("moon-board-ai | Gomoku 15x15 Showcase\n")
  let session = @board_ai.new_gomoku_session(size=15)
  let opening = ["h8", "h9", "i8", "i9", "j8", "j9"]
  for mv in opening {
    ignore(session.play_notation(mv))
  }
  println(session.current().render())
  let hint_ab = session.hint(@board_ai.alphabeta_engine(max_depth=2, top_k=3))
  print_search_report("Gomoku AlphaBeta(d=2) Top-3 Hints", hint_ab)
  let hint_mcts = session.hint(
    @board_ai.mcts_engine(simulations=80, max_rollout_steps=30, seed=7UL),
  )
  print_search_report("Gomoku MCTS(80 sims) Top-3 Hints", hint_mcts)
  ignore(session.ai_move_by_difficulty(@sdk.Difficulty::Hard))
  println("After AI Move (\{session.ply_count()} plies played):")
  println(session.current().render())
}

///|
fn run_fen_analyzer(fen : String, depth : Int32) -> Unit {
  match @chess.ChessGame::from_fen(fen) {
    Ok(g) => {
      println(g.render())
      println("FEN: \{g.to_fen()}\n")
      let res = @board_ai.search_best(
        g,
        @board_ai.alphabeta_engine(max_depth=depth, top_k=3),
      )
      print_search_report("Chess FEN Analysis (depth=\{depth})", res)
    }
    Err(e) => println("Invalid Chess FEN: \{e}")
  }
}

///|
fn run_xfen_analyzer(fen : String, depth : Int32) -> Unit {
  match @xiangqi.XiangqiGame::from_fen(fen) {
    Ok(g) => {
      println(g.render())
      println("XiangqiFEN: \{g.to_fen()}\n")
      let res = @board_ai.search_best(
        g,
        @board_ai.alphabeta_engine(max_depth=depth, top_k=3),
      )
      match res.best_action {
        Some(act) => println("Chinese Notation: \{g.format_move_chinese(act)}")
        None => ()
      }
      print_search_report("Xiangqi FEN Analysis (depth=\{depth})", res)
    }
    Err(e) => println("Invalid Xiangqi FEN: \{e}")
  }
}

///|
fn run_uci_demo() -> Unit {
  println("moon-board-ai | UCI (April 2006) Protocol Transcript\n")
  let uci = @board_ai.new_uci_session(default_depth=2)
  let script = [
    "uci", "isready", "position fen 6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1", "go depth 3 searchmoves d1d7 g1f1",
    "go depth 2",
  ]
  for cmd in script {
    println("> \{cmd}")
    let (lines, _) = uci.handle_line(cmd)
    for out in lines {
      println("< \{out}")
    }
  }
  println("> position startpos moves e2e4 c7c5")
  ignore(uci.handle_line("position startpos moves e2e4 c7c5"))
  println("> go infinite")
  ignore(uci.begin_line("go infinite"))
  let (d1, _) = uci.step_search()
  for out in d1 {
    println("< \{out}")
  }
  let (d2, _) = uci.step_search()
  for out in d2 {
    println("< \{out}")
  }
  println("> isready")
  for out in uci.handle_line("isready").0 {
    println("< \{out}")
  }
  println("> stop")
  for out in uci.handle_line("stop").0 {
    println("< \{out}")
  }
  println("> quit")
  ignore(uci.handle_line("quit"))
  println("")
}

///|
fn run_ucci_demo() -> Unit {
  println("moon-board-ai | UCCI (v3.0) Protocol Transcript\n")
  let ucci = @board_ai.new_ucci_session(default_depth=2)
  let script = [
    "ucci", "isready", "position startpos", "go depth 2 searchmoves b2e2 c3c4", "go depth 2",
    "probe startpos", "position fen 3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1", "go depth 2",
  ]
  for cmd in script {
    println("> \{cmd}")
    let (lines, _) = ucci.handle_line(cmd)
    for out in lines {
      println("< \{out}")
    }
  }
  println("> position startpos moves h2e2 h9g7")
  ignore(ucci.handle_line("position startpos moves h2e2 h9g7"))
  println("> go infinite")
  ignore(ucci.begin_line("go infinite"))
  let (d1, _) = ucci.step_search()
  for out in d1 {
    println("< \{out}")
  }
  let (d2, _) = ucci.step_search()
  for out in d2 {
    println("< \{out}")
  }
  println("> isready")
  for out in ucci.handle_line("isready").0 {
    println("< \{out}")
  }
  println("> stop")
  for out in ucci.handle_line("stop").0 {
    println("< \{out}")
  }
  println("> quit")
  for out in ucci.handle_line("quit").0 {
    println("< \{out}")
  }
  println("")
}

///|
fn run_arena_demo() -> Unit {
  println("moon-board-ai | Multi-Algorithm Arena Round-Robin (9x9 Gomoku)\n")
  let competitors : Array[@arena.NamedEngine] = [
    @arena.NamedEngine::new(
      "AlphaBeta-d2",
      @board_ai.alphabeta_engine(max_depth=2, use_quiescence=false, top_k=1),
    ),
    @arena.NamedEngine::new(
      "MCTS-40",
      @board_ai.mcts_engine(simulations=40, max_rollout_steps=20, seed=7UL),
    ),
    @arena.NamedEngine::new("Greedy", @board_ai.greedy_engine(top_k=1)),
    @arena.NamedEngine::new("Random", @board_ai.random_engine(seed=11UL)),
  ]
  let report = @board_ai.run_arena(
    @gomoku.GomokuGame::new(size=9),
    competitors,
    games_per_pair=2,
    swap_sides=true,
    max_plies=45,
  )
  println(report.to_markdown())
}

///|
fn run_bench_demo() -> Unit {
  println(
    "moon-board-ai | Native MoonBit PVS + Aspiration + LMR + History Benchmark\n",
  )
  let positions : Array[(String, String, Int32)] = [
    (
      "Sicilian Open (d=4)", "r1bqkbnr/pp1ppppp/2n5/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3",
      4,
    ),
    (
      "Middlegame Queen's Gambit (d=4)", "r1bqk2r/pp2bppp/2n1pn2/2pp4/3P4/2NBPN2/PPP2PPP/R1BQK2R w KQkq - 2 7",
      4,
    ),
    ("Forced Mate-in-2 (d=4)", "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1", 4),
  ]
  println(
    "| Position | Plain AB Nodes | PVS+LMR+History Nodes | Node Reduction | Best Move |",
  )
  println("| :--- | ---: | ---: | ---: | :---: |")
  for item in positions {
    let (label, fen, d) = item
    let g = @chess.ChessGame::from_fen(fen).unwrap()
    let plain = @alphabeta.search(
      g,
      config=@alphabeta.AlphaBetaConfig::new(
        max_depth=d,
        max_nodes=800000,
        top_k=1,
        use_pvs=false,
        use_lmr=false,
        use_aspiration=false,
      ),
    )
    let pvs = @alphabeta.search(
      g,
      config=@alphabeta.AlphaBetaConfig::new(
        max_depth=d,
        max_nodes=800000,
        top_k=1,
        use_pvs=true,
        use_lmr=true,
        use_aspiration=true,
      ),
    )
    let saved_str = if plain.stats.nodes > 0 {
      let pct = (plain.stats.nodes - pvs.stats.nodes) * 100 / plain.stats.nodes
      if pct >= 0 {
        "-\{pct}%"
      } else {
        "+\{-pct}%"
      }
    } else {
      "0%"
    }
    println(
      "| \{label} | \{plain.stats.nodes} | \{pvs.stats.nodes} | \{saved_str} | `\{pvs.best_notation}` |",
    )
  }
  println("")
}

///|
// Node puts both the runtime and the script path before user arguments.
#cfg(target="js")
const COMMAND_INDEX = 2

///|
#cfg(not(target="js"))
const COMMAND_INDEX = 1

///|
fn main {
  let args = @env.args()
  if args.length() <= COMMAND_INDEX {
    run_chess_showcase()
    run_xiangqi_showcase()
    run_gomoku_showcase()
    run_arena_demo()
    return
  }
  let command = args[COMMAND_INDEX:]
  match command[0] {
    "chess" => run_chess_showcase()
    "xiangqi" => run_xiangqi_showcase()
    "gomoku" => run_gomoku_showcase()
    "uci-demo" => run_uci_demo()
    "ucci-demo" => run_ucci_demo()
    "arena" => run_arena_demo()
    "bench" => run_bench_demo()
    "fen" =>
      if command.length() >= 2 {
        let depth = if command.length() >= 3 {
          parse_int_arg(command[2], 3)
        } else {
          3
        }
        run_fen_analyzer(command[1], depth)
      } else {
        println("Usage: moon run cmd/cli -- fen \"<FEN>\" [depth]")
      }
    "xfen" =>
      if command.length() >= 2 {
        let depth = if command.length() >= 3 {
          parse_int_arg(command[2], 3)
        } else {
          3
        }
        run_xfen_analyzer(command[1], depth)
      } else {
        println("Usage: moon run cmd/cli -- xfen \"<XiangqiFEN>\" [depth]")
      }
    _ => {
      println("moon-board-ai CLI")
      println("Commands:")
      println(
        "  moon run cmd/cli                         Run full multi-game & Arena showcase",
      )
      println(
        "  moon run cmd/cli -- chess                Run Chess tactical showcase",
      )
      println(
        "  moon run cmd/cli -- xiangqi              Run Xiangqi tactical showcase",
      )
      println(
        "  moon run cmd/cli -- gomoku               Run Gomoku AI showcase",
      )
      println(
        "  moon run cmd/cli -- arena                Run 4-algorithm Arena benchmark",
      )
      println(
        "  moon run cmd/cli -- bench                Run Plain AB vs PVS+LMR+History benchmark",
      )
      println(
        "  moon run cmd/cli -- fen \"<FEN>\" [d]      Analyze an International Chess FEN",
      )
      println(
        "  moon run cmd/cli -- xfen \"<XFEN>\" [d]    Analyze a Chinese Chess FEN",
      )
      println(
        "  moon run cmd/cli -- uci-demo             Run UCI protocol transcript",
      )
      println(
        "  moon run cmd/cli -- ucci-demo            Run UCCI protocol transcript",
      )
    }
  }
}
