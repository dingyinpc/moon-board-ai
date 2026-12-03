///|
/// Deterministic XorShift64* pseudo-random number generator.
/// Guarantees reproducible MCTS rollouts, Zobrist tables, and Arena benchmarks
/// across wasm, wasm-gc, js, and native backends.
#derive(Eq, @debug.Debug)
pub struct Rng {
  mut state : UInt64
}

///|
/// Creates a new deterministic PRNG. A zero seed is remapped to a fixed non-zero constant.
pub fn Rng::new(seed : UInt64) -> Rng {
  let initial = if seed == 0UL { 0x9E3779B97F4A7C15UL } else { seed }
  { state: initial, }
}

///|
/// Generates the next 64-bit unsigned integer.
pub fn Rng::next_u64(self : Rng) -> UInt64 {
  let mut x = self.state
  x = x ^ (x >> 12)
  x = x ^ (x << 25)
  x = x ^ (x >> 27)
  self.state = x
  x * 0x2545F4914F6CDD1DUL
}

///|
/// Generates a uniformly distributed integer in `[0, bound)`.
/// Returns `0` when `bound <= 1`.
pub fn Rng::next_int(self : Rng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  let v = self.next_u64()
  (v % bound.to_uint64()).to_int()
}

///|
/// Generates a double in `[0.0, 1.0)`.
pub fn Rng::next_double(self : Rng) -> Double {
  let top53 = self.next_u64() >> 11
  top53.to_double() / 9007199254740992.0
}
