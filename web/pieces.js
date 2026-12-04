// Original Vector SVG pieces for moon-board-ai (MIT License, Copyright (c) 2026 dingyi NPC)
// - Original 64x64 architectural Staunton Chess pieces (ivory-gold White & obsidian-silver Black)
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

function chessPedestal(halfWidth, fill, stroke, accent) {
  const x1 = 32 - halfWidth;
  const w = halfWidth * 2;
  const bx1 = x1 + 3;
  const bx2 = x1 + w - 3;
  const tx1 = x1 + 6;
  const tx2 = x1 + w - 6;
  return `
    <path d="M${bx1} 49 L${tx1} 43.5 L${tx2} 43.5 L${bx2} 49 Z" fill="${fill}" stroke="${stroke}" stroke-width="1.9" stroke-linejoin="round" />
    <rect x="${x1}" y="48.5" width="${w}" height="6.5" rx="2.6" fill="${fill}" stroke="${stroke}" stroke-width="1.9" />
    <line x1="${x1 + 3.5}" y1="51.75" x2="${x1 + w - 3.5}" y2="51.75" stroke="${accent}" stroke-width="1.35" stroke-linecap="round" opacity="0.85" />
  `;
}

// Original architectural Staunton Chess SVG geometry (64x64 viewBox)
export function renderChessPieceSvg(code) {
  const isWhite = code === code.toUpperCase();
  const kind = code.toLowerCase();
  const fill = isWhite ? "url(#chess-white-fill)" : "url(#chess-black-fill)";
  const stroke = isWhite ? "#2c241b" : "#0b0e14";
  const accent = isWhite ? "#7c6548" : "#cbd5e1";

  let body = "";
  if (kind === "k") {
    body = `
      <rect x="30.2" y="5.5" width="3.6" height="10" rx="1.2" fill="${fill}" stroke="${stroke}" stroke-width="1.6" />
      <rect x="26.5" y="8.2" width="11" height="3.4" rx="1.2" fill="${fill}" stroke="${stroke}" stroke-width="1.6" />
      <path d="M18.5 43.5 L14 25.5 C13.2 20.5 18.8 18.5 24 22 L32 27.5 L40 22 C45.2 18.5 50.8 20.5 50 25.5 L45.5 43.5 Z" fill="${fill}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round" />
      <path d="M25.5 32.5 C24 23.5 26.8 16.2 32 14.8 C37.2 16.2 40 23.5 38.5 32.5 Z" fill="${fill}" stroke="${stroke}" stroke-width="1.9" stroke-linejoin="round" />
      <path d="M21 39.2 H43 M32 19 V29.5" fill="none" stroke="${accent}" stroke-width="1.45" stroke-linecap="round" />
      ${chessPedestal(18.5, fill, stroke, accent)}
    `;
  } else if (kind === "q") {
    body = `
      <path d="M20.5 43.5 L13.5 19.5 L21.5 26 L23.5 14 L28.5 24.5 L32 11.5 L35.5 24.5 L40.5 14 L42.5 26 L50.5 19.5 L43.5 43.5 Z" fill="${fill}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round" />
      <circle cx="13" cy="18.2" r="2.4" fill="${fill}" stroke="${stroke}" stroke-width="1.6" />
      <circle cx="23.2" cy="13" r="2.4" fill="${fill}" stroke="${stroke}" stroke-width="1.6" />
      <circle cx="32" cy="10.4" r="2.6" fill="${fill}" stroke="${stroke}" stroke-width="1.6" />
      <circle cx="40.8" cy="13" r="2.4" fill="${fill}" stroke="${stroke}" stroke-width="1.6" />
      <circle cx="51" cy="18.2" r="2.4" fill="${fill}" stroke="${stroke}" stroke-width="1.6" />
      <path d="M21.5 37.5 Q32 34.8 42.5 37.5 M23.5 40.5 H40.5" fill="none" stroke="${accent}" stroke-width="1.4" stroke-linecap="round" />
      ${chessPedestal(18, fill, stroke, accent)}
    `;
  } else if (kind === "r") {
    body = `
      <path d="M20.5 43.5 L22.2 22.5 L41.8 22.5 L43.5 43.5 Z" fill="${fill}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round" />
      <path d="M16 20 L16 10.5 L22.5 10.5 L22.5 15.2 L28.5 15.2 L28.5 10.5 L35.5 10.5 L35.5 15.2 L41.5 15.2 L41.5 10.5 L48 10.5 L48 20 L42 23.5 L22 23.5 Z" fill="${fill}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round" />
      <path d="M22.8 28.5 H41.2 M22 36 H42" fill="none" stroke="${accent}" stroke-width="1.35" stroke-linecap="round" />
      ${chessPedestal(17.5, fill, stroke, accent)}
    `;
  } else if (kind === "b") {
    body = `
      <path d="M21.5 43.5 C23 36.5 25 32.5 25 32.5 H39 C39 32.5 41 36.5 42.5 43.5 Z" fill="${fill}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round" />
      <circle cx="32" cy="9.5" r="2.8" fill="${fill}" stroke="${stroke}" stroke-width="1.7" />
      <path d="M32 12.2 C22.5 17.5 21.5 26 25 30.5 H39 C42.5 26 41.5 17.5 32 12.2 Z" fill="${fill}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round" />
      <rect x="22.5" y="29.5" width="19" height="3.6" rx="1.8" fill="${fill}" stroke="${stroke}" stroke-width="1.8" />
      <line x1="34.5" y1="16.5" x2="38.5" y2="20.5" stroke="${stroke}" stroke-width="2" stroke-linecap="round" />
      <path d="M32 19.5 V25.5 M29 22.5 H35" fill="none" stroke="${accent}" stroke-width="1.65" stroke-linecap="round" />
      ${chessPedestal(17, fill, stroke, accent)}
    `;
  } else if (kind === "n") {
    body = `
      <path d="M21.5 43.5 C21.5 36.8 23.8 31.8 27.5 28.2 L21 26.5 L15.5 28.6 C13.4 29.2 12 27.4 13 25 L18 17 L21.8 13.5 L22.2 8.8 L27 12.2 C35.8 12.4 45.2 19 46 31.5 C46.4 36.8 45 40.5 44 43.5 Z" fill="${fill}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round" />
      <path d="M29.5 14.5 C36.5 16.5 42 22.5 42.5 35.5" fill="none" stroke="${accent}" stroke-width="1.65" stroke-linecap="round" opacity="0.85" />
      <circle cx="20.8" cy="18.2" r="1.45" fill="${accent}" />
      <circle cx="15.4" cy="25.8" r="0.95" fill="${accent}" />
      ${chessPedestal(17.5, fill, stroke, accent)}
    `;
  } else {
    body = `
      <path d="M23 43.5 C24.5 35.5 26 29.5 27.2 25.5 H36.8 C38 29.5 39.5 35.5 41 43.5 Z" fill="${fill}" stroke="${stroke}" stroke-width="2" stroke-linejoin="round" />
      <rect x="24" y="23" width="16" height="3.2" rx="1.6" fill="${fill}" stroke="${stroke}" stroke-width="1.8" />
      <circle cx="32" cy="16.5" r="7" fill="${fill}" stroke="${stroke}" stroke-width="2" />
      <path d="M28.8 13.5 A 4.2 4.2 0 0 1 33.8 12.2" fill="none" stroke="${accent}" stroke-width="1.35" stroke-linecap="round" opacity="0.8" />
      ${chessPedestal(15.5, fill, stroke, accent)}
    `;
  }

  return `<svg class="chess-piece-svg ${isWhite ? "white" : "black"}" viewBox="0 0 64 64" aria-label="${CHESS_NAMES[code] || code}">${body}</svg>`;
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
