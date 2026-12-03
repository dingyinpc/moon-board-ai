///|
/// Bound type stored in a transposition table entry.
#derive(Eq, @debug.Debug)
pub(all) enum Bound {
  Exact
  Lower
  Upper
}

///|
/// Single entry stored in the transposition table.
#derive(Eq, @debug.Debug)
pub(all) struct TTEntry {
  key : UInt64
  depth : Int32
  score : Int32
  bound : Bound
  best_action : @core.Action
  generation : Int32
}

///|
/// Fixed-capacity power-of-two transposition table with depth-preferred + age replacement.
pub struct TranspositionTable {
  mask : UInt64
  entries : FixedArray[TTEntry?]
  mut generation : Int32
  mut hits : Int32
  mut cutoffs : Int32
  mut writes : Int32
}

///|
/// Creates a transposition table with `2^size_pow2` slots (clamped to `[8, 22]`).
pub fn TranspositionTable::new(size_pow2~ : Int32 = 16) -> TranspositionTable {
  let pow = if size_pow2 < 8 {
    8
  } else if size_pow2 > 22 {
    22
  } else {
    size_pow2
  }
  let cap = 1 << pow
  let entries : FixedArray[TTEntry?] = FixedArray::make(cap, None)
  {
    mask: (cap - 1).to_uint64(),
    entries,
    generation: 0,
    hits: 0,
    cutoffs: 0,
    writes: 0,
  }
}

///|
/// Returns the fixed slot capacity of the table.
pub fn TranspositionTable::capacity(self : TranspositionTable) -> Int32 {
  self.entries.length()
}

///|
/// Advances the search generation counter (called at the start of a new root search).
pub fn TranspositionTable::next_generation(self : TranspositionTable) -> Unit {
  self.generation += 1
}

///|
/// Resets all entries and counters.
pub fn TranspositionTable::clear(self : TranspositionTable) -> Unit {
  for i in 0..<self.entries.length() {
    self.entries[i] = None
  }
  self.generation = 0
  self.hits = 0
  self.cutoffs = 0
  self.writes = 0
}

///|
/// Resets search telemetry counters without clearing cached entries.
pub fn TranspositionTable::reset_stats(self : TranspositionTable) -> Unit {
  self.hits = 0
  self.cutoffs = 0
}

///|
pub fn TranspositionTable::hits(self : TranspositionTable) -> Int32 {
  self.hits
}

///|
pub fn TranspositionTable::cutoffs(self : TranspositionTable) -> Int32 {
  self.cutoffs
}

///|
pub fn TranspositionTable::record_cutoff(self : TranspositionTable) -> Unit {
  self.cutoffs += 1
}

///|
pub fn TranspositionTable::writes(self : TranspositionTable) -> Int32 {
  self.writes
}

///|
/// Normalizes a mate score from root-relative to node-relative before storing in TT.
pub fn score_to_tt(score : Int32, ply : Int32) -> Int32 {
  if score >= @core.MATE_THRESHOLD {
    score + ply
  } else if score <= -@core.MATE_THRESHOLD {
    score - ply
  } else {
    score
  }
}

///|
/// Restores a mate score from node-relative back to root-relative when reading from TT.
pub fn score_from_tt(score : Int32, ply : Int32) -> Int32 {
  if score >= @core.MATE_THRESHOLD {
    score - ply
  } else if score <= -@core.MATE_THRESHOLD {
    score + ply
  } else {
    score
  }
}

///|
/// Probes the table for an exact key match.
pub fn TranspositionTable::probe(
  self : TranspositionTable,
  key : UInt64,
) -> TTEntry? {
  let idx = (key & self.mask).to_int()
  match self.entries[idx] {
    Some(entry) =>
      if entry.key == key {
        self.hits += 1
        Some(entry)
      } else {
        None
      }
    None => None
  }
}

///|
/// Stores a search result using depth-preferred replacement within the same generation
/// and unconditional replacement of stale-generation entries.
pub fn TranspositionTable::store(
  self : TranspositionTable,
  key : UInt64,
  depth : Int32,
  score : Int32,
  bound : Bound,
  best_action : @core.Action,
) -> Unit {
  let idx = (key & self.mask).to_int()
  let should_replace = match self.entries[idx] {
    None => true
    Some(existing) =>
      existing.key == key ||
      existing.generation != self.generation ||
      depth >= existing.depth
  }
  if should_replace {
    self.entries[idx] = Some({
      key,
      depth,
      score,
      bound,
      best_action,
      generation: self.generation,
    })
    self.writes += 1
  }
}
