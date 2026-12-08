///|
/// Shared deterministic Zobrist table supporting up to 15x15 Gomoku boards.
let gomoku_zobrist : @tt.ZobristTable = @tt.ZobristTable::new(
  225,
  2,
  seed=0x60A0C0E013572468UL,
)

///|
/// Immutable Gomoku (Five-in-a-Row) board state supporting configurable sizes `9..=15`.
/// `First` plays Black (`X`), `Second` plays White (`O`).
#derive(Eq, @debug.Debug)
pub struct GomokuGame {
  size : Int32
  cells : FixedArray[Int32] // 0 = empty, 1 = First (Black), 2 = Second (White)
  turn : @core.Side
  last_move : Int32
  stone_count : Int32
  cached_outcome : @core.GameOutcome
  hash : UInt64
  candidate_radius : Int32
}

///|
/// Creates an empty Gomoku board (default `15x15`, `candidate_radius = 2`).
pub fn GomokuGame::new(
  size~ : Int32 = 15,
  candidate_radius~ : Int32 = 2,
) -> GomokuGame {
  let s = if size < 5 { 5 } else if size > 15 { 15 } else { size }
  let r = if candidate_radius < 0 { 0 } else { candidate_radius }
  {
    size: s,
    cells: FixedArray::make(s * s, 0),
    turn: First,
    last_move: -1,
    stone_count: 0,
    cached_outcome: Ongoing,
    hash: 0UL,
    candidate_radius: r,
  }
}

///|
/// Reconstructs a `GomokuGame` directly from a flat string of length `size * size`
/// (`'X'` / `'x'` = First/Black, `'O'` / `'o'` = Second/White, anything else = empty).
pub fn GomokuGame::from_cells(
  size : Int32,
  cells_str : String,
  turn : @core.Side,
  candidate_radius~ : Int32 = 2,
) -> GomokuGame {
  let s = if size < 5 { 5 } else if size > 15 { 15 } else { size }
  let r = if candidate_radius < 0 { 0 } else { candidate_radius }
  let n = s * s
  let cells = FixedArray::make(n, 0)
  let mut count = 0
  let mut hash = 0UL
  let chars = cells_str.to_array()
  let limit = if chars.length() < n { chars.length() } else { n }
  for i in 0..<limit {
    let ch = chars[i]
    if ch == 'X' || ch == 'x' {
      cells[i] = 1
      count += 1
      hash = gomoku_zobrist.toggle_piece(hash, i, 0)
    } else if ch == 'O' || ch == 'o' {
      cells[i] = 2
      count += 1
      hash = gomoku_zobrist.toggle_piece(hash, i, 1)
    }
  }
  if turn == Second {
    hash = gomoku_zobrist.toggle_side(hash)
  }
  let mut out : @core.GameOutcome = Ongoing
  for idx in 0..<n {
    let st = cells[idx]
    if st != 0 && check_five_at(cells, s, idx / s, idx % s, st) {
      out = if st == 1 { Win(First) } else { Win(Second) }
      break
    }
  }
  if out == Ongoing && count >= n {
    out = Draw
  }
  {
    size: s,
    cells,
    turn,
    last_move: -1,
    stone_count: count,
    cached_outcome: out,
    hash,
    candidate_radius: r,
  }
}

///|
pub fn GomokuGame::board_size(self : GomokuGame) -> Int32 {
  self.size
}

///|
pub fn GomokuGame::stone_count(self : GomokuGame) -> Int32 {
  self.stone_count
}

///|
pub fn GomokuGame::cell_at(
  self : GomokuGame,
  row : Int32,
  col : Int32,
) -> Int32 {
  if row < 0 || row >= self.size || col < 0 || col >= self.size {
    return -1
  }
  self.cells[row * self.size + col]
}

///|
pub fn GomokuGame::encode_move(
  self : GomokuGame,
  row : Int32,
  col : Int32,
) -> @core.Action {
  @core.Action::new(row * self.size + col)
}

///|
pub fn GomokuGame::decode_move(
  self : GomokuGame,
  action : @core.Action,
) -> (Int32, Int32) {
  let raw = action.raw()
  (raw / self.size, raw % self.size)
}

///|
fn side_stone(side : @core.Side) -> Int32 {
  match side {
    First => 1
    Second => 2
  }
}

///|
fn check_five_at(
  cells : FixedArray[Int32],
  size : Int32,
  row : Int32,
  col : Int32,
  stone : Int32,
) -> Bool {
  let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
  for dir in dirs {
    let (dr, dc) = dir
    let mut count = 1
    let mut r = row + dr
    let mut c = col + dc
    while r >= 0 &&
          r < size &&
          c >= 0 &&
          c < size &&
          cells[r * size + c] == stone {
      count += 1
      r += dr
      c += dc
    }
    r = row - dr
    c = col - dc
    while r >= 0 &&
          r < size &&
          c >= 0 &&
          c < size &&
          cells[r * size + c] == stone {
      count += 1
      r -= dr
      c -= dc
    }
    if count >= 5 {
      return true
    }
  }
  false
}

///|
pub fn GomokuGame::outcome(self : GomokuGame) -> @core.GameOutcome {
  self.cached_outcome
}

///|
pub fn GomokuGame::side_to_move(self : GomokuGame) -> @core.Side {
  self.turn
}

///|
pub fn GomokuGame::position_hash(self : GomokuGame) -> UInt64 {
  self.hash
}

///|
/// Applies a stone placement and updates Zobrist hash & win/draw status incrementally.
pub fn GomokuGame::apply_move(
  self : GomokuGame,
  action : @core.Action,
) -> GomokuGame {
  let idx = action.raw()
  let n = self.size * self.size
  if idx < 0 ||
    idx >= n ||
    self.cells[idx] != 0 ||
    self.cached_outcome.is_terminal() {
    return self
  }
  let next_cells = FixedArray::make(n, 0)
  for i in 0..<n {
    next_cells[i] = self.cells[i]
  }
  let stone = side_stone(self.turn)
  next_cells[idx] = stone
  let row = idx / self.size
  let col = idx % self.size
  let next_count = self.stone_count + 1
  let next_outcome : @core.GameOutcome = if check_five_at(
      next_cells,
      self.size,
      row,
      col,
      stone,
    ) {
    Win(self.turn)
  } else if next_count >= n {
    Draw
  } else {
    Ongoing
  }
  let next_hash = gomoku_zobrist.toggle_side(
    gomoku_zobrist.toggle_piece(self.hash, idx, self.turn.index()),
  )
  {
    size: self.size,
    cells: next_cells,
    turn: self.turn.opposite(),
    last_move: idx,
    stone_count: next_count,
    cached_outcome: next_outcome,
    hash: next_hash,
    candidate_radius: self.candidate_radius,
  }
}

///|
/// Generates candidate legal moves within `candidate_radius` of existing stones
/// (or all empty cells when `candidate_radius == 0`).
pub fn GomokuGame::legal_moves(self : GomokuGame) -> Array[@core.Action] {
  let out : Array[@core.Action] = []
  if self.cached_outcome.is_terminal() {
    return out
  }
  let s = self.size
  if self.candidate_radius == 0 {
    for i in 0..<(s * s) {
      if self.cells[i] == 0 {
        out.push(@core.Action::new(i))
      }
    }
    return out
  }
  if self.stone_count == 0 {
    let mid = s / 2
    let lo = if mid - 1 < 0 { 0 } else { mid - 1 }
    let hi = if mid + 1 >= s { s - 1 } else { mid + 1 }
    // Center first for strong opening bias
    out.push(@core.Action::new(mid * s + mid))
    for r in lo..<=hi {
      for c in lo..<=hi {
        if !(r == mid && c == mid) {
          out.push(@core.Action::new(r * s + c))
        }
      }
    }
    return out
  }
  let mark = FixedArray::make(s * s, false)
  let rad = self.candidate_radius
  for r in 0..<s {
    for c in 0..<s {
      if self.cells[r * s + c] != 0 {
        let r0 = if r - rad < 0 { 0 } else { r - rad }
        let r1 = if r + rad >= s { s - 1 } else { r + rad }
        let c0 = if c - rad < 0 { 0 } else { c - rad }
        let c1 = if c + rad >= s { s - 1 } else { c + rad }
        for nr in r0..<=r1 {
          for nc in c0..<=c1 {
            let idx = nr * s + nc
            if self.cells[idx] == 0 && !mark[idx] {
              mark[idx] = true
              out.push(@core.Action::new(idx))
            }
          }
        }
      }
    }
  }
  out
}

///|
/// Formats an action into algebraic board coordinates (e.g. `h8` for center of 15x15).
pub fn GomokuGame::format_move(
  self : GomokuGame,
  action : @core.Action,
) -> String {
  let (row, col) = self.decode_move(action)
  let col_char = Int32::unsafe_to_char('a'.to_int() + col)
  let rank = self.size - row
  "\{col_char}\{rank}"
}

///|
/// Parses algebraic board coordinates like `"h8"` or `"H8"` into a valid action.
pub fn GomokuGame::parse_move(
  self : GomokuGame,
  text : String,
) -> @core.Action? {
  let s = text.trim()
  if s.length() < 2 || s.length() > 3 {
    return None
  }
  let chars = s.to_array()
  let c0 = chars[0].to_int()
  let col = if c0 >= 'a'.to_int() && c0 <= 'z'.to_int() {
    c0 - 'a'.to_int()
  } else if c0 >= 'A'.to_int() && c0 <= 'Z'.to_int() {
    c0 - 'A'.to_int()
  } else {
    return None
  }
  if col < 0 || col >= self.size {
    return None
  }
  let mut rank = 0
  for i in 1..<chars.length() {
    let d = chars[i].to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      return None
    }
    rank = rank * 10 + d
  }
  if rank < 1 || rank > self.size {
    return None
  }
  let row = self.size - rank
  let idx = row * self.size + col
  if self.cells[idx] != 0 || self.cached_outcome.is_terminal() {
    return None
  }
  Some(@core.Action::new(idx))
}

///|
/// Renders an ASCII Gomoku board with coordinates (`X` = Black/First, `O` = White/Second).
pub fn GomokuGame::render(self : GomokuGame) -> String {
  let buf = StringBuilder()
  let s = self.size
  for r in 0..<s {
    let rank = s - r
    if rank < 10 {
      buf.write_string(" ")
    }
    buf.write_string("\{rank} ")
    for c in 0..<s {
      let v = self.cells[r * s + c]
      let idx = r * s + c
      let ch = if v == 1 {
        if idx == self.last_move {
          "X"
        } else {
          "x"
        }
      } else if v == 2 {
        if idx == self.last_move {
          "O"
        } else {
          "o"
        }
      } else {
        "."
      }
      buf.write_string(ch)
      if c + 1 < s {
        buf.write_string(" ")
      }
    }
    buf.write_string("\n")
  }
  buf.write_string("   ")
  for c in 0..<s {
    let ch = Int32::unsafe_to_char('a'.to_int() + c)
    buf.write_char(ch)
    if c + 1 < s {
      buf.write_string(" ")
    }
  }
  buf.write_string("\n")
  buf.to_string()
}

///|
pub impl @core.BoardGame for GomokuGame with fn game_name(_self) {
  "gomoku"
}

///|
pub impl @core.BoardGame for GomokuGame with fn side_to_move(self) {
  self.side_to_move()
}

///|
pub impl @core.BoardGame for GomokuGame with fn legal_moves(self) {
  self.legal_moves()
}

///|
pub impl @core.BoardGame for GomokuGame with fn apply_move(self, action) {
  self.apply_move(action)
}

///|
pub impl @core.BoardGame for GomokuGame with fn outcome(self) {
  self.outcome()
}

///|
pub impl @core.BoardGame for GomokuGame with fn position_hash(self) {
  self.position_hash()
}

///|
pub impl @core.BoardGame for GomokuGame with fn format_move(self, action) {
  self.format_move(action)
}

///|
pub impl @core.BoardGame for GomokuGame with fn parse_move(self, text) {
  self.parse_move(text)
}

///|
pub impl @core.BoardGame for GomokuGame with fn render(self) {
  self.render()
}
