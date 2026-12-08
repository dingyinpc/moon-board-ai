///|
const MAX_PLY : Int32 = 64

///|
const HISTORY_MASK : Int32 = 1023

///|
const HISTORY_MAX : Int32 = 12000

///|
/// Configuration for the Negamax / PVS Alpha-Beta search engine.
#derive(Eq, @debug.Debug)
pub(all) struct AlphaBetaConfig {
  max_depth : Int32
  max_nodes : Int32
  use_quiescence : Bool
  max_qdepth : Int32
  tt_size_pow2 : Int32
  top_k : Int32
  use_pvs : Bool
  use_lmr : Bool
  use_aspiration : Bool
}

///|
pub fn AlphaBetaConfig::default() -> AlphaBetaConfig {
  {
    max_depth: 4,
    max_nodes: 500000,
    use_quiescence: true,
    max_qdepth: 8,
    tt_size_pow2: 15,
    top_k: 3,
    use_pvs: true,
    use_lmr: true,
    use_aspiration: true,
  }
}

///|
pub fn AlphaBetaConfig::new(
  max_depth~ : Int32 = 4,
  max_nodes~ : Int32 = 500000,
  use_quiescence~ : Bool = true,
  max_qdepth~ : Int32 = 8,
  tt_size_pow2~ : Int32 = 15,
  top_k~ : Int32 = 3,
  use_pvs~ : Bool = true,
  use_lmr~ : Bool = true,
  use_aspiration~ : Bool = true,
) -> AlphaBetaConfig {
  {
    max_depth: if max_depth < 1 {
      1
    } else if max_depth > MAX_PLY - 2 {
      MAX_PLY - 2
    } else {
      max_depth
    },
    max_nodes: if max_nodes < 0 {
      0
    } else {
      max_nodes
    },
    use_quiescence,
    max_qdepth: if max_qdepth < 0 {
      0
    } else if max_qdepth > 16 {
      16
    } else {
      max_qdepth
    },
    tt_size_pow2,
    top_k: if top_k < 1 {
      1
    } else {
      top_k
    },
    use_pvs,
    use_lmr,
    use_aspiration,
  }
}

///|
pub struct SearchCtx {
  tt : @tt.TranspositionTable
  config : AlphaBetaConfig
  mut max_nodes_limit : Int32
  mut nodes : Int32
  mut qnodes : Int32
  mut aborted : Bool
  stop_probe : () -> Bool
  killer1 : FixedArray[Int32]
  killer2 : FixedArray[Int32]
  history : FixedArray[Int32]
}

///|
fn SearchCtx::new(
  tt : @tt.TranspositionTable,
  config : AlphaBetaConfig,
  stop_probe~ : () -> Bool = fn() { false },
) -> SearchCtx {
  {
    tt,
    config,
    max_nodes_limit: config.max_nodes,
    nodes: 0,
    qnodes: 0,
    aborted: false,
    stop_probe,
    killer1: FixedArray::make(MAX_PLY, @core.NO_ACTION_RAW),
    killer2: FixedArray::make(MAX_PLY, @core.NO_ACTION_RAW),
    history: FixedArray::make(2048, 0),
  }
}

///|
fn SearchCtx::check_budget(self : SearchCtx) -> Bool {
  if self.aborted {
    return true
  }
  if (self.nodes & 255) == 0 && (self.stop_probe)() {
    self.aborted = true
    return true
  }
  if self.max_nodes_limit > 0 && self.nodes >= self.max_nodes_limit {
    self.aborted = true
    return true
  }
  false
}

///|
fn history_index(side : @core.Side, raw : Int32) -> Int32 {
  let slot = (raw ^ (raw >> 6) ^ (raw >> 12)) & HISTORY_MASK
  (side.index() << 10) | slot
}

///|
fn SearchCtx::history_score(
  self : SearchCtx,
  side : @core.Side,
  raw : Int32,
) -> Int32 {
  self.history[history_index(side, raw)]
}

///|
fn SearchCtx::record_history(
  self : SearchCtx,
  side : @core.Side,
  action : @core.Action,
  depth : Int32,
) -> Unit {
  let idx = history_index(side, action.raw())
  let bonus = depth * depth * 4
  let next = self.history[idx] + bonus
  self.history[idx] = if next > HISTORY_MAX { HISTORY_MAX } else { next }
}

///|
fn SearchCtx::record_killer(
  self : SearchCtx,
  ply : Int32,
  action : @core.Action,
) -> Unit {
  if ply < 0 || ply >= MAX_PLY {
    return
  }
  let raw = action.raw()
  if self.killer1[ply] != raw {
    self.killer2[ply] = self.killer1[ply]
    self.killer1[ply] = raw
  }
}

///|
fn terminal_score(
  outcome : @core.GameOutcome,
  side : @core.Side,
  ply : Int32,
) -> Int32? {
  match outcome {
    Ongoing => None
    Draw => Some(0)
    Win(winner) =>
      if winner == side {
        Some(@core.MATE_SCORE - ply)
      } else {
        Some(-(@core.MATE_SCORE - ply))
      }
  }
}

///|
fn[G : @core.EvaluatableGame] order_moves_with_quiet(
  game : G,
  moves : Array[@core.Action],
  tt_move : @core.Action,
  ctx : SearchCtx,
  ply : Int32,
) -> (Array[@core.Action], Array[Bool]) {
  let n = moves.length()
  let quiet_flags = Array::make(n, true)
  if n <= 1 {
    if n == 1 {
      quiet_flags[0] = @core.EvaluatableGame::move_priority(game, moves[0]) <
        50000
    }
    return (moves, quiet_flags)
  }
  let k1 = if ply >= 0 && ply < MAX_PLY {
    ctx.killer1[ply]
  } else {
    @core.NO_ACTION_RAW
  }
  let k2 = if ply >= 0 && ply < MAX_PLY {
    ctx.killer2[ply]
  } else {
    @core.NO_ACTION_RAW
  }
  let side = @core.BoardGame::side_to_move(game)
  let scores = Array::make(n, 0)
  for i in 0..<n {
    let mv = moves[i]
    let raw = mv.raw()
    if tt_move.is_valid() && raw == tt_move.raw() {
      scores[i] = 100000000
      quiet_flags[i] = false
    } else {
      let mut p = @core.EvaluatableGame::move_priority(game, mv)
      let is_q = p < 50000
      quiet_flags[i] = is_q
      if is_q {
        if raw == k1 {
          p += 20000
        } else if raw == k2 {
          p += 15000
        } else {
          p += ctx.history_score(side, raw)
        }
      }
      scores[i] = p
    }
  }
  for i in 1..<n {
    let mv = moves[i]
    let sc = scores[i]
    let qf = quiet_flags[i]
    let mut j = i - 1
    while j >= 0 && scores[j] < sc {
      moves[j + 1] = moves[j]
      scores[j + 1] = scores[j]
      quiet_flags[j + 1] = quiet_flags[j]
      j -= 1
    }
    moves[j + 1] = mv
    scores[j + 1] = sc
    quiet_flags[j + 1] = qf
  }
  (moves, quiet_flags)
}

///|
fn[G : @core.EvaluatableGame] order_moves(
  game : G,
  moves : Array[@core.Action],
  tt_move : @core.Action,
  ctx : SearchCtx,
  ply : Int32,
) -> Array[@core.Action] {
  order_moves_with_quiet(game, moves, tt_move, ctx, ply).0
}

///|
fn[G : @core.EvaluatableGame] quiescence(
  game : G,
  alpha_in : Int32,
  beta : Int32,
  ply : Int32,
  qply : Int32,
  ctx : SearchCtx,
) -> Int32 {
  ctx.nodes += 1
  ctx.qnodes += 1
  if ctx.check_budget() {
    return 0
  }
  if qply == 0 {
    match
      terminal_score(
        @core.BoardGame::outcome(game),
        @core.BoardGame::side_to_move(game),
        ply,
      ) {
      Some(s) => return s
      None => ()
    }
  }
  let stand_pat = @core.EvaluatableGame::evaluate(game)
  let mut alpha = alpha_in
  if stand_pat >= beta {
    return beta
  }
  if stand_pat > alpha {
    alpha = stand_pat
  }
  if qply >= ctx.config.max_qdepth || ply >= MAX_PLY - 1 {
    return alpha
  }
  let tactical = @core.EvaluatableGame::tactical_moves(game)
  if tactical.length() == 0 {
    return alpha
  }
  let ordered = order_moves(game, tactical, @core.Action::none(), ctx, ply)
  for i in 0..<ordered.length() {
    let mv = ordered[i]
    let child = @core.BoardGame::apply_move(game, mv)
    let score = -quiescence(child, -beta, -alpha, ply + 1, qply + 1, ctx)
    if ctx.aborted {
      return 0
    }
    if score >= beta {
      return beta
    }
    if score > alpha {
      alpha = score
    }
  }
  alpha
}

///|
fn[G : @core.EvaluatableGame] negamax(
  game : G,
  depth : Int32,
  alpha_in : Int32,
  beta_in : Int32,
  ply : Int32,
  ctx : SearchCtx,
) -> Int32 {
  if depth <= 0 || ply >= MAX_PLY - 1 {
    if ctx.config.use_quiescence {
      return quiescence(game, alpha_in, beta_in, ply, 0, ctx)
    } else {
      ctx.nodes += 1
      match
        terminal_score(
          @core.BoardGame::outcome(game),
          @core.BoardGame::side_to_move(game),
          ply,
        ) {
        Some(s) => return s
        None => return @core.EvaluatableGame::evaluate(game)
      }
    }
  }
  ctx.nodes += 1
  if ctx.check_budget() {
    return 0
  }
  let orig_alpha = alpha_in
  let mut alpha = alpha_in
  let mut beta = beta_in
  let key = @core.BoardGame::position_hash(game)
  let mut tt_move = @core.Action::none()
  match ctx.tt.probe(key) {
    Some(entry) => {
      tt_move = entry.best_action
      if ply > 0 && entry.depth >= depth {
        let tt_score = @tt.score_from_tt(entry.score, ply)
        match entry.bound {
          Exact => {
            ctx.tt.record_cutoff()
            return tt_score
          }
          Lower => if tt_score > alpha { alpha = tt_score }
          Upper => if tt_score < beta { beta = tt_score }
        }
        if alpha >= beta {
          ctx.tt.record_cutoff()
          return tt_score
        }
      }
    }
    None => ()
  }
  let moves = @core.BoardGame::legal_moves(game)
  if moves.length() == 0 {
    return match
      terminal_score(
        @core.BoardGame::outcome(game),
        @core.BoardGame::side_to_move(game),
        ply,
      ) {
      Some(s) => s
      None => 0
    }
  }
  let (ordered, quiet_flags) = order_moves_with_quiet(
    game, moves, tt_move, ctx, ply,
  )
  let side = @core.BoardGame::side_to_move(game)
  let k1 = if ply >= 0 && ply < MAX_PLY {
    ctx.killer1[ply]
  } else {
    @core.NO_ACTION_RAW
  }
  let k2 = if ply >= 0 && ply < MAX_PLY {
    ctx.killer2[ply]
  } else {
    @core.NO_ACTION_RAW
  }
  let mut best_score = -@core.INF_SCORE
  let mut best_move = ordered[0]
  for i in 0..<ordered.length() {
    let mv = ordered[i]
    let is_q = quiet_flags[i]
    let child = @core.BoardGame::apply_move(game, mv)
    let mut score = 0
    if i == 0 || !ctx.config.use_pvs {
      score = -negamax(child, depth - 1, -beta, -alpha, ply + 1, ctx)
    } else {
      let raw = mv.raw()
      let can_lmr = ctx.config.use_lmr &&
        depth >= 2 &&
        i >= 3 &&
        is_q &&
        raw != k1 &&
        raw != k2 &&
        !@core.is_mate_score(alpha)
      if can_lmr {
        let reduction = if depth >= 4 && i >= 8 { 2 } else { 1 }
        let red_depth = if depth - 1 - reduction < 0 {
          0
        } else {
          depth - 1 - reduction
        }
        score = -negamax(child, red_depth, -(alpha + 1), -alpha, ply + 1, ctx)
        if !ctx.aborted && score > alpha {
          score = -negamax(child, depth - 1, -(alpha + 1), -alpha, ply + 1, ctx)
          if !ctx.aborted && score > alpha && score < beta {
            score = -negamax(child, depth - 1, -beta, -alpha, ply + 1, ctx)
          }
        }
      } else {
        score = -negamax(child, depth - 1, -(alpha + 1), -alpha, ply + 1, ctx)
        if !ctx.aborted && score > alpha && score < beta {
          score = -negamax(child, depth - 1, -beta, -alpha, ply + 1, ctx)
        }
      }
    }
    if ctx.aborted {
      return 0
    }
    if score > best_score {
      best_score = score
      best_move = mv
    }
    if score > alpha {
      alpha = score
    }
    if alpha >= beta {
      if is_q {
        ctx.record_killer(ply, mv)
        ctx.record_history(side, mv, depth)
      }
      break
    }
  }
  let bound : @tt.Bound = if best_score <= orig_alpha {
    Upper
  } else if best_score >= beta_in {
    Lower
  } else {
    Exact
  }
  ctx.tt.store(key, depth, @tt.score_to_tt(best_score, ply), bound, best_move)
  best_score
}

///|
fn[G : @core.BoardGame] extract_pv_from_tt(
  game : G,
  first_move : @core.Action,
  tt : @tt.TranspositionTable,
  max_len : Int32,
) -> Array[@core.Action] {
  let pv : Array[@core.Action] = [first_move]
  let visited : Array[UInt64] = [@core.BoardGame::position_hash(game)]
  let mut cur = @core.BoardGame::apply_move(game, first_move)
  while pv.length() < max_len {
    if @core.BoardGame::outcome(cur).is_terminal() {
      break
    }
    let h = @core.BoardGame::position_hash(cur)
    let mut seen = false
    for v in visited {
      if v == h {
        seen = true
        break
      }
    }
    if seen {
      break
    }
    visited.push(h)
    match tt.probe(h) {
      Some(entry) =>
        if entry.best_action.is_valid() {
          let legals = @core.BoardGame::legal_moves(cur)
          let mut legal = false
          for lm in legals {
            if lm == entry.best_action {
              legal = true
              break
            }
          }
          if !legal {
            break
          }
          pv.push(entry.best_action)
          cur = @core.BoardGame::apply_move(cur, entry.best_action)
        } else {
          break
        }
      None => break
    }
  }
  pv
}

///|
fn[G : @core.BoardGame] format_pv(
  game : G,
  pv : Array[@core.Action],
) -> Array[String] {
  let out : Array[String] = []
  let mut cur = game
  for mv in pv {
    out.push(@core.BoardGame::format_move(cur, mv))
    cur = @core.BoardGame::apply_move(cur, mv)
  }
  out
}

///|
/// Stateful Alpha-Beta engine holding a reusable transposition table across turns.
pub struct AlphaBetaEngine {
  config : AlphaBetaConfig
  tt : @tt.TranspositionTable
}

///|
pub fn AlphaBetaEngine::new(
  config~ : AlphaBetaConfig = AlphaBetaConfig::default(),
) -> AlphaBetaEngine {
  { config, tt: @tt.TranspositionTable::new(size_pow2=config.tt_size_pow2), }
}

///|
pub fn AlphaBetaEngine::clear_tt(self : AlphaBetaEngine) -> Unit {
  self.tt.clear()
}

///|
/// Creates an engine view sharing the same transposition table under a new search config.
pub fn AlphaBetaEngine::with_config(
  self : AlphaBetaEngine,
  config : AlphaBetaConfig,
) -> AlphaBetaEngine {
  { config, tt: self.tt, }
}

///|
/// Probes the engine's transposition table directly for `key` (used by UCCI `probe`).
pub fn AlphaBetaEngine::probe_tt(
  self : AlphaBetaEngine,
  key : UInt64,
) -> @tt.TTEntry? {
  self.tt.probe(key)
}

///|
fn[G : @core.EvaluatableGame] search_root_window(
  game : G,
  depth : Int32,
  ordered_root : Array[@core.Action],
  alpha_in : Int32,
  beta_in : Int32,
  ctx : SearchCtx,
) -> (Array[(@core.Action, Int32)], Bool) {
  let iter_scored : Array[(@core.Action, Int32)] = []
  let mut alpha = alpha_in
  let beta = beta_in
  let mut iter_aborted = false
  for i in 0..<ordered_root.length() {
    if (ctx.stop_probe)() {
      ctx.aborted = true
      iter_aborted = true
      break
    }
    let mv = ordered_root[i]
    let child = @core.BoardGame::apply_move(game, mv)
    let mut score = 0
    if i == 0 || !ctx.config.use_pvs {
      score = -negamax(child, depth - 1, -beta, -alpha, 1, ctx)
    } else {
      score = -negamax(child, depth - 1, -(alpha + 1), -alpha, 1, ctx)
      if !ctx.aborted && score > alpha && score < beta {
        score = -negamax(child, depth - 1, -beta, -alpha, 1, ctx)
      }
    }
    if ctx.aborted {
      iter_aborted = true
      break
    }
    iter_scored.push((mv, score))
    let mut j = iter_scored.length() - 1
    while j > 0 && iter_scored[j - 1].1 < iter_scored[j].1 {
      let tmp = iter_scored[j - 1]
      iter_scored[j - 1] = iter_scored[j]
      iter_scored[j] = tmp
      j -= 1
    }
    if score > alpha {
      alpha = score
    }
    if alpha >= beta {
      break
    }
  }
  (iter_scored, iter_aborted)
}

///|
fn[G : @core.EvaluatableGame] run_depth_iteration(
  game : G,
  depth : Int32,
  ordered_root : Array[@core.Action],
  top_k : Int32,
  prev_score : Int32,
  has_prev : Bool,
  ctx : SearchCtx,
) -> (Array[(@core.Action, Int32)], Bool) {
  if top_k == 1 {
    if ctx.config.use_aspiration &&
      has_prev &&
      depth >= 4 &&
      !@core.is_mate_score(prev_score) {
      let mut delta = 60
      let mut a = prev_score - delta
      let mut b = prev_score + delta
      while delta <= 400 {
        let (scored, aborted) = search_root_window(
          game, depth, ordered_root, a, b, ctx,
        )
        if aborted {
          return (scored, true)
        }
        if scored.length() > 0 {
          let best_sc = scored[0].1
          if best_sc <= a {
            delta *= 3
            a = prev_score - delta
          } else if best_sc >= b {
            delta *= 3
            b = prev_score + delta
          } else {
            return (scored, false)
          }
        } else {
          break
        }
      }
    }
    return search_root_window(
      game,
      depth,
      ordered_root,
      -@core.INF_SCORE,
      @core.INF_SCORE,
      ctx,
    )
  }
  let iter_scored : Array[(@core.Action, Int32)] = []
  let mut iter_aborted = false
  for i in 0..<ordered_root.length() {
    if (ctx.stop_probe)() {
      ctx.aborted = true
      iter_aborted = true
      break
    }
    let mv = ordered_root[i]
    let root_alpha = if iter_scored.length() >= top_k {
      iter_scored[top_k - 1].1
    } else {
      -@core.INF_SCORE
    }
    let child = @core.BoardGame::apply_move(game, mv)
    let score = -negamax(
      child,
      depth - 1,
      -@core.INF_SCORE,
      -root_alpha,
      1,
      ctx,
    )
    if ctx.aborted {
      iter_aborted = true
      break
    }
    iter_scored.push((mv, score))
    let mut j = iter_scored.length() - 1
    while j > 0 && iter_scored[j - 1].1 < iter_scored[j].1 {
      let tmp = iter_scored[j - 1]
      iter_scored[j - 1] = iter_scored[j]
      iter_scored[j] = tmp
      j -= 1
    }
  }
  (iter_scored, iter_aborted)
}

///|
fn[G : @core.BoardGame] build_ab_result(
  game : G,
  tt : @tt.TranspositionTable,
  max_depth : Int32,
  top_k : Int32,
  completed_depth : Int32,
  last_best_action : @core.Action,
  last_best_score : Int32,
  last_top : Array[(@core.Action, Int32)],
  nodes : Int32,
  qnodes : Int32,
) -> @core.SearchResult {
  let pv = extract_pv_from_tt(game, last_best_action, tt, max_depth + 4)
  let effective_pv = if pv.length() == 0 { [last_best_action] } else { pv }
  let pv_notations = format_pv(game, effective_pv)
  let source_top = if last_top.length() == 0 {
    [(last_best_action, last_best_score)]
  } else {
    last_top
  }
  let top_moves : Array[@core.ScoredMove] = []
  let emit_count = if source_top.length() < top_k {
    source_top.length()
  } else {
    top_k
  }
  for i in 0..<emit_count {
    let (mv, sc) = source_top[i]
    let move_pv = extract_pv_from_tt(game, mv, tt, 6)
    let win_rate = score_to_win_rate(sc)
    top_moves.push(
      @core.ScoredMove::new(
        mv,
        @core.BoardGame::format_move(game, mv),
        sc,
        visits=0,
        win_rate~,
        pv=move_pv,
      ),
    )
  }
  {
    best_action: Some(last_best_action),
    best_notation: @core.BoardGame::format_move(game, last_best_action),
    score: last_best_score,
    pv: effective_pv,
    pv_notations,
    top_moves,
    stats: {
      nodes,
      qnodes,
      tt_hits: tt.hits(),
      tt_cutoffs: tt.cutoffs(),
      completed_depth,
      simulations: 0,
    },
  }
}

///|
fn filter_root_moves(
  legal : Array[@core.Action],
  allowed : Array[@core.Action]?,
) -> Array[@core.Action] {
  match allowed {
    None => legal
    Some(wanted) => {
      let out : Array[@core.Action] = []
      for mv in legal {
        let mut keep = false
        for w in wanted {
          if w == mv {
            keep = true
            break
          }
        }
        if keep {
          out.push(mv)
        }
      }
      out
    }
  }
}

///|
/// Incremental, interruptible iterative-deepening search handle.
/// Lets callers advance one depth per step or call `stop()` mid-search
/// and immediately retrieve the best move discovered so far.
pub struct IncrementalSearch[G] {
  engine : AlphaBetaEngine
  game : G
  ctx : SearchCtx
  ordered_root : Array[@core.Action]
  top_k : Int32
  is_filtered : Bool
  mate_target : Int32
  mut max_depth_limit : Int32
  mut next_depth : Int32
  mut completed_depth : Int32
  mut last_best_action : @core.Action
  mut last_best_score : Int32
  mut last_top : Array[(@core.Action, Int32)]
  mut finished : Bool
}

///|
pub fn[G : @core.EvaluatableGame] AlphaBetaEngine::start_incremental(
  self : AlphaBetaEngine,
  game : G,
  stop_probe~ : () -> Bool = fn() { false },
  root_moves_filter~ : Array[@core.Action]? = None,
  mate_target~ : Int32 = 0,
) -> IncrementalSearch[G] {
  let is_filtered = root_moves_filter is Some(_)
  if @core.BoardGame::outcome(game).is_terminal() {
    return {
      engine: self,
      game,
      ctx: SearchCtx::new(self.tt, self.config, stop_probe~),
      ordered_root: [],
      top_k: 0,
      is_filtered,
      mate_target,
      max_depth_limit: self.config.max_depth,
      next_depth: 1,
      completed_depth: 0,
      last_best_action: @core.Action::none(),
      last_best_score: 0,
      last_top: [],
      finished: true,
    }
  }
  let root_moves = filter_root_moves(
    @core.BoardGame::legal_moves(game),
    root_moves_filter,
  )
  if root_moves.length() == 0 {
    return {
      engine: self,
      game,
      ctx: SearchCtx::new(self.tt, self.config, stop_probe~),
      ordered_root: [],
      top_k: 0,
      is_filtered,
      mate_target,
      max_depth_limit: self.config.max_depth,
      next_depth: 1,
      completed_depth: 0,
      last_best_action: @core.Action::none(),
      last_best_score: 0,
      last_top: [],
      finished: true,
    }
  }
  self.tt.next_generation()
  self.tt.reset_stats()
  let ctx = SearchCtx::new(self.tt, self.config, stop_probe~)
  let ordered_root = order_moves(game, root_moves, @core.Action::none(), ctx, 0)
  let top_k = if self.config.top_k > ordered_root.length() {
    ordered_root.length()
  } else {
    self.config.top_k
  }
  {
    engine: self,
    game,
    ctx,
    ordered_root,
    top_k,
    is_filtered,
    mate_target,
    max_depth_limit: self.config.max_depth,
    next_depth: 1,
    completed_depth: 0,
    last_best_action: ordered_root[0],
    last_best_score: 0,
    last_top: [],
    finished: false,
  }
}

///|
/// Tightens depth/node limits on an active search (used for UCI/UCCI `ponderhit`
/// transitions from unbounded background pondering to a timed search budget).
pub fn[G] IncrementalSearch::update_limits(
  self : IncrementalSearch[G],
  max_depth : Int32,
  max_nodes : Int32,
) -> Unit {
  if max_depth >= 1 {
    self.max_depth_limit = max_depth
  }
  if max_nodes >= 0 {
    self.ctx.max_nodes_limit = max_nodes
  }
  if self.completed_depth >= self.max_depth_limit ||
    (self.ctx.max_nodes_limit > 0 && self.ctx.nodes >= self.ctx.max_nodes_limit) {
    self.finished = true
  }
}

///|
pub fn[G] IncrementalSearch::is_done(self : IncrementalSearch[G]) -> Bool {
  self.finished
}

///|
pub fn[G : @core.BoardGame] IncrementalSearch::current_result(
  self : IncrementalSearch[G],
) -> @core.SearchResult {
  if !self.last_best_action.is_valid() {
    return @core.SearchResult::empty()
  }
  build_ab_result(
    self.game,
    self.engine.tt,
    self.max_depth_limit,
    self.top_k,
    self.completed_depth,
    self.last_best_action,
    self.last_best_score,
    self.last_top,
    self.ctx.nodes,
    self.ctx.qnodes,
  )
}

///|
/// Advances search by one iterative-deepening depth. Returns `true` when search
/// has reached `max_depth`, forced mate, node budget, or stop condition.
pub fn[G : @core.EvaluatableGame] IncrementalSearch::step_depth(
  self : IncrementalSearch[G],
) -> Bool {
  if self.finished {
    return true
  }
  if self.next_depth > self.max_depth_limit {
    self.finished = true
    return true
  }
  let depth = self.next_depth
  let (iter_scored, iter_aborted) = run_depth_iteration(
    self.game,
    depth,
    self.ordered_root,
    self.top_k,
    self.last_best_score,
    self.completed_depth >= 2,
    self.ctx,
  )
  if iter_aborted {
    if self.completed_depth == 0 && iter_scored.length() > 0 {
      self.last_best_action = iter_scored[0].0
      self.last_best_score = iter_scored[0].1
      self.last_top = iter_scored
      self.completed_depth = 1
    }
    self.finished = true
    return true
  }
  if iter_scored.length() > 0 {
    self.completed_depth = depth
    self.last_best_action = iter_scored[0].0
    self.last_best_score = iter_scored[0].1
    self.last_top = iter_scored
    if !self.is_filtered {
      self.engine.tt.store(
        @core.BoardGame::position_hash(self.game),
        depth,
        @tt.score_to_tt(self.last_best_score, 0),
        @tt.Bound::Exact,
        self.last_best_action,
      )
    }
    if self.top_k == 1 {
      // Promote only the PV best move to index 0, keeping the rest of move ordering stable
      let best_mv = iter_scored[0].0
      let mut found_idx = -1
      for idx in 0..<self.ordered_root.length() {
        if self.ordered_root[idx] == best_mv {
          found_idx = idx
          break
        }
      }
      if found_idx > 0 {
        let mut k = found_idx
        while k > 0 {
          self.ordered_root[k] = self.ordered_root[k - 1]
          k -= 1
        }
        self.ordered_root[0] = best_mv
      }
    } else {
      for idx in 0..<iter_scored.length() {
        self.ordered_root[idx] = iter_scored[idx].0
      }
    }
    if self.mate_target > 0 {
      match @core.mate_in_moves(self.last_best_score) {
        Some(m) =>
          if m > 0 && m <= self.mate_target {
            self.finished = true
            return true
          }
        None => ()
      }
    } else if @core.is_mate_score(self.last_best_score) &&
      self.last_best_score > 0 {
      self.finished = true
      return true
    }
  }
  self.next_depth += 1
  if self.next_depth > self.max_depth_limit {
    self.finished = true
    return true
  }
  false
}

///|
/// Immediately stops the ongoing incremental search and returns the best result so far.
pub fn[G : @core.BoardGame] IncrementalSearch::stop(
  self : IncrementalSearch[G],
) -> @core.SearchResult {
  self.ctx.aborted = true
  self.finished = true
  self.current_result()
}

///|
/// Runs interruptible iterative-deepening Negamax Alpha-Beta search with Multi-PV Top-K
/// scoring, invoking `on_depth` after each completed depth and halting cleanly whenever
/// `stop_probe()` returns `true`.
pub fn[G : @core.EvaluatableGame] AlphaBetaEngine::search_interruptible(
  self : AlphaBetaEngine,
  game : G,
  stop_probe : () -> Bool,
  on_depth~ : (@core.SearchResult) -> Unit = fn(_) { () },
  root_moves_filter~ : Array[@core.Action]? = None,
  mate_target~ : Int32 = 0,
) -> @core.SearchResult {
  let sess = self.start_incremental(
    game,
    stop_probe~,
    root_moves_filter~,
    mate_target~,
  )
  while !sess.is_done() {
    let prev_depth = sess.completed_depth
    ignore(sess.step_depth())
    if sess.completed_depth > prev_depth {
      on_depth(sess.current_result())
    }
  }
  sess.current_result()
}

///|
/// Runs iterative-deepening Negamax Alpha-Beta search with Multi-PV Top-K scoring.
pub fn[G : @core.EvaluatableGame] AlphaBetaEngine::search(
  self : AlphaBetaEngine,
  game : G,
) -> @core.SearchResult {
  self.search_interruptible(game, fn() { false })
}

///|
/// Convenience stateless helper for one-shot Alpha-Beta search.
pub fn[G : @core.EvaluatableGame] search(
  game : G,
  config~ : AlphaBetaConfig = AlphaBetaConfig::default(),
) -> @core.SearchResult {
  let engine = AlphaBetaEngine::new(config~)
  engine.search(game)
}

///|
/// Maps a centipawn-like score into an approximate win probability in `[0.0, 1.0]`.
fn score_to_win_rate(score : Int32) -> Double {
  if score >= @core.MATE_THRESHOLD {
    return 1.0
  }
  if score <= -@core.MATE_THRESHOLD {
    return 0.0
  }
  let x = score.to_double() / 400.0
  let abs_x = if x < 0.0 { -x } else { x }
  0.5 + 0.5 * (x / (1.0 + abs_x))
}
