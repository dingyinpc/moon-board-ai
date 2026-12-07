///|
/// Configuration for deterministic UCT Monte Carlo Tree Search.
#derive(Eq, @debug.Debug)
pub(all) struct MctsConfig {
  simulations : Int32
  exploration_c : Double
  max_rollout_steps : Int32
  seed : UInt64
  top_k : Int32
}

///|
pub fn MctsConfig::default() -> MctsConfig {
  {
    simulations: 400,
    exploration_c: 1.4142135623730951,
    max_rollout_steps: 120,
    seed: 0xC0FFEE123456789UL,
    top_k: 3,
  }
}

///|
pub fn MctsConfig::new(
  simulations~ : Int32 = 400,
  exploration_c~ : Double = 1.4142135623730951,
  max_rollout_steps~ : Int32 = 120,
  seed~ : UInt64 = 0xC0FFEE123456789UL,
  top_k~ : Int32 = 3,
) -> MctsConfig {
  {
    simulations: if simulations < 1 {
      1
    } else {
      simulations
    },
    exploration_c: if exploration_c < 0.0 {
      0.0
    } else {
      exploration_c
    },
    max_rollout_steps: if max_rollout_steps < 1 {
      1
    } else {
      max_rollout_steps
    },
    seed,
    top_k: if top_k < 1 {
      1
    } else {
      top_k
    },
  }
}

///|
priv struct MctsNode[G] {
  state : G
  parent : Int32
  action : @core.Action
  actor : @core.Side
  untried : Array[@core.Action]
  children : Array[Int32]
  mut visits : Int32
  mut wins : Double
}

///|
fn[G : @core.BoardGame] MctsNode::new(
  state : G,
  parent : Int32,
  action : @core.Action,
  actor : @core.Side,
) -> MctsNode[G] {
  let untried = if @core.BoardGame::outcome(state).is_terminal() {
    []
  } else {
    @core.BoardGame::legal_moves(state)
  }
  { state, parent, action, actor, untried, children: [], visits: 0, wins: 0.0, }
}

///|
fn[G] select_uct_child(
  nodes : Array[MctsNode[G]],
  node_idx : Int32,
  exploration_c : Double,
) -> Int32 {
  let parent_visits = nodes[node_idx].visits.to_double()
  let log_parent = @math.ln(
    if parent_visits < 1.0 {
      1.0
    } else {
      parent_visits
    },
  )
  let children = nodes[node_idx].children
  let mut best_child = children[0]
  let mut best_uct = -1.0e18
  for cid in children {
    let child = nodes[cid]
    let uct = if child.visits == 0 {
      1.0e18
    } else {
      let v = child.visits.to_double()
      child.wins / v + exploration_c * (log_parent / v).sqrt()
    }
    if uct > best_uct {
      best_uct = uct
      best_child = cid
    }
  }
  best_child
}

///|
fn[G : @core.BoardGame] rollout(
  start : G,
  max_steps : Int32,
  rng : @core.Rng,
) -> @core.GameOutcome {
  let mut cur = start
  let mut steps = 0
  while steps < max_steps {
    let out = @core.BoardGame::outcome(cur)
    if out.is_terminal() {
      return out
    }
    let moves = @core.BoardGame::legal_moves(cur)
    if moves.length() == 0 {
      return @core.GameOutcome::Draw
    }
    let pick = moves[rng.next_int(moves.length())]
    cur = @core.BoardGame::apply_move(cur, pick)
    steps += 1
  }
  @core.BoardGame::outcome(cur)
}

///|
fn outcome_unit_reward(
  outcome : @core.GameOutcome,
  perspective : @core.Side,
) -> Double {
  match outcome {
    Win(winner) => if winner == perspective { 1.0 } else { 0.0 }
    Draw | Ongoing => 0.5
  }
}

///|
fn[G] extract_mcts_pv(
  nodes : Array[MctsNode[G]],
  start_child_idx : Int32,
  max_len : Int32,
) -> Array[@core.Action] {
  let pv : Array[@core.Action] = [nodes[start_child_idx].action]
  let mut cur_idx = start_child_idx
  while pv.length() < max_len && nodes[cur_idx].children.length() > 0 {
    let mut best_cid = nodes[cur_idx].children[0]
    let mut best_v = -1
    for cid in nodes[cur_idx].children {
      if nodes[cid].visits > best_v {
        best_v = nodes[cid].visits
        best_cid = cid
      }
    }
    if best_v <= 0 {
      break
    }
    pv.push(nodes[best_cid].action)
    cur_idx = best_cid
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
fn filter_mcts_root(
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
/// Runs interruptible deterministic UCT Monte Carlo Tree Search, halting cleanly
/// when `stop_probe()` returns `true` and returning the highest-visit candidate so far.
pub fn[G : @core.BoardGame] search_interruptible(
  game : G,
  stop_probe : () -> Bool,
  config~ : MctsConfig = MctsConfig::default(),
  root_moves_filter~ : Array[@core.Action]? = None,
) -> @core.SearchResult {
  if @core.BoardGame::outcome(game).is_terminal() {
    return @core.SearchResult::empty()
  }
  let root_moves = filter_mcts_root(
    @core.BoardGame::legal_moves(game),
    root_moves_filter,
  )
  if root_moves.length() == 0 {
    return @core.SearchResult::empty()
  }
  let rng = @core.Rng::new(config.seed)
  let root_side = @core.BoardGame::side_to_move(game)
  let root_node : MctsNode[G] = {
    state: game,
    parent: -1,
    action: @core.Action::none(),
    actor: root_side.opposite(),
    untried: root_moves.copy(),
    children: [],
    visits: 0,
    wins: 0.0,
  }
  let nodes : Array[MctsNode[G]] = [root_node]
  let mut sims_done = 0
  for sim in 0..<config.simulations {
    if (sim & 31) == 0 && stop_probe() {
      break
    }
    sims_done += 1
    // 1. Selection
    let mut node_idx = 0
    while nodes[node_idx].untried.length() == 0 &&
          nodes[node_idx].children.length() > 0 {
      node_idx = select_uct_child(nodes, node_idx, config.exploration_c)
    }
    // 2. Expansion
    if nodes[node_idx].untried.length() > 0 {
      let untried = nodes[node_idx].untried
      let pick_i = rng.next_int(untried.length())
      let last_i = untried.length() - 1
      let action = untried[pick_i]
      untried[pick_i] = untried[last_i]
      ignore(untried.pop())
      let actor = @core.BoardGame::side_to_move(nodes[node_idx].state)
      let next_state = @core.BoardGame::apply_move(
        nodes[node_idx].state,
        action,
      )
      let child_idx = nodes.length()
      nodes.push(MctsNode::new(next_state, node_idx, action, actor))
      nodes[node_idx].children.push(child_idx)
      node_idx = child_idx
    }
    // 3. Simulation (Rollout)
    let outcome = rollout(nodes[node_idx].state, config.max_rollout_steps, rng)
    // 4. Backpropagation
    let mut cur = node_idx
    while cur >= 0 {
      nodes[cur].visits += 1
      nodes[cur].wins += outcome_unit_reward(outcome, nodes[cur].actor)
      cur = nodes[cur].parent
    }
  }
  let root_children = nodes[0].children
  if root_children.length() == 0 {
    let fallback = root_moves[0]
    let notation = @core.BoardGame::format_move(game, fallback)
    return {
      best_action: Some(fallback),
      best_notation: notation,
      score: 0,
      pv: [fallback],
      pv_notations: [notation],
      top_moves: [@core.ScoredMove::new(fallback, notation, 0)],
      stats: {
        nodes: nodes.length(),
        qnodes: 0,
        tt_hits: 0,
        tt_cutoffs: 0,
        completed_depth: 0,
        simulations: sims_done,
      },
    }
  }
  // Sort root children descending by visits, tie-breaking by win rate
  let sorted = root_children.copy()
  for i in 1..<sorted.length() {
    let cid = sorted[i]
    let cv = nodes[cid].visits
    let cw = if cv > 0 { nodes[cid].wins / cv.to_double() } else { 0.0 }
    let mut j = i - 1
    while j >= 0 {
      let pv_id = sorted[j]
      let pvv = nodes[pv_id].visits
      let pvw = if pvv > 0 { nodes[pv_id].wins / pvv.to_double() } else { 0.0 }
      if pvv < cv || (pvv == cv && pvw < cw) {
        sorted[j + 1] = sorted[j]
        j -= 1
      } else {
        break
      }
    }
    sorted[j + 1] = cid
  }
  let best_cid = sorted[0]
  let best_node = nodes[best_cid]
  let best_win_rate = if best_node.visits > 0 {
    best_node.wins / best_node.visits.to_double()
  } else {
    0.5
  }
  let best_score = ((best_win_rate - 0.5) * 1000.0).to_int()
  let pv = extract_mcts_pv(nodes, best_cid, 12)
  let pv_notations = format_pv(game, pv)
  let emit_k = if config.top_k < sorted.length() {
    config.top_k
  } else {
    sorted.length()
  }
  let top_moves : Array[@core.ScoredMove] = []
  for i in 0..<emit_k {
    let cid = sorted[i]
    let child = nodes[cid]
    let wr = if child.visits > 0 {
      child.wins / child.visits.to_double()
    } else {
      0.5
    }
    let sc = ((wr - 0.5) * 1000.0).to_int()
    let child_pv = extract_mcts_pv(nodes, cid, 6)
    top_moves.push(
      @core.ScoredMove::new(
        child.action,
        @core.BoardGame::format_move(game, child.action),
        sc,
        visits=child.visits,
        win_rate=wr,
        pv=child_pv,
      ),
    )
  }
  {
    best_action: Some(best_node.action),
    best_notation: @core.BoardGame::format_move(game, best_node.action),
    score: best_score,
    pv,
    pv_notations,
    top_moves,
    stats: {
      nodes: nodes.length(),
      qnodes: 0,
      tt_hits: 0,
      tt_cutoffs: 0,
      completed_depth: pv.length(),
      simulations: sims_done,
    },
  }
}

///|
/// Runs deterministic UCT Monte Carlo Tree Search on any `@core.BoardGame`.
pub fn[G : @core.BoardGame] search(
  game : G,
  config~ : MctsConfig = MctsConfig::default(),
) -> @core.SearchResult {
  search_interruptible(game, fn() { false }, config~)
}
