// Zero-build ES Module front-end for dingyinpc/moon-board-ai
// Loads compiled MoonBit JS bridge (./engine.js or ../_build/js/release/build/bridge/web/web.js)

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
      // try next path
    }
  }
  throw new Error(
    "无法加载 MoonBit 编译产物。请先在仓库根目录执行 `moon build bridge/web --target js --release`，或运行 `web/build.ps1` 并用静态服务器打开 web/。"
  );
}

const CHESS_UNICODE = {
  K: "♔", Q: "♕", R: "♖", B: "♗", N: "♘", P: "♙",
  k: "♚", q: "♛", r: "♜", b: "♝", n: "♞", p: "♟",
};

const XIANGQI_HANZI = {
  K: "帥", A: "仕", B: "相", N: "傌", R: "俥", C: "炮", P: "兵",
  k: "將", a: "士", b: "象", n: "馬", r: "車", c: "砲", p: "卒",
};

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
let hintMoves = [];
let watchTimer = null;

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

function formatScore(score, mateIn) {
  if (mateIn !== null && mateIn !== undefined) {
    return mateIn > 0 ? `Mate +${mateIn}` : `Mated ${mateIn}`;
  }
  return `${score >= 0 ? "+" : ""}${score} cp`;
}

function updateEvalBar(score, mateIn, turn) {
  let whitePct = 50;
  if (mateIn !== null && mateIn !== undefined) {
    const win = mateIn > 0;
    whitePct = turn === "First" ? (win ? 98 : 2) : (win ? 2 : 98);
  } else {
    const firstScore = turn === "First" ? score : -score;
    const x = firstScore / 450;
    whitePct = Math.round(50 + 48 * (x / (1 + Math.abs(x))));
  }
  $("eval-bar-fill").style.height = `${Math.max(4, Math.min(96, whitePct))}%`;
  $("eval-bar-label").textContent =
    mateIn !== null && mateIn !== undefined ? `M${Math.abs(mateIn)}` : `${score}`;
}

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

  // History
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

function renderBoard() {
  const container = $("board-container");
  container.innerHTML = "";
  if (!currentState) return;

  if (currentState.game === "chess") {
    renderChessBoard(container);
  } else if (currentState.game === "xiangqi") {
    renderXiangqiBoard(container);
  } else {
    renderGomokuBoard(container);
  }
}

function renderChessBoard(container) {
  const grid = document.createElement("div");
  grid.className = "chess-grid";
  const legalTargets = new Set();
  if (selectedSquare) {
    for (const mv of currentState.legal_moves) {
      if (mv.startsWith(selectedSquare)) {
        legalTargets.add(mv.slice(2, 4));
      }
    }
  }
  const topHint = hintMoves[0]?.notation || "";
  const hintFrom = topHint.length >= 4 ? topHint.slice(0, 2) : "";
  const hintTo = topHint.length >= 4 ? topHint.slice(2, 4) : "";

  for (let r = 0; r < 8; r++) {
    for (let c = 0; c < 8; c++) {
      const sq = squareNameChess(r, c);
      const code = currentState.cells[r * 8 + c];
      const cell = document.createElement("div");
      cell.className = `chess-cell ${(r + c) % 2 === 0 ? "light" : "dark"}`;
      if (selectedSquare === sq) cell.classList.add("selected");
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
        const sp = document.createElement("span");
        sp.className = `chess-piece ${code === code.toUpperCase() ? "white" : "black"}`;
        sp.textContent = CHESS_UNICODE[code] || code;
        cell.appendChild(sp);
      }
      cell.onclick = () => onChessOrXiangqiClick(sq, code, true);
      grid.appendChild(cell);
    }
  }
  container.appendChild(grid);
}

function renderXiangqiBoard(container) {
  const wrap = document.createElement("div");
  wrap.className = "xiangqi-wrap";

  // SVG lines for 9x10 grid, river, and two palaces
  const svgNS = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(svgNS, "svg");
  svg.setAttribute("class", "xiangqi-svg");
  svg.setAttribute("viewBox", "0 0 900 1000");

  const addLine = (x1, y1, x2, y2, w = 2.4) => {
    const l = document.createElementNS(svgNS, "line");
    l.setAttribute("x1", x1); l.setAttribute("y1", y1);
    l.setAttribute("x2", x2); l.setAttribute("y2", y2);
    l.setAttribute("stroke", "#4a2e14");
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
  // Palaces
  addLine(350, 50, 550, 250, 2);
  addLine(550, 50, 350, 250, 2);
  addLine(350, 750, 550, 950, 2);
  addLine(550, 750, 350, 950, 2);

  const river = document.createElementNS(svgNS, "text");
  river.setAttribute("x", "450");
  river.setAttribute("y", "515");
  river.setAttribute("text-anchor", "middle");
  river.setAttribute("fill", "#5b3716");
  river.setAttribute("font-size", "42");
  river.setAttribute("font-family", "KaiTi, STKaiti, serif");
  river.textContent = "楚 河        漢 界";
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

  for (let r = 0; r < 10; r++) {
    for (let c = 0; c < 9; c++) {
      const sq = squareNameXiangqi(r, c);
      const code = currentState.cells[r * 9 + c];
      const cell = document.createElement("div");
      cell.className = "xq-cell";
      if (selectedSquare === sq) cell.classList.add("selected");
      if (legalTargets.has(sq)) cell.classList.add("legal-dot");
      if (hintTo === sq) cell.classList.add("hint-to");
      if (code) {
        const piece = document.createElement("div");
        piece.className = `xq-piece ${code === code.toUpperCase() ? "red" : "black"}`;
        piece.textContent = XIANGQI_HANZI[code] || code;
        cell.appendChild(piece);
      }
      cell.onclick = () => onChessOrXiangqiClick(sq, code, false);
      grid.appendChild(cell);
    }
  }
  wrap.appendChild(grid);
  container.appendChild(wrap);
}

function renderGomokuBoard(container) {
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
    h.setAttribute("stroke", "#5a3c19"); h.setAttribute("stroke-width", "3");
    svg.appendChild(h);
    const v = document.createElementNS(svgNS, "line");
    v.setAttribute("x1", String(pos)); v.setAttribute("y1", "50");
    v.setAttribute("x2", String(pos)); v.setAttribute("y2", String(total - 50));
    v.setAttribute("stroke", "#5a3c19"); v.setAttribute("stroke-width", "3");
    svg.appendChild(v);
  }
  if (size === 15) {
    for (const [r, c] of [[3, 3], [3, 11], [7, 7], [11, 3], [11, 11]]) {
      const dot = document.createElementNS(svgNS, "circle");
      dot.setAttribute("cx", String(50 + c * 100));
      dot.setAttribute("cy", String(50 + r * 100));
      dot.setAttribute("r", "12");
      dot.setAttribute("fill", "#4a2f12");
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
      cell.className = "gm-cell";
      if (code === "X" || code === "O") {
        const stone = document.createElement("div");
        stone.className = `gm-stone ${code === "X" ? "black" : "white"}`;
        cell.appendChild(stone);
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

function isOwnPiece(code) {
  if (!code) return false;
  const isUpper = code === code.toUpperCase();
  return (currentState.turn === "First" && isUpper) || (currentState.turn === "Second" && !isUpper);
}

function onChessOrXiangqiClick(sq, code, isChess) {
  if (!currentState || currentState.outcome !== "Ongoing") return;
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
    renderBoard();
  }
}

function onGomokuClick(sq, code) {
  if (!currentState || currentState.outcome !== "Ongoing" || code) return;
  applyHumanMove(sq);
}

function applyHumanMove(notation) {
  selectedSquare = null;
  hintMoves = [];
  const res = JSON.parse(engineMod.play_move(notation));
  if (res.error) {
    showToast(res.error);
    return;
  }
  currentState = res;
  renderStatus();
  renderBoard();
  maybeTriggerAutoAi();
}

function maybeTriggerAutoAi() {
  const mode = $("play-mode").value;
  if (currentState.outcome !== "Ongoing") {
    stopWatch();
    return;
  }
  if (
    (mode === "human-first" && currentState.turn === "Second") ||
    (mode === "human-second" && currentState.turn === "First")
  ) {
    setTimeout(() => runAi(true), 40);
  }
}

function runAi(applyMove) {
  if (!engineMod || !currentState || currentState.outcome !== "Ongoing") return;
  const eng = $("engine-select").value;
  const param = parseInt($("engine-param").value, 10) || 3;
  const t0 = performance.now();
  const data = JSON.parse(engineMod.compute_ai(eng, param, 3, applyMove));
  const elapsed = Math.round(performance.now() - t0);

  if (applyMove) {
    selectedSquare = null;
    hintMoves = [];
    currentState = data.state;
    renderStatus();
    renderBoard();
  } else {
    hintMoves = data.top_moves || [];
    renderBoard();
  }

  $("m-best").textContent = data.best_notation || "—";
  $("m-score").textContent = formatScore(data.score, data.mate_in);
  $("m-depth").textContent = String(data.stats.completed_depth);
  $("m-nodes").textContent = `${data.stats.nodes} / ${data.stats.qnodes}`;
  $("m-tt").textContent = `${data.stats.tt_hits} / ${data.stats.tt_cutoffs}`;
  $("m-time").textContent = `${elapsed} ms`;
  $("pv-line").textContent = (data.pv || []).join(" ") || "—";
  updateEvalBar(data.score, data.mate_in, applyMove ? (currentState.turn === "First" ? "Second" : "First") : currentState.turn);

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

function startGame(kind, fen = "") {
  stopWatch();
  currentGameKind = kind;
  selectedSquare = null;
  hintMoves = [];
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
  }, 40);
}

async function init() {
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
  $("btn-ai-step").onclick = () => runAi(true);
  $("btn-hint").onclick = () => runAi(false);
  $("btn-undo").onclick = () => {
    stopWatch();
    hintMoves = [];
    selectedSquare = null;
    const steps = $("play-mode").value.startsWith("human-") ? 2 : 1;
    currentState = JSON.parse(engineMod.undo_move(steps));
    renderStatus();
    renderBoard();
  };
  $("btn-redo").onclick = () => {
    stopWatch();
    hintMoves = [];
    selectedSquare = null;
    currentState = JSON.parse(engineMod.redo_move());
    renderStatus();
    renderBoard();
  };
  $("btn-reset").onclick = () => startGame(currentGameKind, "");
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
        if (!currentState || currentState.outcome !== "Ongoing") {
          stopWatch();
          return;
        }
        runAi(true);
      }, 350);
    }
  };
  $("btn-run-arena").onclick = runArenaInBrowser;

  startGame("chess", "");
}

init();
