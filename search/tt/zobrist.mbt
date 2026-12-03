///|
/// Generic deterministic Zobrist hash table for board games with `num_squares` cells
/// and `num_pieces` distinct piece/color states per cell.
pub struct ZobristTable {
  num_squares : Int32
  num_pieces : Int32
  keys : FixedArray[UInt64]
  side_to_move_key : UInt64
}

///|
/// Creates a reproducible Zobrist hash table using `@core.Rng`.
pub fn ZobristTable::new(
  num_squares : Int32,
  num_pieces : Int32,
  seed~ : UInt64 = 0x517CC1B727220A95UL,
) -> ZobristTable {
  let sq = if num_squares < 1 { 1 } else { num_squares }
  let pk = if num_pieces < 1 { 1 } else { num_pieces }
  let rng = @core.Rng::new(seed)
  let total = sq * pk
  let keys = FixedArray::make(total, 0UL)
  for i in 0..<total {
    keys[i] = rng.next_u64()
  }
  let side_to_move_key = rng.next_u64()
  { num_squares: sq, num_pieces: pk, keys, side_to_move_key, }
}

///|
/// Returns the Zobrist key for placing `piece_idx` at `square_idx`.
/// Returns `0UL` if either index is out of range.
pub fn ZobristTable::piece_key(
  self : ZobristTable,
  square_idx : Int32,
  piece_idx : Int32,
) -> UInt64 {
  if square_idx < 0 ||
    square_idx >= self.num_squares ||
    piece_idx < 0 ||
    piece_idx >= self.num_pieces {
    return 0UL
  }
  self.keys[square_idx * self.num_pieces + piece_idx]
}

///|
/// Returns the side-to-move Zobrist key.
pub fn ZobristTable::side_key(self : ZobristTable) -> UInt64 {
  self.side_to_move_key
}

///|
/// Incrementally toggles a piece at `square_idx` in an existing Zobrist hash.
pub fn ZobristTable::toggle_piece(
  self : ZobristTable,
  hash : UInt64,
  square_idx : Int32,
  piece_idx : Int32,
) -> UInt64 {
  hash ^ self.piece_key(square_idx, piece_idx)
}

///|
/// Incrementally flips the side-to-move bit in an existing Zobrist hash.
pub fn ZobristTable::toggle_side(self : ZobristTable, hash : UInt64) -> UInt64 {
  hash ^ self.side_to_move_key
}
