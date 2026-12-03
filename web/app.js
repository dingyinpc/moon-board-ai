// Luxury Animated Front-End for dingyinpc/moon-board-ai
// Combines MoonBit JS/Wasm Engine + Custom Vector SVG Pieces + Procedural Foley SFX/BGM + Piece Flight/Capture VFX

import {
  createSharedSvgDefs,
  renderChessPieceSvg,
  renderXiangqiPieceSvg,
  renderGomokuStoneSvg,
} from "./pieces.js";
import { soundEngine } from "./audio.js";

let engineMod = null;

async function loadEngine() {
  const candidates = [
    "./engine.js",
    "../_build/js/release/build/bridge/web/web.js",
  ];
  for (const path of candidates) {
    try {
      return await import(path);
    } catch (_) {
      // try next
    }
  }
  throw new Error(
    "无法加载 MoonBit 编译产物。请先运行 `web/build.ps1` 并用静态服务器打开 web/。"
  );
}

const PRESETS = {
  chess: [
    { label: "标准开局", fen: "" },
    { label: "强制两步杀 (M2)", fen: "3r2k1/5ppp/8/8/8/8/4RPPP/4R1K1 w - - 0 1" },
    { label: "底线一步杀 (M1)", fen: "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1" },
    { label: "静态搜索防送后陷阱", fen: "4k3/8/2p5/3p4/3Q4/8/8/4K3 w - - 0 1" },
    { label: "易位+吃过路兵测试", fen: "r3k2r/8/8/3pP3/8/8/8/R3K2R w Kq d6 0 12" },
  ],
  xiangqi: [
    { label: "标准开局", fen: "" },
    { label: "双车错一步杀 (M1)", fen: "3k5/R8/9/8p/9/9/9/9/9/1R3K3 w - - 0 1" },
    { label: "静态搜索防送车陷阱", fen: "4k4/3r5/9/3p5/9/3R5/9/9/9/5K3 w - - 0 1" },
  ],
  gomoku: [
    { label: "15×15 标准空盘", fen: "" },
  ],
};

let currentGameKind = "chess";
let currentState = null;
let selectedSquare = null;
let lastMoveSquares = { from: null, to: null };
let hintMoves = [];
let watchTimer = null;
let isAnimating = false;

const $ = (id) => document.getElementById(id);

function showToast(msg) {
  const el = $("toast");
  el.textContent = msg;
  el.hidden = false;
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => { el.hidden = true; }, 2800);
}

function stopWatch() {
  if (watchTimer) {
    clearInterval(watchTimer);
    watchTimer = null;
    $("btn-watch-toggle").textContent = "开始自动对弈";
  }
}

function squareNameChess(row, col) {
  return String.fromCharCode(97 + col) + String(8 - row);
}

function squareNameXiangqi(row, col) {
  return String.fromCharCode(97 + col) + String(9 - row);
}

function squareNameGomoku(row, col, size) {
  return String.fromCharCode(97 + col) + String(size - row);
}

function findCellElement(sq) {
  return document.querySelector(`[data-sq="${sq}"]`);
}

function getPieceAtSquare(state, sq) {
  if (!state || !sq) return "";
  if (state.game === "chess") {
    const col = sq.charCodeAt(0) - 97;
    const row = 8 - parseInt(sq.slice(1), 10);
    return state.cells[row * 8 + col] || "";
  }
  if (state.game === "xiangqi") {
    const col = sq.charCodeAt(0) - 97;
    const row = 9 - parseInt(sq.slice(1), 10);
    return state.cells[row * 9 + col] || "";
  }
  if (state.game === "gomoku") {
    const col = sq.charCodeAt(0) - 97;
    const row = state.rows - parseInt(sq.slice(1), 10);
    return state.cells[row * state.rows + col] || "";
  }
  return "";
}

function formatScore(score, mateIn) {
  if (mateIn !== null && mateIn !== undefined) {
    return mateIn > 0 ? `Mate +${mateIn}` : `Mated ${mateIn}`;
  }
  return `${score >= 0 ? "+" : ""}${score} cp`;
}

function updateEvalBar(score, mateIn, turn) {
  let firstPct = 50;
  if (mateIn !== null && mateIn !== undefined) {
    const win = mateIn > 0;
    firstPct = turn === "First" ? (win ? 97 : 3) : (win ? 3 : 97);
  } else {
    const firstScore = turn === "First" ? score : -score;
    const x = firstScore / 450;
    firstPct = Math.round(50 + 47 * (x / (1 + Math.abs(x))));
  }
  $("eval-bar-fill").style.height = `${Math.max(4, Math.min(96, firstPct))}%`;
  $("eval-bar-label").textContent =
    mateIn !== null && mateIn !== undefined ? `M${Math.abs(mateIn)}` : `${score}`;
}

function resetTelemetry() {
  $("m-best").textContent = "—";
  $("m-score").textContent = "—";
  $("m-depth").textContent = "—";
  $("m-nodes").textContent = "—";
  $("m-tt").textContent = "—";
  $("m-time").textContent = "—";
  $("pv-line").textContent = "—";
  $("eval-bar-fill").style.height = "50%";
  $("eval-bar-label").textContent = "0";
  $("top-moves-list").innerHTML =
    `<div class="empty-hint">点击「提示 Top-3」或让 AI 落子查看候选分析</div>`;
}

function showGameOverBanner(state) {
  if (!state || state.outcome === "Ongoing") {
    $("gameover-banner").hidden = true;
    return;
  }
  const g = state.game;
  const firstLabel = g === "chess" ? "白方 (White)" : g === "xiangqi" ? "红方 (Red)" : "黑子 (先手)";
  const secondLabel = g === "chess" ? "黑方 (Black)" : g === "xiangqi" ? "黑方 (Black)" : "白子 (后手)";
  let title = "平局和棋";
  let icon = "⚖";
  if (state.outcome === "WinFirst") {
    title = `${firstLabel} 获胜！`;
    icon = g === "xiangqi" ? "帥" : g === "chess" ? "♔" : "●";
  } else if (state.outcome === "WinSecond") {
    title = `${secondLabel} 获胜！`;
    icon = g === "xiangqi" ? "將" : g === "chess" ? "♚" : "○";
  }
  $("gameover-icon").textContent = icon;
  $("gameover-title").textContent = title;
  $("gameover-sub").textContent = `总计对弈 ${state.ply} 步`;
  $("gameover-banner").hidden = false;
  soundEngine.playGameOver(state.outcome);
}

// ==========================================
// Rich Animation & Particle Effects Engine
// ==========================================

function spawnCaptureParticles(rect, isXiangqi) {
  const cx = rect.left + rect.width / 2;
  const cy = rect.top + rect.height / 2;

  // Shockwave ring
  const ring = document.createElement("div");
  ring.className = "capture-ring";
  ring.style.left = `${cx}px`;
  ring.style.top = `${cy}px`;
  ring.style.width = `${rect.width * 0.9}px`;
  ring.style.height = `${rect.height * 0.9}px`;
  document.body.appendChild(ring);
  setTimeout(() => ring.remove(), 440);

  // Radial gold/crimson sparks
  const colors = isXiangqi
    ? ["#ef4444", "#f59e0b", "#fde68a", "#dc2626"]
    : ["#f59e0b", "#fbbf24", "#fef3c7", "#fb7185"];
  const count = 12;
  for (let i = 0; i < count; i++) {
    const angle = (Math.PI * 2 * i) / count + (Math.random() - 0.5) * 0.35;
    const dist = rect.width * (0.45 + Math.random() * 0.5);
    const spark = document.createElement("div");
    spark.className = "capture-spark";
    spark.style.left = `${cx}px`;
    spark.style.top = `${cy}px`;
    spark.style.background = colors[i % colors.length];
    spark.style.setProperty("--dx", `${Math.cos(angle) * dist}px`);
    spark.style.setProperty("--dy", `${Math.sin(angle) * dist}px`);
    document.body.appendChild(spark);
    setTimeout(() => spark.remove(), 500);
  }

  // Subtle board impact recoil
  const frame = $("board-frame");
  frame.classList.remove("board-shake");
  void frame.offsetWidth;
  frame.classList.add("board-shake");
}

function spawnGomokuRipple(rect) {
  const ripple = document.createElement("div");
  ripple.className = "gomoku-ripple";
  ripple.style.left = `${rect.left + rect.width / 2}px`;
  ripple.style.top = `${rect.top + rect.height / 2}px`;
  ripple.style.width = `${rect.width * 0.9}px`;
  ripple.style.height = `${rect.height * 0.9}px`;
  document.body.appendChild(ripple);
  setTimeout(() => ripple.remove(), 460);
}

function animatePieceGlide(fromRect, toRect, pieceHtml, duration = 235) {
  return new Promise((resolve) => {
    const floater = document.createElement("div");
    floater.className = "flying-piece";
    floater.innerHTML = pieceHtml;
    floater.style.left = `${fromRect.left}px`;
    floater.style.top = `${fromRect.top}px`;
    floater.style.width = `${fromRect.width}px`;
    floater.style.height = `${fromRect.height}px`;
    floater.style.display = "flex";
    floater.style.alignItems = "center";
    floater.style.justifyContent = "center";
    document.body.appendChild(floater);

    const dx = toRect.left - fromRect.left;
    const dy = toRect.top - fromRect.top;
    const arcLift = -Math.min(18, Math.hypot(dx, dy) * 0.1 + 6);

    const anim = floater.animate(
      [
        { transform: "translate(0px, 0px) scale(1)" },
        { transform: `translate(${dx * 0.5}px, ${dy * 0.5 + arcLift}px) scale(1.16)`, offset: 0.45 },
        { transform: `translate(${dx}px, ${dy}px) scale(1.03)`, offset: 0.92 },
        { transform: `translate(${dx}px, ${dy}px) scale(1)` },
      ],
      { duration, easing: "cubic-bezier(0.22, 1, 0.36, 1)", fill: "forwards" }
    );

    anim.onfinish = () => {
      floater.remove();
      resolve();
    };
  });
}

function animateCapturedGhost(rect, pieceHtml) {
  const ghost = document.createElement("div");
  ghost.className = "flying-piece";
  ghost.innerHTML = pieceHtml;
  ghost.style.left = `${rect.left}px`;
  ghost.style.top = `${rect.top}px`;
  ghost.style.width = `${rect.width}px`;
  ghost.style.height = `${rect.height}px`;
  ghost.style.display = "flex";
  ghost.style.alignItems = "center";
  ghost.style.justifyContent = "center";
  document.body.appendChild(ghost);

  const anim = ghost.animate(
    [
      { transform: "scale(1) rotate(0deg)", opacity: 1 },
      { transform: "scale(1.15) rotate(-10deg)", opacity: 0.75, offset: 0.3 },
      { transform: "scale(0.25) rotate(22deg)", opacity: 0 },
    ],
    { duration: 280, easing: "ease-out", fill: "forwards" }
  );
  anim.onfinish = () => ghost.remove();
}

// Performs full animated visual transition from `prevState` to `nextState` for move `notation`
async function transitionWithAnimation(prevState, nextState, notation) {
  const game = nextState.game;

  if (game === "gomoku") {
    lastMoveSquares = { from: null, to: notation };
    currentState = nextState;
    renderStatus();
    renderBoard(notation);
    const toCell = findCellElement(notation);
    if (toCell) {
      const rect = toCell.getBoundingClientRect();
      spawnGomokuRipple(rect);
    }
    soundEngine.playMove("gomoku");
    if (nextState.outcome !== "Ongoing") {
      setTimeout(() => showGameOverBanner(nextState), 280);
    }
    return;
  }

  // Chess & Xiangqi coordinate move (e.g. "e2e4", "e7e8q", "h2e2")
  const fromSq = notation && notation.length >= 4 ? notation.slice(0, 2) : null;
  const toSq = notation && notation.length >= 4 ? notation.slice(2, 4) : null;
  const isPromo = game === "chess" && notation && notation.length === 5;
  const movedPiece = fromSq ? getPieceAtSquare(prevState, fromSq) : "";
  const targetPieceBefore = toSq ? getPieceAtSquare(prevState, toSq) : "";

  // Detect en passant capture (Chess pawn moves diagonally to empty square)
  let epCapturedSq = null;
  let epCapturedPiece = "";
  if (
    game === "chess" &&
    movedPiece &&
    movedPiece.toLowerCase() === "p" &&
    !targetPieceBefore &&
    fromSq &&
    toSq &&
    fromSq[0] !== toSq[0]
  ) {
    epCapturedSq = toSq[0] + fromSq[1];
    epCapturedPiece = getPieceAtSquare(prevState, epCapturedSq);
  }

  // Detect Chess castling for simultaneous King + Rook glide!
  let castleRook = null;
  if (game === "chess" && movedPiece && movedPiece.toLowerCase() === "k") {
    const map = {
      e1g1: ["h1", "f1", "R"],
      e1c1: ["a1", "d1", "R"],
      e8g8: ["h8", "f8", "r"],
      e8c8: ["a8", "d8", "r"],
    };
    if (map[fromSq + toSq]) castleRook = map[fromSq + toSq];
  }

  const fromEl = fromSq ? findCellElement(fromSq) : null;
  const toEl = toSq ? findCellElement(toSq) : null;
  const fromRect = fromEl ? fromEl.getBoundingClientRect() : null;
  const toRect = toEl ? toEl.getBoundingClientRect() : null;
  const epRect = epCapturedSq ? findCellElement(epCapturedSq)?.getBoundingClientRect() : null;
  const rookFromRect = castleRook ? findCellElement(castleRook[0])?.getBoundingClientRect() : null;
  const rookToRect = castleRook ? findCellElement(castleRook[1])?.getBoundingClientRect() : null;

  const isCapture = Boolean(targetPieceBefore || epCapturedPiece);

  lastMoveSquares = { from: fromSq, to: toSq };
  currentState = nextState;

  if (fromRect && toRect && movedPiece) {
    isAnimating = true;
    const hideSquares = new Set([toSq]);
    if (castleRook) hideSquares.add(castleRook[1]);
    renderBoard(null, hideSquares);

    const pieceHtml =
      game === "chess" ? renderChessPieceSvg(movedPiece) : renderXiangqiPieceSvg(movedPiece);

    const flights = [animatePieceGlide(fromRect, toRect, pieceHtml, 235)];
    if (castleRook && rookFromRect && rookToRect) {
      flights.push(animatePieceGlide(rookFromRect, rookToRect, renderChessPieceSvg(castleRook[2]), 255));
    }

    // Trigger captured piece fade slightly before impact
    if (targetPieceBefore) {
      const capHtml =
        game === "chess"
          ? renderChessPieceSvg(targetPieceBefore)
          : renderXiangqiPieceSvg(targetPieceBefore);
      setTimeout(() => {
        animateCapturedGhost(toRect, capHtml);
        spawnCaptureParticles(toRect, game === "xiangqi");
      }, 150);
    } else if (epCapturedPiece && epRect) {
      setTimeout(() => {
        animateCapturedGhost(epRect, renderChessPieceSvg(epCapturedPiece));
        spawnCaptureParticles(epRect, false);
      }, 150);
    }

    await Promise.all(flights);
    isAnimating = false;
    renderStatus();
    renderBoard(toSq, new Set());
  } else {
    renderStatus();
    renderBoard(toSq, new Set());
  }

  // Trigger layered SFX right on landing
  if (castleRook) {
    soundEngine.playCastle();
  } else if (isPromo) {
    soundEngine.playPromote();
  } else if (isCapture) {
    soundEngine.playCapture(game);
  } else {
    soundEngine.playMove(game);
  }

  if (nextState.in_check && nextState.outcome === "Ongoing") {
    setTimeout(() => soundEngine.playCheck(game), 90);
  }
  if (nextState.outcome !== "Ongoing") {
    setTimeout(() => showGameOverBanner(nextState), 300);
  }
}

// ==========================================
// Rendering Functions
// ==========================================

function renderPresets() {
  const bar = $("preset-bar");
  bar.innerHTML = "";
  const list = PRESETS[currentGameKind] || [];
  for (const item of list) {
    const btn = document.createElement("button");
    btn.className = "preset-chip";
    btn.textContent = item.label;
    btn.onclick = () => startGame(currentGameKind, item.fen);
    bar.appendChild(btn);
  }
  $("fen-bar").style.display = currentGameKind === "gomoku" ? "none" : "flex";
  $("promo-label").style.display = currentGameKind === "chess" ? "flex" : "none";
}

function renderStatus() {
  if (!currentState) return;
  const g = currentState.game;
  const firstLabel = g === "chess" ? "白方 (White)" : g === "xiangqi" ? "红方 (Red)" : "黑子 (先手)";
  const secondLabel = g === "chess" ? "黑方 (Black)" : g === "xiangqi" ? "黑方 (Black)" : "白子 (后手)";
  const turnLabel = currentState.turn === "First" ? firstLabel : secondLabel;
  $("status-turn").textContent = `当前行棋：${turnLabel}${currentState.in_check ? " · 将军!" : ""}`;

  let outText = "进行中";
  if (currentState.outcome === "WinFirst") outText = `终局：${firstLabel} 胜`;
  else if (currentState.outcome === "WinSecond") outText = `终局：${secondLabel} 胜`;
  else if (currentState.outcome === "Draw") outText = "终局：和棋";
  $("status-outcome").textContent = outText;
  $("status-ply").textContent = `第 ${currentState.ply} 步`;
  $("btn-undo").disabled = !currentState.can_undo;
  $("btn-redo").disabled = !currentState.can_redo;
  $("fen-input").value = currentState.fen || "";

  const hist = $("history-list");
  hist.innerHTML = "";
  currentState.history.forEach((mv, idx) => {
    const span = document.createElement("span");
    span.className = "hist-item";
    span.textContent = `${idx + 1}. ${mv}`;
    hist.appendChild(span);
  });
  hist.scrollTop = hist.scrollHeight;
}

function renderBoard(justLandedSq = null, hiddenSquares = new Set()) {
  const container = $("board-container");
  container.innerHTML = "";
  if (!currentState) return;

  if (currentState.game === "chess") {
    renderChessBoard(container, justLandedSq, hiddenSquares);
  } else if (currentState.game === "xiangqi") {
    renderXiangqiBoard(container, justLandedSq, hiddenSquares);
  } else {
    renderGomokuBoard(container, justLandedSq);
  }
}

function renderChessBoard(container, justLandedSq, hiddenSquares) {
  const grid = document.createElement("div");
  grid.className = "chess-grid";
  const legalTargets = new Set();
  if (selectedSquare) {
    for (const mv of currentState.legal_moves) {
      if (mv.startsWith(selectedSquare)) legalTargets.add(mv.slice(2, 4));
    }
  }
  const topHint = hintMoves[0]?.notation || "";
  const hintFrom = topHint.length >= 4 ? topHint.slice(0, 2) : "";
  const hintTo = topHint.length >= 4 ? topHint.slice(2, 4) : "";
  const checkedKingChar = currentState.in_check
    ? currentState.turn === "First" ? "K" : "k"
    : "";

  for (let r = 0; r < 8; r++) {
    for (let c = 0; c < 8; c++) {
      const sq = squareNameChess(r, c);
      const code = currentState.cells[r * 8 + c];
      const cell = document.createElement("div");
      cell.dataset.sq = sq;
      cell.className = `chess-cell ${(r + c) % 2 === 0 ? "light" : "dark"}`;
      if (lastMoveSquares.from === sq) cell.classList.add("last-from");
      if (lastMoveSquares.to === sq) cell.classList.add("last-to");
      if (selectedSquare === sq) cell.classList.add("selected");
      if (checkedKingChar && code === checkedKingChar) cell.classList.add("king-check");
      if (hintFrom === sq) cell.classList.add("hint-from");
      if (hintTo === sq) cell.classList.add("hint-to");
      if (legalTargets.has(sq)) {
        cell.classList.add(code ? "legal-capture" : "legal-dot");
      }
      if (c === 0) {
        const rk = document.createElement("span");
        rk.className = "coord-rank";
        rk.textContent = String(8 - r);
        cell.appendChild(rk);
      }
      if (r === 7) {
        const fl = document.createElement("span");
        fl.className = "coord-file";
        fl.textContent = String.fromCharCode(97 + c);
        cell.appendChild(fl);
      }
      if (code) {
        const holder = document.createElement("div");
        holder.style.width = "100%";
        holder.style.height = "100%";
        holder.style.display = "flex";
        holder.style.alignItems = "center";
        holder.style.justifyContent = "center";
        holder.innerHTML = renderChessPieceSvg(code);
        if (hiddenSquares.has(sq)) holder.classList.add("piece-hidden");
        else if (justLandedSq === sq) holder.classList.add("piece-landed");
        cell.appendChild(holder);
      }
      cell.onclick = () => onChessOrXiangqiClick(sq, code, true);
      grid.appendChild(cell);
    }
  }
  container.appendChild(grid);
}

function addXiangqiStarMark(svg, svgNS, col, row) {
  const x = 50 + col * 100;
  const y = 50 + row * 100;
  const g = 10;
  const len = 18;
  const drawCorner = (sx, sy) => {
    const p = document.createElementNS(svgNS, "path");
    p.setAttribute(
      "d",
      `M ${x + sx * (g + len)} ${y + sy * g} L ${x + sx * g} ${y + sy * g} L ${x + sx * g} ${y + sy * (g + len)}`
    );
    p.setAttribute("fill", "none");
    p.setAttribute("stroke", "#4a2a10");
    p.setAttribute("stroke-width", "2.4");
    svg.appendChild(p);
  };
  if (col > 0) {
    drawCorner(-1, -1);
    drawCorner(-1, 1);
  }
  if (col < 8) {
    drawCorner(1, -1);
    drawCorner(1, 1);
  }
}

function renderXiangqiBoard(container, justLandedSq, hiddenSquares) {
  const wrap = document.createElement("div");
  wrap.className = "xiangqi-wrap";

  const svgNS = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(svgNS, "svg");
  svg.setAttribute("class", "xiangqi-svg");
  svg.setAttribute("viewBox", "0 0 900 1000");

  // Outer decorative double border
  const frame = document.createElementNS(svgNS, "rect");
  frame.setAttribute("x", "38"); frame.setAttribute("y", "38");
  frame.setAttribute("width", "824"); frame.setAttribute("height", "924");
  frame.setAttribute("fill", "none");
  frame.setAttribute("stroke", "#4a2a10");
  frame.setAttribute("stroke-width", "4");
  svg.appendChild(frame);

  const addLine = (x1, y1, x2, y2, w = 2.4) => {
    const l = document.createElementNS(svgNS, "line");
    l.setAttribute("x1", x1); l.setAttribute("y1", y1);
    l.setAttribute("x2", x2); l.setAttribute("y2", y2);
    l.setAttribute("stroke", "#4a2a10");
    l.setAttribute("stroke-width", String(w));
    svg.appendChild(l);
  };
  for (let r = 0; r < 10; r++) addLine(50, 50 + r * 100, 850, 50 + r * 100);
  for (let c = 0; c < 9; c++) {
    const x = 50 + c * 100;
    if (c === 0 || c === 8) {
      addLine(x, 50, x, 950);
    } else {
      addLine(x, 50, x, 450);
      addLine(x, 550, x, 950);
    }
  }
  // Nine-palace diagonals
  addLine(350, 50, 550, 250, 2.2);
  addLine(550, 50, 350, 250, 2.2);
  addLine(350, 750, 550, 950, 2.2);
  addLine(550, 750, 350, 950, 2.2);

  // Authentic cannon & soldier star cross-marks
  const starPoints = [
    [1, 2], [7, 2], [1, 7], [7, 7],
    [0, 3], [2, 3], [4, 3], [6, 3], [8, 3],
    [0, 6], [2, 6], [4, 6], [6, 6], [8, 6],
  ];
  for (const [sc, sr] of starPoints) addXiangqiStarMark(svg, svgNS, sc, sr);

  const river = document.createElementNS(svgNS, "text");
  river.setAttribute("x", "450");
  river.setAttribute("y", "516");
  river.setAttribute("text-anchor", "middle");
  river.setAttribute("fill", "#522f10");
  river.setAttribute("font-size", "46");
  river.setAttribute("font-family", "'KaiTi','STKaiti','Songti SC',serif");
  river.setAttribute("letter-spacing", "14");
  river.textContent = "楚河    漢界";
  svg.appendChild(river);
  wrap.appendChild(svg);

  const grid = document.createElement("div");
  grid.className = "xiangqi-grid";
  const legalTargets = new Set();
  if (selectedSquare) {
    for (const mv of currentState.legal_moves) {
      if (mv.startsWith(selectedSquare)) legalTargets.add(mv.slice(2, 4));
    }
  }
  const topHint = hintMoves[0]?.notation || "";
  const hintTo = topHint.length >= 4 ? topHint.slice(2, 4) : "";
  const checkedKingChar = currentState.in_check
    ? currentState.turn === "First" ? "K" : "k"
    : "";

  for (let r = 0; r < 10; r++) {
    for (let c = 0; c < 9; c++) {
      const sq = squareNameXiangqi(r, c);
      const code = currentState.cells[r * 9 + c];
      const cell = document.createElement("div");
      cell.dataset.sq = sq;
      cell.className = "xq-cell";
      if (lastMoveSquares.from === sq) cell.classList.add("last-from");
      if (lastMoveSquares.to === sq) cell.classList.add("last-to");
      if (selectedSquare === sq) cell.classList.add("selected");
      if (checkedKingChar && code === checkedKingChar) cell.classList.add("king-check");
      if (legalTargets.has(sq)) cell.classList.add("legal-dot");
      if (hintTo === sq) cell.classList.add("hint-to");
      if (code) {
        const holder = document.createElement("div");
        holder.style.width = "100%";
        holder.style.height = "100%";
        holder.style.display = "flex";
        holder.style.alignItems = "center";
        holder.style.justifyContent = "center";
        holder.innerHTML = renderXiangqiPieceSvg(code);
        if (hiddenSquares.has(sq)) holder.classList.add("piece-hidden");
        else if (justLandedSq === sq) holder.classList.add("piece-landed");
        cell.appendChild(holder);
      }
      cell.onclick = () => onChessOrXiangqiClick(sq, code, false);
      grid.appendChild(cell);
    }
  }
  wrap.appendChild(grid);
  container.appendChild(wrap);
}

function renderGomokuBoard(container, justLandedSq) {
  const size = currentState.rows;
  const wrap = document.createElement("div");
  wrap.className = "gomoku-wrap";

  const svgNS = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(svgNS, "svg");
  svg.setAttribute("class", "gomoku-svg");
  const total = size * 100;
  svg.setAttribute("viewBox", `0 0 ${total} ${total}`);

  for (let i = 0; i < size; i++) {
    const pos = 50 + i * 100;
    const h = document.createElementNS(svgNS, "line");
    h.setAttribute("x1", "50"); h.setAttribute("y1", String(pos));
    h.setAttribute("x2", String(total - 50)); h.setAttribute("y2", String(pos));
    h.setAttribute("stroke", "#4f3212"); h.setAttribute("stroke-width", i === 0 || i === size - 1 ? "4.5" : "2.8");
    svg.appendChild(h);
    const v = document.createElementNS(svgNS, "line");
    v.setAttribute("x1", String(pos)); v.setAttribute("y1", "50");
    v.setAttribute("x2", String(pos)); v.setAttribute("y2", String(total - 50));
    v.setAttribute("stroke", "#4f3212"); v.setAttribute("stroke-width", i === 0 || i === size - 1 ? "4.5" : "2.8");
    svg.appendChild(v);
  }
  if (size === 15) {
    for (const [r, c] of [[3, 3], [3, 11], [7, 7], [11, 3], [11, 11]]) {
      const dot = document.createElementNS(svgNS, "circle");
      dot.setAttribute("cx", String(50 + c * 100));
      dot.setAttribute("cy", String(50 + r * 100));
      dot.setAttribute("r", "12");
      dot.setAttribute("fill", "#3c240c");
      svg.appendChild(dot);
    }
  }
  wrap.appendChild(svg);

  const hintRankMap = new Map();
  hintMoves.forEach((h, idx) => hintRankMap.set(h.notation, idx + 1));

  const grid = document.createElement("div");
  grid.className = "gomoku-grid";
  grid.style.gridTemplateColumns = `repeat(${size}, 1fr)`;
  grid.style.gridTemplateRows = `repeat(${size}, 1fr)`;

  for (let r = 0; r < size; r++) {
    for (let c = 0; c < size; c++) {
      const sq = squareNameGomoku(r, c, size);
      const code = currentState.cells[r * size + c];
      const cell = document.createElement("div");
      cell.dataset.sq = sq;
      cell.className = "gm-cell";
      if (code === "X" || code === "O") {
        const isLast = lastMoveSquares.to === sq;
        const holder = document.createElement("div");
        holder.style.width = "100%";
        holder.style.height = "100%";
        holder.style.display = "flex";
        holder.style.alignItems = "center";
        holder.style.justifyContent = "center";
        holder.innerHTML = renderGomokuStoneSvg(code, isLast);
        if (justLandedSq === sq) holder.classList.add("gm-stone-drop");
        cell.appendChild(holder);
      } else if (hintRankMap.has(sq)) {
        const b = document.createElement("div");
        b.className = "gm-hint-badge";
        b.textContent = `#${hintRankMap.get(sq)}`;
        cell.appendChild(b);
      }
      cell.onclick = () => onGomokuClick(sq, code);
      grid.appendChild(cell);
    }
  }
  wrap.appendChild(grid);
  container.appendChild(wrap);
}

// ==========================================
// Interaction & AI Execution
// ==========================================

function isOwnPiece(code) {
  if (!code) return false;
  const isUpper = code === code.toUpperCase();
  return (currentState.turn === "First" && isUpper) || (currentState.turn === "Second" && !isUpper);
}

function onChessOrXiangqiClick(sq, code, isChess) {
  if (isAnimating || !currentState || currentState.outcome !== "Ongoing") return;
  if (selectedSquare) {
    if (selectedSquare === sq) {
      selectedSquare = null;
      renderBoard();
      return;
    }
    const baseMove = selectedSquare + sq;
    let chosen = null;
    if (currentState.legal_moves.includes(baseMove)) {
      chosen = baseMove;
    } else if (isChess) {
      const promoMove = baseMove + $("promo-select").value;
      if (currentState.legal_moves.includes(promoMove)) chosen = promoMove;
    }
    if (chosen) {
      applyHumanMove(chosen);
      return;
    }
  }
  if (isOwnPiece(code)) {
    selectedSquare = sq;
    soundEngine.playSelect();
    renderBoard();
  }
}

function onGomokuClick(sq, code) {
  if (isAnimating || !currentState || currentState.outcome !== "Ongoing" || code) return;
  applyHumanMove(sq);
}

async function applyHumanMove(notation) {
  const prevState = currentState;
  selectedSquare = null;
  hintMoves = [];
  const res = JSON.parse(engineMod.play_move(notation));
  if (res.error) {
    showToast(res.error);
    return;
  }
  await transitionWithAnimation(prevState, res, notation);
  maybeTriggerAutoAi();
}

function maybeTriggerAutoAi() {
  const mode = $("play-mode").value;
  if (!currentState || currentState.outcome !== "Ongoing") {
    stopWatch();
    return;
  }
  if (
    (mode === "human-first" && currentState.turn === "Second") ||
    (mode === "human-second" && currentState.turn === "First")
  ) {
    setTimeout(() => runAi(true), 70);
  }
}

async function runAi(applyMove) {
  if (isAnimating || !engineMod || !currentState || currentState.outcome !== "Ongoing") return;
  const eng = $("engine-select").value;
  const param = parseInt($("engine-param").value, 10) || 3;
  const prevState = currentState;

  $("thinking-badge").hidden = false;
  await new Promise((r) => setTimeout(r, 16));

  const t0 = performance.now();
  const data = JSON.parse(engineMod.compute_ai(eng, param, 3, applyMove));
  const elapsed = Math.round(performance.now() - t0);
  $("thinking-badge").hidden = true;

  $("m-best").textContent = data.best_notation || "—";
  $("m-score").textContent = formatScore(data.score, data.mate_in);
  $("m-depth").textContent = String(data.stats.completed_depth);
  $("m-nodes").textContent = `${data.stats.nodes} / ${data.stats.qnodes}`;
  $("m-tt").textContent = `${data.stats.tt_hits} / ${data.stats.tt_cutoffs}`;
  $("m-time").textContent = `${elapsed} ms`;
  $("pv-line").textContent = (data.pv || []).join(" ") || "—";
  updateEvalBar(data.score, data.mate_in, prevState.turn);

  const list = $("top-moves-list");
  list.innerHTML = "";
  for (let i = 0; i < (data.top_moves || []).length; i++) {
    const m = data.top_moves[i];
    const row = document.createElement("div");
    row.className = "top-move-row";
    row.innerHTML = `<span><strong>#${i + 1} ${m.notation}</strong></span><span>${m.score} cp${m.visits > 0 ? ` · ${m.visits} visits (${m.win_rate_pct}%)` : ""}</span>`;
    row.onclick = () => {
      if (!applyMove && currentState.outcome === "Ongoing") {
        applyHumanMove(m.notation);
      }
    };
    list.appendChild(row);
  }

  if (applyMove) {
    selectedSquare = null;
    hintMoves = [];
    await transitionWithAnimation(prevState, data.state, data.best_notation);
  } else {
    hintMoves = data.top_moves || [];
    soundEngine.playSelect();
    renderBoard();
  }
}

function startGame(kind, fen = "") {
  stopWatch();
  isAnimating = false;
  currentGameKind = kind;
  selectedSquare = null;
  lastMoveSquares = { from: null, to: null };
  hintMoves = [];
  $("gameover-banner").hidden = true;
  resetTelemetry();

  document.querySelectorAll(".tab").forEach((t) => {
    t.classList.toggle("active", t.dataset.game === kind);
  });
  renderPresets();

  const res = JSON.parse(engineMod.create_game(kind, fen));
  if (res.error) {
    showToast(res.error);
    return;
  }
  currentState = res;
  renderStatus();
  renderBoard();
  maybeTriggerAutoAi();
}

function runArenaInBrowser() {
  const out = $("arena-output");
  out.innerHTML = `<div class="empty-hint">正在运行 4 算法循环赛（AlphaBeta vs MCTS vs Greedy vs Random）...</div>`;
  setTimeout(() => {
    const t0 = performance.now();
    const report = JSON.parse(engineMod.run_arena_quick(currentGameKind, 2));
    const elapsed = Math.round(performance.now() - t0);
    let html = `<div class="empty-hint" style="margin-bottom:6px">赛种：<strong>${report.game}</strong> · 耗时 ${elapsed} ms</div>`;
    html += `<table class="arena-table"><thead><tr><th>#</th><th>引擎</th><th>W-D-L</th><th>得分%</th><th>均节点</th></tr></thead><tbody>`;
    report.standings.forEach((row, idx) => {
      const pct = row.games > 0 ? Math.round((row.points_x2 * 100) / (row.games * 2)) : 0;
      html += `<tr><td>${idx + 1}</td><td>${row.name}</td><td>${row.wins}-${row.draws}-${row.losses}</td><td>${pct}%</td><td>${row.avg_nodes}</td></tr>`;
    });
    html += `</tbody></table>`;
    out.innerHTML = html;
    soundEngine.playSelect();
  }, 40);
}

async function init() {
  $("svg-defs-host").innerHTML = createSharedSvgDefs();

  try {
    engineMod = await loadEngine();
  } catch (err) {
    $("status-turn").textContent = "引擎未加载";
    showToast(err.message);
    return;
  }

  document.querySelectorAll(".tab").forEach((btn) => {
    btn.onclick = () => startGame(btn.dataset.game, "");
  });

  $("theme-select").onchange = (e) => {
    document.documentElement.dataset.theme = e.target.value;
  };

  $("btn-sfx-toggle").onclick = () => {
    const next = !soundEngine.sfxEnabled;
    soundEngine.setSfxEnabled(next);
    $("btn-sfx-toggle").textContent = next ? "🔊 音效开" : "🔇 音效关";
    $("btn-sfx-toggle").classList.toggle("active", next);
    if (next) soundEngine.playSelect();
  };

  $("btn-bgm-toggle").onclick = async () => {
    const on = await soundEngine.toggleBgm();
    $("btn-bgm-toggle").textContent = on ? "🎵 BGM 开" : "🎵 BGM 关";
    $("btn-bgm-toggle").classList.toggle("active", on);
  };

  $("btn-ai-step").onclick = () => runAi(true);
  $("btn-hint").onclick = () => runAi(false);
  $("btn-undo").onclick = () => {
    stopWatch();
    hintMoves = [];
    selectedSquare = null;
    lastMoveSquares = { from: null, to: null };
    $("gameover-banner").hidden = true;
    const steps = $("play-mode").value.startsWith("human-") ? 2 : 1;
    currentState = JSON.parse(engineMod.undo_move(steps));
    soundEngine.playUndo();
    renderStatus();
    renderBoard();
  };
  $("btn-redo").onclick = () => {
    stopWatch();
    hintMoves = [];
    selectedSquare = null;
    $("gameover-banner").hidden = true;
    currentState = JSON.parse(engineMod.redo_move());
    soundEngine.playUndo();
    renderStatus();
    renderBoard();
  };
  $("btn-reset").onclick = () => startGame(currentGameKind, "");
  $("btn-rematch").onclick = () => startGame(currentGameKind, "");
  $("btn-close-banner").onclick = () => { $("gameover-banner").hidden = true; };
  $("btn-load-fen").onclick = () => startGame(currentGameKind, $("fen-input").value);
  $("btn-copy-fen").onclick = async () => {
    if (currentState?.fen) {
      await navigator.clipboard.writeText(currentState.fen);
      showToast("已复制当前 FEN 到剪贴板");
    }
  };
  $("engine-select").onchange = () => {
    const v = $("engine-select").value;
    if (v === "mcts") $("engine-param").value = "120";
    else if (v === "alphabeta") $("engine-param").value = "3";
    else if (v === "greedy") $("engine-param").value = "0";
  };
  $("play-mode").onchange = () => {
    stopWatch();
    $("watch-controls").hidden = $("play-mode").value !== "watch";
    maybeTriggerAutoAi();
  };
  $("btn-watch-toggle").onclick = () => {
    if (watchTimer) {
      stopWatch();
    } else {
      $("btn-watch-toggle").textContent = "暂停自动对弈";
      watchTimer = setInterval(() => {
        if (isAnimating) return;
        if (!currentState || currentState.outcome !== "Ongoing") {
          stopWatch();
          return;
        }
        runAi(true);
      }, 480);
    }
  };
  $("btn-run-arena").onclick = runArenaInBrowser;

  startGame("chess", "");
}

init();
