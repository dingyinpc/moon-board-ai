// Bespoke high-craft Vector SVG pieces for moon-board-ai:
// - Standard Staunton Chess pieces (ivory-gold White & obsidian-silver Black with 3D shading)
// - Carved beveled wooden Xiangqi medallions (traditional calligraphy & dual-ring engraving)
// - 3D glossy Slate & Shell Gomoku stones

export const CHESS_NAMES = {
  K: "White King", Q: "White Queen", R: "White Rook", B: "White Bishop", N: "White Knight", P: "White Pawn",
  k: "Black King", q: "Black Queen", r: "Black Rook", b: "Black Bishop", n: "Black Knight", p: "Black Pawn",
};

export const XIANGQI_HANZI = {
  K: "帥", A: "仕", B: "相", N: "傌", R: "俥", C: "炮", P: "兵",
  k: "將", a: "士", b: "象", n: "馬", r: "車", c: "砲", p: "卒",
};

// Shared SVG <defs> injected once into document for lush metallic/ivory/wood gradients
export function createSharedSvgDefs() {
  return `
  <svg width="0" height="0" style="position:absolute;pointer-events:none" aria-hidden="true">
    <defs>
      <linearGradient id="chess-white-fill" x1="0%" y1="0%" x2="100%" y2="100%">
        <stop offset="0%" stop-color="#fffdf8" />
        <stop offset="55%" stop-color="#f5ecd8" />
        <stop offset="100%" stop-color="#d8c7a3" />
      </linearGradient>
      <linearGradient id="chess-black-fill" x1="0%" y1="0%" x2="100%" y2="100%">
        <stop offset="0%" stop-color="#4b5563" />
        <stop offset="45%" stop-color="#1f2430" />
        <stop offset="100%" stop-color="#0b0e14" />
      </linearGradient>
      <radialGradient id="xq-wood-face" cx="35%" cy="28%" r="72%">
        <stop offset="0%" stop-color="#fff9eb" />
        <stop offset="55%" stop-color="#f2ddb4" />
        <stop offset="88%" stop-color="#d9b77c" />
        <stop offset="100%" stop-color="#b98e4c" />
      </radialGradient>
      <radialGradient id="xq-wood-rim" cx="50%" cy="50%" r="55%">
        <stop offset="70%" stop-color="#9e6d32" />
        <stop offset="100%" stop-color="#6b441a" />
      </radialGradient>
      <radialGradient id="stone-black-grad" cx="32%" cy="28%" r="70%">
        <stop offset="0%" stop-color="#6b7280" />
        <stop offset="30%" stop-color="#272d38" />
        <stop offset="75%" stop-color="#0e121a" />
        <stop offset="100%" stop-color="#04060a" />
      </radialGradient>
      <radialGradient id="stone-white-grad" cx="32%" cy="28%" r="70%">
        <stop offset="0%" stop-color="#ffffff" />
        <stop offset="55%" stop-color="#f1f0ea" />
        <stop offset="88%" stop-color="#d6d2c4" />
        <stop offset="100%" stop-color="#b0aa96" />
      </radialGradient>
    </defs>
  </svg>`;
}

// High-craft Staunton Chess SVG geometry (45x45 viewBox)
export function renderChessPieceSvg(code) {
  const isWhite = code === code.toUpperCase();
  const kind = code.toLowerCase();
  const fill = isWhite ? "url(#chess-white-fill)" : "url(#chess-black-fill)";
  const stroke = isWhite ? "#2c241b" : "#0b0e14";
  const accent = isWhite ? "#6e5a42" : "#cbd5e1";

  let body = "";
  if (kind === "k") {
    body = `
      <path d="M22.5 11.63V6M20 8h5" stroke="${stroke}" stroke-width="2" stroke-linecap="round"/>
      <path d="M22.5 25s4.5-7.5 3-10.5c0 0-1-2.5-3-2.5s-3 2.5-3 2.5c-1.5 3 3 10.5 3 10.5" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M11.5 37c5.5 3.5 15.5 3.5 21 0v-7s9-4.5 6-10.5c-4-6.5-13.5-3.5-16 4V27v-3.5c-3.5-7.5-13-10.5-16-4-3 6 5 10 5 10V37z" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M11.5 30c5.5-3 15.5-3 21 0M11.5 33.5c5.5-3 15.5-3 21 0M11.5 37c5.5-3 15.5-3 21 0" fill="none" stroke="${accent}" stroke-width="1.35" stroke-linecap="round"/>
    `;
  } else if (kind === "q") {
    body = `
      <circle cx="6" cy="12" r="2.6" fill="${fill}" stroke="${stroke}" stroke-width="1.4"/>
      <circle cx="14" cy="9" r="2.6" fill="${fill}" stroke="${stroke}" stroke-width="1.4"/>
      <circle cx="22.5" cy="8" r="2.6" fill="${fill}" stroke="${stroke}" stroke-width="1.4"/>
      <circle cx="31" cy="9" r="2.6" fill="${fill}" stroke="${stroke}" stroke-width="1.4"/>
      <circle cx="39" cy="12" r="2.6" fill="${fill}" stroke="${stroke}" stroke-width="1.4"/>
      <path d="M9 26c8.5-1.5 21-1.5 27 0l2.5-12.5L31 25l-.3-14.1-5.2 13.6-3-14.5-3 14.5-5.2-13.6L14 25 6.5 13.5 9 26z" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M9 26c0 2 1.5 2 2.5 4 1 1.5 1 1 .5 3.5-1.5 1-1.5 2.5-1.5 2.5-1.5 1.5.5 2.5.5 2.5 6.5 1 16.5 1 23 0 0 0 1.5-1 0-2.5 0 0 .5-1.5-1-2.5-.5-2.5-.5-2 .5-3.5 1-2 2.5-2 2.5-4-8.5-1.5-18.5-1.5-27 0z" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M11.5 30c3.5-1 18.5-1 22 0M12 33.5c6-1 15-1 21 0" fill="none" stroke="${accent}" stroke-width="1.35" stroke-linecap="round"/>
    `;
  } else if (kind === "r") {
    body = `
      <path d="M9 39h27v-3H9v3zM12 36v-4h21v4H12zM11 14V9h4v2h5V9h5v2h5V9h4v5" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M34 14l-3 3H14l-3-3" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M31 17v12.5H14V17" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M31 29.5l1.5 2.5h-20l1.5-2.5" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M11 14h23M14 17h17M14 29.5h17M12 35.5h21" fill="none" stroke="${accent}" stroke-width="1.2"/>
    `;
  } else if (kind === "b") {
    body = `
      <path d="M9 36c3.39-.97 10.11.43 13.5-2 3.39 2.43 10.11 1.03 13.5 2 0 0 1.65.54 3 2-.68.97-1.65.99-3 .5-3.39-.97-10.11.46-13.5-1-3.39 1.46-10.11.03-13.5 1-1.354.49-2.323.47-3-.5 1.354-1.94 3-2 3-2z" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M15 32c2.5 2.5 12.5 2.5 15 0 .5-1.5 0-2 0-2 0-2.5-2.5-4-2.5-4 5.5-1.5 6-11.5-5-15.5-11 4-10.5 14-5 15.5 0 0-2.5 1.5-2.5 4 0 0-.5.5 0 2z" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <circle cx="22.5" cy="8" r="2.5" fill="${fill}" stroke="${stroke}" stroke-width="1.5"/>
      <path d="M17.5 26h10M15 30h15m-7.5-14.5v5M20 18h5" fill="none" stroke="${accent}" stroke-width="1.4" stroke-linecap="round"/>
    `;
  } else if (kind === "n") {
    body = `
      <path d="M22 10c10.5 1 16.5 8 16 29H15c0-9 10-6.5 8-21" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <path d="M24 18c.38 2.91-5.55 7.37-8 9-3 2-2.82 4.34-5 4-1.042-.94 1.41-3.04 0-3-1 0 .19 1.23-1 2-1 0-4.003 1-4-4 0-2 6-12 6-12s1.89-1.9 2-3.5c-.73-.994-.5-2-.5-3 1-1 3 2.5 3 2.5h2s.78-1.992 2.5-3c1 0 1 3 1 3" fill="${fill}" stroke="${stroke}" stroke-width="1.5" stroke-linejoin="round"/>
      <circle cx="9.5" cy="25.5" r="0.8" fill="${accent}"/>
      <ellipse cx="14.9" cy="15.8" rx="0.8" ry="1.5" transform="rotate(30 14.9 15.8)" fill="${accent}"/>
      <path d="M24.55 10.4l-.45 1.45.5.15c3.15 1 5.65 2.49 7.9 6.75S35.75 29.06 35.25 39l-.05.5h2.25l.05-.5c.5-10.06-.88-16.85-3.25-21.34-2.37-4.49-5.79-6.64-9.19-7.16l-.51-.1z" fill="${accent}" opacity="0.35"/>
    `;
  } else {
    // Pawn
    body = `
      <path d="M22.5 9c-2.21 0-4 1.79-4 4 0 .89.29 1.71.78 2.38C17.33 16.5 16 18.59 16 21c0 2.03.94 3.84 2.41 5.03-3 1.06-7.41 5.55-7.41 13.47h23c0-7.92-4.41-12.41-7.41-13.47 1.47-1.19 2.41-3 2.41-5.03 0-2.41-1.33-4.5-3.28-5.62.49-.67.78-1.49.78-2.38 0-2.21-1.79-4-4-4z" fill="${fill}" stroke="${stroke}" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/>
      <path d="M14.5 36.5h16" fill="none" stroke="${accent}" stroke-width="1.2" stroke-linecap="round" opacity="0.65"/>
    `;
  }

  return `<svg class="chess-piece-svg ${isWhite ? "white" : "black"}" viewBox="0 0 45 45" aria-label="${CHESS_NAMES[code] || code}">${body}</svg>`;
}

// Carved dual-ring beveled wooden Xiangqi token SVG (64x64 viewBox)
export function renderXiangqiPieceSvg(code) {
  const isRed = code === code.toUpperCase();
  const hanzi = XIANGQI_HANZI[code] || code;
  const ink = isRed ? "#b81d18" : "#151a24";
  const ring = isRed ? "#a31814" : "#222938";

  return `
  <svg class="xq-piece-svg ${isRed ? "red" : "black"}" viewBox="0 0 64 64" aria-label="${hanzi}">
    <!-- 3D wooden disc thickness shadow -->
    <circle cx="32" cy="35" r="28" fill="rgba(42,22,6,0.45)" />
    <!-- Beveled wood rim -->
    <circle cx="32" cy="32" r="28" fill="url(#xq-wood-rim)" />
    <!-- Top polished wood face -->
    <circle cx="32" cy="30.5" r="25.5" fill="url(#xq-wood-face)" />
    <!-- Outer engraved ring -->
    <circle cx="32" cy="30.5" r="22.8" fill="none" stroke="${ring}" stroke-width="1.9" opacity="0.92" />
    <!-- Inner fine engraved ring -->
    <circle cx="32" cy="30.5" r="19.6" fill="none" stroke="${ring}" stroke-width="0.9" stroke-dasharray="2.5 1.5" opacity="0.55" />
    <!-- Specular crescent highlight -->
    <path d="M16 19 A 22 22 0 0 1 46 16" fill="none" stroke="rgba(255,255,255,0.55)" stroke-width="1.8" stroke-linecap="round" />
    <!-- Traditional Calligraphy Character -->
    <text x="32" y="39.5" text-anchor="middle" fill="${ink}" font-family="'KaiTi','STKaiti','Kaiti SC','Songti SC',serif" font-size="27" font-weight="800">${hanzi}</text>
  </svg>`;
}

// 3D Slate & Shell Gomoku stone SVG
export function renderGomokuStoneSvg(code, isLast = false) {
  const isBlack = code === "X";
  const grad = isBlack ? "url(#stone-black-grad)" : "url(#stone-white-grad)";
  const lastRing = isLast
    ? `<circle cx="32" cy="32" r="9" fill="none" stroke="${isBlack ? "#f59e0b" : "#dc2626"}" stroke-width="3.2" />`
    : "";
  return `
  <svg class="gm-stone-svg ${isBlack ? "black" : "white"}" viewBox="0 0 64 64">
    <ellipse cx="34" cy="36" rx="26" ry="25" fill="rgba(0,0,0,0.36)" />
    <circle cx="32" cy="32" r="26" fill="${grad}" stroke="${isBlack ? "#05070c" : "#a39c88"}" stroke-width="1.2" />
    <ellipse cx="23" cy="21" rx="8" ry="5" transform="rotate(-28 23 21)" fill="rgba(255,255,255,${isBlack ? "0.26" : "0.68"})" />
    ${lastRing}
  </svg>`;
}
