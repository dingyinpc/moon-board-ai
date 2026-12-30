// Interactive Visual Salon & Unified MoonBit + Zero-Touch Python Arena for dingyinpc/moon-board-ai
// SVG pieces, boards, presets, rules & 8 native engines are all compiled directly from MoonBit (`web/engine.js`).

import { soundEngine } from "./audio.js?v=20261217e";

let engineMod = null;
const renderChessPieceSvg = (code) => engineMod.render_chess_svg(code);
const renderXiangqiPieceSvg = (code) => engineMod.render_xiangqi_svg(code);
const renderGomokuStoneSvg = (code, isLast = false) => engineMod.render_gomoku_svg(code, Boolean(isLast));

async function loadEngine() {
  const candidates = [
    "./engine.js?v=20261217b",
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
    "无法加载 MoonBit 编译产物。请先运行 `web/build.ps1` 并通过 `node bin/moon-studio.mjs` 启动。"
  );
}

const MOONBIT_ENGINES = [
  { id: "moon:neon", label: "🌙 Gemini 4 Neon", short: "🌙 Gemini 4 Neon", engine: "neon" },
  { id: "moon:hydrogen", label: "🌙 Gemini 4 Hydrogen", short: "🌙 Gemini 4 Hydrogen", engine: "hydrogen" },
  { id: "moon:alphabeta", label: "🌙 MoonBit · Alpha-Beta（PVS+静态+TT）", short: "🌙 MoonBit Alpha-Beta", engine: "alphabeta" },
  { id: "moon:mcts", label: "🌙 MoonBit · UCT MCTS（蒙特卡洛树搜索）", short: "🌙 MoonBit MCTS", engine: "mcts" },
  { id: "moon:beginner", label: "🌙 SDK 预设 · Beginner（新手）", short: "🌙 SDK Beginner", engine: "beginner" },
  { id: "moon:intermediate", label: "🌙 SDK 预设 · Intermediate（进阶）", short: "🌙 SDK Intermediate", engine: "intermediate" },
  { id: "moon:hard", label: "🌙 SDK 预设 · Hard（困难）", short: "🌙 SDK Hard", engine: "hard" },
  { id: "moon:master", label: "🌙 SDK 预设 · Master（大师）", short: "🌙 SDK Master", engine: "master" },
];

// Embedded fallback template in case user downloads template
const FALLBACK_TEMPLATE_PY = `#!/usr/bin/env python3
"""moon-board-ai 极简 Python Bot 模板 — 直接拖入浏览器即可与 MoonBit Neon 零接触自动对弈"""
import random

def choose_move(state: dict) -> dict:
    legal = state["legal_moves"]
    mv = random.choice(legal)
    return {"move": mv, "thought": f"从 {len(legal)} 步合法走法中选择 {mv}"}
`;

let currentGameKind = "chess";
let currentStartFen = "";
let currentState = null;
let selectedSquare = null;
let lastMoveSquares = { from: null, to: null };
let hintMoves = [];
let moveActors = []; // [{ kind: "human"|"moon"|"python", name, timeMs }]

let isAnimating = false;
let isThinking = false;
let isAutoPlaying = false;
let autoTimer = null;
let gameGeneration = 0;

let studioOnline = false;
let builtinBots = [];
let importedBots = []; // [{ id, filename, label, protocol, description, lines, builtin }]

const $ = (id) => document.getElementById(id);

function showToast(msg) {
  const el = $("toast");
  el.textContent = msg;
  el.hidden = false;
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => { el.hidden = true; }, 3200);
}

function getStepDelayMs() {
  return parseInt($("step-delay").value, 10) || 750;
}

function getSideLabels(game) {
  if (game === "xiangqi") return { first: "红方 (Red)", second: "黑方 (Black)" };
  if (game === "gomoku") return { first: "黑子 (先手)", second: "白子 (后手)" };
  return { first: "白方 (White)", second: "黑方 (Black)" };
}

function getController(side) {
  return side === "First" ? $("first-player").value : $("second-player").value;
}

function getControllerMeta(ctrlId) {
  if (!ctrlId || ctrlId === "human") {
    return { kind: "human", short: "👤 人类玩家", engine: null, bot: null };
  }
  const moon = MOONBIT_ENGINES.find((e) => e.id === ctrlId);
  if (moon) {
    return { kind: "moon", short: moon.short, engine: moon.engine, bot: null };
  }
  const py = importedBots.find((b) => b.id === ctrlId) || builtinBots.find((b) => b.id === ctrlId);
  if (py) {
    return { kind: "python", short: `🐍 ${py.label || py.filename}`, engine: null, bot: py };
  }
  return { kind: "human", short: "👤 人类玩家", engine: null, bot: null };
}

function isHumanTurn() {
  if (!currentState || currentState.outcome !== "Ongoing") return false;
  return getController(currentState.turn) === "human";
}

function bothSidesAi() {
  return $("first-player").value !== "human" && $("second-player").value !== "human";
}

function anySideAi() {
  return $("first-player").value !== "human" || $("second-player").value !== "human";
}

function stopAutoPlay() {
  isAutoPlaying = false;
  if (autoTimer) {
    clearTimeout(autoTimer);
    autoTimer = null;
  }
  updateAutoPlayButton();
}

function updateAutoPlayButton() {
  const btn = $("btn-auto-toggle");
  const aiMatch = bothSidesAi();
  btn.hidden = !aiMatch;
  if (!aiMatch) return;
  if (isAutoPlaying) {
    btn.textContent = "⏸ 暂停自动对弈";
    btn.classList.remove("primary");
    btn.classList.add("danger");
  } else {
    btn.textContent = "▶ 开始自动对弈";
    btn.classList.remove("danger");
    btn.classList.add("primary");
  }
}

function getShortSideNames(game) {
  if (game === "xiangqi") return { first: "红", second: "黑" };
  if (game === "gomoku") return { first: "黑", second: "白" };
  return { first: "白", second: "黑" };
}

function renderMatchupBanner() {
  const labels = getSideLabels(currentGameKind);
  $("slot-first-role").textContent = `先手 · ${labels.first}`;
  $("slot-second-role").textContent = `后手 · ${labels.second}`;

  const ongoing = currentState && currentState.outcome === "Ongoing";
  $("slot-first").classList.toggle("active-turn", Boolean(ongoing && currentState.turn === "First"));
  $("slot-second").classList.toggle("active-turn", Boolean(ongoing && currentState.turn === "Second"));
  updateAutoPlayButton();
}

function appendBotLog(lines, header = "") {
  const box = $("bot-io-log");
  const prefix = box.dataset.hasContent === "1" ? box.textContent + "\n" : "";
  const chunk = (header ? `${header}\n` : "") + lines.join("\n");
  const combined = (prefix + chunk).split("\n").slice(-60).join("\n");
  box.textContent = combined;
  box.dataset.hasContent = "1";
  box.scrollTop = box.scrollHeight;
}

function clearBotLog() {
  const box = $("bot-io-log");
  box.dataset.hasContent = "0";
  box.textContent =
    "导入并运行 Python 脚本后，这里将实时展示每一手发送给脚本的 FEN / 合法走法、脚本返回的 bestmove 与 MoonBit 规则裁判核验结果。";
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
  if (score === null || score === undefined) return "—";
  return `${score >= 0 ? "+" : ""}${score} cp`;
}

function setEvalBarWinRate(firstPct, badgeText) {
  const clamped = Math.max(0, Math.min(100, Math.round(firstPct)));
  const secondPct = 100 - clamped;
  const barHeight = Math.max(4, Math.min(96, clamped));
  const names = getShortSideNames(currentGameKind);
  $("eval-bar-fill").style.height = `${barHeight}%`;
  $("eval-bar-label").textContent = badgeText;
  $("eval-pct-first").textContent = `${names.first} ${clamped}%`;
  $("eval-pct-second").textContent = `${names.second} ${secondPct}%`;
}

function updateEvalBar(score, mateIn, turn) {
  if (currentState && currentState.outcome !== "Ongoing") {
    if (currentState.outcome === "WinFirst") {
      setEvalBarWinRate(100, "胜");
      return;
    }
    if (currentState.outcome === "WinSecond") {
      setEvalBarWinRate(0, "胜");
      return;
    }
    setEvalBarWinRate(50, "和");
    return;
  }
  if (score === null || score === undefined) return;
  let firstPct = 50;
  let badge = "0";
  if (mateIn !== null && mateIn !== undefined) {
    const win = mateIn > 0;
    firstPct = turn === "First" ? (win ? 99 : 1) : (win ? 1 : 99);
    badge = `M${Math.abs(mateIn)}`;
  } else {
    const firstScore = turn === "First" ? score : -score;
    const scaleK =
      currentGameKind === "xiangqi"
        ? 0.00263158
        : currentGameKind === "gomoku"
          ? 0.00071429
          : 0.00368208;
    const z = Math.max(-10, Math.min(10, firstScore * scaleK));
    firstPct = Math.max(1, Math.min(99, Math.round(100 / (1 + Math.exp(-z)))));
    badge = firstScore > 0 ? `+${firstScore}` : `${firstScore}`;
  }
  setEvalBarWinRate(firstPct, badge);
}

function refreshLiveWinRate() {
  if (!engineMod || !currentState) return;
  if (typeof engineMod.evaluate_position === "function") {
    try {
      const ev = JSON.parse(engineMod.evaluate_position());
      if (ev && typeof ev.first_win_pct === "number") {
        setEvalBarWinRate(ev.first_win_pct, ev.badge || "0");
        return;
      }
    } catch (_) {
      // fall through
    }
  }
  if (currentState.outcome !== "Ongoing") {
    updateEvalBar(0, null, currentState.turn);
  }
}

function resetTelemetry() {
  $("telemetry-actor").textContent = "待落子";
  $("m-best").textContent = "—";
  $("m-score").textContent = "—";
  $("m-depth").textContent = "—";
  $("m-nodes").textContent = "—";
  $("m-tt").textContent = "—";
  $("m-time").textContent = "—";
  $("pv-label").textContent = "主变路径 (PV)：";
  $("pv-line").textContent = "—";
  setEvalBarWinRate(50, "0");
  $("top-moves-list").innerHTML =
    `<div class="empty-hint">点击「提示 Top-3」或让 MoonBit 落子查看候选分析</div>`;
}

function showGameOverBanner(state) {
  if (!state || state.outcome === "Ongoing") {
    $("gameover-banner").hidden = true;
    return;
  }
  const g = state.game;
  const labels = getSideLabels(g);
  const firstMeta = getControllerMeta($("first-player").value);
  const secondMeta = getControllerMeta($("second-player").value);

  let title = "平局和棋";
  let icon = "⚖";
  if (state.outcome === "WinFirst") {
    title = `${labels.first} 获胜！`;
    icon = g === "xiangqi" ? "帥" : g === "chess" ? "♔" : "●";
  } else if (state.outcome === "WinSecond") {
    title = `${labels.second} 获胜！`;
    icon = g === "xiangqi" ? "將" : g === "chess" ? "♚" : "○";
  }
  $("gameover-icon").textContent = icon;
  $("gameover-title").textContent = title;
  $("gameover-sub").textContent = `${firstMeta.short} vs ${secondMeta.short} · 共 ${state.ply} 步`;
  $("gameover-banner").hidden = false;
  soundEngine.playGameOver(state.outcome);
}

// ==========================================
// Python Studio Backend Integration
// ==========================================

function rebuildPlayerSelects(preserveSelection = true) {
  const prevFirst = preserveSelection ? $("first-player").value : "moon:master";
  const prevSecond = preserveSelection ? $("second-player").value : "moon:neon";

  const buildOptions = (sel) => {
    sel.innerHTML = "";

    const grpHuman = document.createElement("optgroup");
    grpHuman.label = "人类操作";
    const optHuman = document.createElement("option");
    optHuman.value = "human";
    optHuman.textContent = "👤 人类玩家";
    grpHuman.appendChild(optHuman);
    sel.appendChild(grpHuman);

    if (importedBots.length > 0) {
      const grpPy = document.createElement("optgroup");
      grpPy.label = "已导入的 Python 脚本";
      for (const b of importedBots) {
        const opt = document.createElement("option");
        opt.value = b.id;
        opt.textContent = `🐍 ${b.label || b.filename} (${b.protocol === "function" ? "choose_move" : "UCI"})`;
        grpPy.appendChild(opt);
      }
      sel.appendChild(grpPy);
    }

    const grpMoon = document.createElement("optgroup");
    grpMoon.label = "MoonBit 内置引擎（浏览器本地 Wasm/JS）";
    for (const eng of MOONBIT_ENGINES) {
      const opt = document.createElement("option");
      opt.value = eng.id;
      opt.textContent = eng.label;
      grpMoon.appendChild(opt);
    }
    sel.appendChild(grpMoon);
  };

  buildOptions($("first-player"));
  buildOptions($("second-player"));

  const hasOpt = (sel, val) => Array.from(sel.options).some((o) => o.value === val);
  $("first-player").value = hasOpt($("first-player"), prevFirst) ? prevFirst : "moon:master";
  $("second-player").value = hasOpt($("second-player"), prevSecond) ? prevSecond : "moon:neon";
  renderMatchupBanner();
}

function renderBuiltinButtons() {
  const bar = $("builtin-bots-bar");
  bar.innerHTML = "";
  if (!studioOnline) {
    bar.innerHTML = `<span class="empty-hint">当前为零 Python 纯 MoonBit 模式（无需 Python 即可玩全部 8 个 MoonBit 引擎）</span>`;
    return;
  }
  for (const b of builtinBots) {
    const already = importedBots.some((x) => x.id === b.id);
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "builtin-import-btn";
    btn.title = b.description;
    btn.textContent = already ? `✓ ${b.label}` : `+ ${b.label}`;
    btn.onclick = () => importBuiltinBot(b.id);
    bar.appendChild(btn);
  }
}

function renderImportedBots() {
  const list = $("imported-bots-list");
  list.innerHTML = "";
  if (importedBots.length === 0) {
    list.innerHTML = `<div class="empty-hint">尚未导入脚本 —— 点击上方「一键导入」或直接拖入 <code>.py</code> 文件</div>`;
    return;
  }

  for (const bot of importedBots) {
    const card = document.createElement("div");
    card.className = "imported-bot-item";

    const top = document.createElement("div");
    top.className = "imported-bot-top";
    const nameEl = document.createElement("span");
    nameEl.className = "imported-bot-name";
    nameEl.innerHTML = `🐍 ${escapeHtml(bot.label || bot.filename)} <span class="proto-pill">${bot.protocol === "function" ? "choose_move" : "UCI/UCCI"}</span>`;
    const metaEl = document.createElement("span");
    metaEl.className = "mini-label";
    metaEl.textContent = `${bot.filename} · ${bot.lines} 行`;
    top.appendChild(nameEl);
    top.appendChild(metaEl);

    const actions = document.createElement("div");
    actions.className = "imported-bot-actions";

    const btnVsHuman = document.createElement("button");
    btnVsHuman.type = "button";
    btnVsHuman.className = "mini-action primary";
    btnVsHuman.textContent = "👤 人机对战";
    btnVsHuman.onclick = () => {
      stopAutoPlay();
      $("first-player").value = "human";
      $("second-player").value = bot.id;
      renderMatchupBanner();
      showToast(`已切换：你（先手）vs 🐍 ${bot.label || bot.filename}，请落子！`);
      maybeTriggerNextTurn();
    };

    const btnVsMoon = document.createElement("button");
    btnVsMoon.type = "button";
    btnVsMoon.className = "mini-action primary";
    btnVsMoon.textContent = "🌙 对阵 MoonBit";
    btnVsMoon.onclick = () => {
      stopAutoPlay();
      $("first-player").value = "moon:alphabeta";
      $("second-player").value = bot.id;
      renderMatchupBanner();
      showToast(`已就绪：MoonBit Alpha-Beta vs 🐍 ${bot.label || bot.filename}，点击「▶ 开始自动对弈」或「⏭ 走一步」观看！`);
    };

    const btnCode = document.createElement("button");
    btnCode.type = "button";
    btnCode.className = "mini-action";
    btnCode.textContent = "查看源码";
    btnCode.onclick = () => openCodeModal(bot.id);

    const btnDel = document.createElement("button");
    btnDel.type = "button";
    btnDel.className = "mini-action danger";
    btnDel.textContent = "移除";
    btnDel.onclick = () => removeImportedBot(bot.id);

    actions.appendChild(btnVsHuman);
    actions.appendChild(btnVsMoon);
    actions.appendChild(btnCode);
    actions.appendChild(btnDel);

    card.appendChild(top);
    card.appendChild(actions);
    list.appendChild(card);
  }
}

function escapeHtml(s) {
  return String(s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

const STUDIO_CLIENT_ID = `tab_${Math.random().toString(36).slice(2, 10)}_${Date.now()}`;
let studioEventSource = null;
let heartbeatTimer = null;
let leaveSent = false;

function startStudioLifecycle() {
  // Primary: persistent SSE TCP stream — OS kernel notifies server immediately (<50ms) when browser/tab closes,
  // even if the tab is in the background or the browser is closed abruptly without firing beforeunload!
  if (typeof EventSource !== "undefined" && !studioEventSource) {
    try {
      studioEventSource = new EventSource(`/api/events?client_id=${encodeURIComponent(STUDIO_CLIENT_ID)}`);
    } catch (_) {}
  }

  // Secondary fallback heartbeat
  if (heartbeatTimer) clearInterval(heartbeatTimer);
  heartbeatTimer = setInterval(() => {
    fetch("/api/heartbeat", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ client_id: STUDIO_CLIENT_ID }),
      keepalive: true,
    }).catch(() => {});
  }, 5000);

  const sendLeave = () => {
    if (leaveSent) return;
    leaveSent = true;
    if (studioEventSource) {
      try { studioEventSource.close(); } catch (_) {}
      studioEventSource = null;
    }
    const payload = JSON.stringify({ client_id: STUDIO_CLIENT_ID });
    if (navigator.sendBeacon) {
      navigator.sendBeacon("/api/client-leave", new Blob([payload], { type: "application/json" }));
    } else {
      fetch("/api/client-leave", { method: "POST", body: payload, keepalive: true }).catch(() => {});
    }
  };
  window.addEventListener("pagehide", sendLeave);
  window.addEventListener("beforeunload", sendLeave);

  const exitBtn = $("btn-shutdown-server");
  if (exitBtn) {
    exitBtn.hidden = false;
    exitBtn.onclick = async () => {
      stopAutoPlay();
      leaveSent = true;
      if (studioEventSource) {
        try { studioEventSource.close(); } catch (_) {}
        studioEventSource = null;
      }
      if (heartbeatTimer) { clearInterval(heartbeatTimer); heartbeatTimer = null; }
      try {
        await fetch("/api/shutdown", { method: "POST" });
      } catch (_) {}
      const statusEl = $("studio-status");
      if (statusEl) {
        statusEl.textContent = "○ 本地服务与全部进程已安全关闭";
        statusEl.className = "studio-status offline";
      }
      showToast("已安全关闭本地服务与全部后台进程，你可以直接关闭此页面。");
      setTimeout(() => { try { window.close(); } catch (_) {} }, 350);
    };
  }
}

async function probeStudioBackend() {
  const statusEl = $("studio-status");
  try {
    const resp = await fetch(`/api/health?client_id=${encodeURIComponent(STUDIO_CLIENT_ID)}`, { cache: "no-store" });
    if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
    const data = await resp.json();
    if (!data.ok) throw new Error("not ok");
    studioOnline = Boolean(data.python_available ?? true);
    builtinBots = data.builtin_bots || [];
    importedBots = data.imported_bots || [];
    statusEl.textContent = studioOnline
      ? `● MoonBit · Py ${data.python_version} 就绪`
      : "● 纯 MoonBit 零 Python";
    statusEl.title = studioOnline
      ? `MoonBit 原生主驱，本机 Python ${data.python_version} 以当前用户权限运行，请仅导入可信脚本`
      : "纯 MoonBit 原生驱动，零 Python 即可畅玩全部 8 个引擎";
    statusEl.className = "studio-status connected";
    startStudioLifecycle();
  } catch (_) {
    studioOnline = false;
    builtinBots = [];
    importedBots = [];
    statusEl.textContent = "● 纯 MoonBit 零 Python 驱动";
    statusEl.className = "studio-status connected";
  }
  renderBuiltinButtons();
  renderImportedBots();
  rebuildPlayerSelects(true);
}

async function importBuiltinBot(builtinId) {
  if (!studioOnline) {
    showToast("请先通过 node bin/moon-studio.mjs 启动本地服务（并确保本机已安装 Python 3）");
    return;
  }
  try {
    const resp = await fetch("/api/bots/import", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ builtin_id: builtinId }),
    });
    const data = await resp.json();
    if (!resp.ok || !data.ok) throw new Error(data.error || "导入失败");
    importedBots = data.imported_bots || importedBots;
    onBotImportedSuccess(data.bot);
  } catch (err) {
    showToast(`导入失败：${err.message}`);
  }
}

async function importPythonFile(file) {
  if (!file) return;
  if (!file.name.toLowerCase().endsWith(".py")) {
    showToast("请拖入 .py 后缀的 Python 脚本文件");
    return;
  }
  if (!studioOnline) {
    showToast("请运行 node bin/moon-studio.mjs 启动统一服务（且本机已安装 Python 3）以执行 .py 脚本");
    return;
  }
  try {
    const code = await file.text();
    const resp = await fetch("/api/bots/import", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ filename: file.name, code }),
    });
    const data = await resp.json();
    if (!resp.ok || !data.ok) throw new Error(data.error || "导入失败");
    importedBots = data.imported_bots || importedBots;
    onBotImportedSuccess(data.bot);
  } catch (err) {
    showToast(`导入失败：${err.message}`);
  }
}

function onBotImportedSuccess(bot) {
  renderBuiltinButtons();
  renderImportedBots();
  rebuildPlayerSelects(true);
  soundEngine.playSelect();
  const zeroTouch = Boolean($("chk-zero-touch")?.checked);
  if (zeroTouch) {
    stopAutoPlay();
    if (!currentState || currentState.outcome !== "Ongoing") {
      startGame(currentGameKind, currentStartFen);
    }
    $("first-player").value = "moon:neon";
    $("second-player").value = bot.id;
    renderStatus();
    appendBotLog(
      [
        `[零接触导入成功] ${bot.label || bot.filename} (${bot.lines} 行 · 协议: ${bot.protocol === "function" ? "def choose_move(state)" : "UCI/UCCI"})`,
        `已自动配对 🌙 Gemini 4 Neon (先手) vs 🐍 ${bot.label || bot.filename} (后手) 并立即开始自动对弈！`,
      ],
      `--- 🚀 零接触自动对弈启动 ---`
    );
    showToast(`已导入 🐍 ${bot.label || bot.filename}，零接触自动开打！`);
    isAutoPlaying = true;
    updateAutoPlayButton();
    stepCurrentPlayer().then((ok) => {
      if (ok && isAutoPlaying && currentState?.outcome === "Ongoing") {
        scheduleNextAutoStep();
      } else if (!ok) {
        stopAutoPlay();
      }
    });
    return;
  }
  $("second-player").value = bot.id;
  renderMatchupBanner();
  appendBotLog(
    [
      `[导入成功] ${bot.label || bot.filename} [${bot.filename}] (${bot.lines} 行 · 协议: ${bot.protocol === "function" ? "def choose_move(state)" : "UCI/UCCI"})`,
      `已自动设为后手对手：现在你可以直接在棋盘落子进行人机对弈，或点击「开始自动对弈」！`,
    ],
    `--- 🐍 Python 脚本就绪 ---`
  );
  showToast(`已导入 🐍 ${bot.label || bot.filename} 并设为后手对手！`);
  maybeTriggerNextTurn();
}

async function removeImportedBot(botId) {
  stopAutoPlay();
  try {
    const resp = await fetch("/api/bots/remove", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ bot_id: botId }),
    });
    const data = await resp.json();
    if (data.ok) {
      importedBots = data.imported_bots || [];
      if ($("first-player").value === botId) $("first-player").value = "human";
      if ($("second-player").value === botId) $("second-player").value = "moon:neon";
      renderBuiltinButtons();
      renderImportedBots();
      rebuildPlayerSelects(true);
      showToast("已移除该 Python 脚本");
    }
  } catch (err) {
    showToast(`移除失败：${err.message}`);
  }
}

async function openCodeModal(botId) {
  if (!studioOnline) return;
  try {
    const resp = await fetch(`/api/bots/source?id=${encodeURIComponent(botId)}`);
    const data = await resp.json();
    if (!data.ok) throw new Error(data.error || "读取失败");
    $("code-modal-title").textContent = `🐍 ${data.label || data.filename}`;
    $("code-modal-meta").textContent = `${data.filename} · ${data.lines} 行 · 协议：${data.protocol === "function" ? "def choose_move(state)" : "UCI/UCCI"}`;
    $("code-modal-body").textContent = data.code;
    $("code-modal").hidden = false;
  } catch (err) {
    showToast(`无法查看源码：${err.message}`);
  }
}

async function downloadTemplatePy() {
  const code = FALLBACK_TEMPLATE_PY;
  const blob = new Blob([code], { type: "text/x-python;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = "my_model_bot.py";
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(url);
  showToast("已下载 my_model_bot.py 模板，交给你想评测的模型编写后拖回页面即可对战！");
}

// ==========================================
// Rich Animation & Particle Effects Engine
// ==========================================

function spawnCaptureParticles(rect, isXiangqi) {
  const cx = rect.left + rect.width / 2;
  const cy = rect.top + rect.height / 2;

  const ring = document.createElement("div");
  ring.className = "capture-ring";
  ring.style.left = `${cx}px`;
  ring.style.top = `${cy}px`;
  ring.style.width = `${rect.width * 0.9}px`;
  ring.style.height = `${rect.height * 0.9}px`;
  document.body.appendChild(ring);
  setTimeout(() => ring.remove(), 440);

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

async function transitionWithAnimation(prevState, nextState, notation) {
  const game = nextState.game;

  if (game === "gomoku") {
    lastMoveSquares = { from: null, to: notation };
    currentState = nextState;
    renderStatus();
    renderBoard(notation);
    const toCell = findCellElement(notation);
    if (toCell) {
      spawnGomokuRipple(toCell.getBoundingClientRect());
    }
    soundEngine.playMove("gomoku");
    if (nextState.outcome !== "Ongoing") {
      stopAutoPlay();
      setTimeout(() => showGameOverBanner(nextState), 280);
    }
    return;
  }

  const fromSq = notation && notation.length >= 4 ? notation.slice(0, 2) : null;
  const toSq = notation && notation.length >= 4 ? notation.slice(2, 4) : null;
  const isPromo = game === "chess" && notation && notation.length === 5;
  const movedPiece = fromSq ? getPieceAtSquare(prevState, fromSq) : "";
  const targetPieceBefore = toSq ? getPieceAtSquare(prevState, toSq) : "";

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

    const flights = [animatePieceGlide(fromRect, toRect, pieceHtml, 245)];
    if (castleRook && rookFromRect && rookToRect) {
      flights.push(animatePieceGlide(rookFromRect, rookToRect, renderChessPieceSvg(castleRook[2]), 265));
    }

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
    stopAutoPlay();
    setTimeout(() => showGameOverBanner(nextState), 300);
  }
}

// ==========================================
// Rendering Functions
// ==========================================

function renderPresets() {
  const bar = $("preset-bar");
  bar.innerHTML = "";
  const list = engineMod ? JSON.parse(engineMod.get_presets(currentGameKind)) : [];
  for (const item of list) {
    const btn = document.createElement("button");
    btn.className = "preset-chip";
    btn.textContent = item.label;
    btn.onclick = () => {
      startGame(currentGameKind, item.fen);
      window.scrollTo({ top: 0, behavior: "smooth" });
      showToast(`已载入局面：${item.label}`);
    };
    bar.appendChild(btn);
  }
  $("fen-bar").style.display = currentGameKind === "gomoku" ? "none" : "flex";
  $("promo-label").style.display = currentGameKind === "chess" ? "flex" : "none";
}

function renderStatus() {
  if (!currentState) return;
  const labels = getSideLabels(currentState.game);
  const turnLabel = currentState.turn === "First" ? labels.first : labels.second;
  const activeCtrl = getControllerMeta(getController(currentState.turn));
  $("status-turn").textContent = `当前行棋：${turnLabel} · ${activeCtrl.short}${currentState.in_check ? " · 将军!" : ""}`;

  let outText = "进行中";
  if (currentState.outcome === "WinFirst") outText = `终局：${labels.first} 胜`;
  else if (currentState.outcome === "WinSecond") outText = `终局：${labels.second} 胜`;
  else if (currentState.outcome === "Draw") outText = "终局：和棋";
  $("status-outcome").textContent = outText;
  $("status-ply").textContent = `第 ${currentState.ply} 步`;
  $("btn-undo").disabled = !currentState.can_undo;
  $("btn-redo").disabled = !currentState.can_redo;
  $("fen-input").value = currentState.fen || "";

  renderMatchupBanner();

  const hist = $("history-list");
  hist.innerHTML = "";
  $("history-count").textContent = `${currentState.history.length} 步`;
  currentState.history.forEach((mv, idx) => {
    const meta = moveActors[idx];
    const badge = meta ? (meta.kind === "python" ? "🐍" : meta.kind === "moon" ? "🌙" : "👤") : "";
    const span = document.createElement("span");
    span.className = `hist-item${meta?.kind === "python" ? " py-move" : ""}`;
    span.title = meta ? `${meta.name}${meta.timeMs != null ? ` (${meta.timeMs} ms)` : ""}` : "";
    span.textContent = `${idx + 1}. ${badge ? badge + " " : ""}${mv}`;
    hist.appendChild(span);
  });
  hist.scrollTop = hist.scrollHeight;
}

function renderBoard(justLandedSq = null, hiddenSquares = new Set()) {
  const container = $("board-container");
  container.innerHTML = "";
  if (!currentState) return;
  const frame = $("board-frame");
  if (frame) {
    frame.classList.toggle("game-xiangqi", currentState.game === "xiangqi");
  }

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

function renderXiangqiBoard(container, justLandedSq, hiddenSquares) {
  const wrap = document.createElement("div");
  wrap.className = "xiangqi-wrap";
  wrap.innerHTML = engineMod.render_xiangqi_board_svg();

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
  wrap.innerHTML = engineMod.render_gomoku_board_svg(size);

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
// Turn Execution: Human, MoonBit, & Python
// ==========================================

function isOwnPiece(code) {
  if (!code) return false;
  const isUpper = code === code.toUpperCase();
  return (currentState.turn === "First" && isUpper) || (currentState.turn === "Second" && !isUpper);
}

function onChessOrXiangqiClick(sq, code, isChess) {
  if (isAnimating || isThinking || !currentState || currentState.outcome !== "Ongoing") return;
  if (!isHumanTurn() && isAutoPlaying) return;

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
  if (isAnimating || isThinking || !currentState || currentState.outcome !== "Ongoing" || code) return;
  if (!isHumanTurn() && isAutoPlaying) return;
  applyHumanMove(sq);
}

async function applyHumanMove(notation) {
  const prevState = currentState;
  const myGen = gameGeneration;
  selectedSquare = null;
  hintMoves = [];
  const res = JSON.parse(engineMod.play_move(notation));
  if (res.error) {
    showToast(res.error);
    return;
  }
  moveActors = moveActors.slice(0, prevState.history.length);
  moveActors.push({ kind: "human", name: "人类玩家", timeMs: null });
  await transitionWithAnimation(prevState, res, notation);
  if (gameGeneration !== myGen) return;
  refreshLiveWinRate();
  maybeTriggerNextTurn();
}

function maybeTriggerNextTurn() {
  if (!currentState || currentState.outcome !== "Ongoing") {
    stopAutoPlay();
    return;
  }
  const ctrl = getController(currentState.turn);
  if (ctrl === "human") return;

  // In Human vs AI mode (one side is human), automatically respond after a short natural beat!
  if (!bothSidesAi()) {
    const myGen = gameGeneration;
    setTimeout(() => {
      if (gameGeneration !== myGen || isThinking || isAnimating) return;
      if (!currentState || currentState.outcome !== "Ongoing") return;
      if (getController(currentState.turn) !== "human") {
        stepCurrentPlayer();
      }
    }, 180);
    return;
  }

  // In AI vs AI mode, continue step-by-step only if user started auto-play
  if (isAutoPlaying) {
    scheduleNextAutoStep();
  }
}

function scheduleNextAutoStep() {
  if (autoTimer) clearTimeout(autoTimer);
  const myGen = gameGeneration;
  autoTimer = setTimeout(async () => {
    autoTimer = null;
    if (!isAutoPlaying || gameGeneration !== myGen) return;
    if (!currentState || currentState.outcome !== "Ongoing") {
      stopAutoPlay();
      return;
    }
    if (isThinking || isAnimating) {
      scheduleNextAutoStep();
      return;
    }
    const ok = await stepCurrentPlayer();
    if (ok && isAutoPlaying && gameGeneration === myGen && currentState?.outcome === "Ongoing") {
      scheduleNextAutoStep();
    } else if (!ok) {
      stopAutoPlay();
    }
  }, getStepDelayMs());
}

async function stepCurrentPlayer() {
  if (isAnimating || isThinking || !engineMod || !currentState || currentState.outcome !== "Ongoing") {
    return false;
  }
  const ctrlId = getController(currentState.turn);
  const meta = getControllerMeta(ctrlId);

  if (meta.kind === "python") {
    return await runPythonMove(meta.bot);
  }
  // If current turn is Human and user explicitly clicked "走一步 (Step)", use MoonBit Alpha-Beta to step!
  const engineName = meta.kind === "moon" ? meta.engine : "alphabeta";
  const engineLabel = meta.kind === "moon" ? meta.short : "🌙 MoonBit Alpha-Beta";
  return await runMoonBitMove(engineName, engineLabel, true);
}

async function runMoonBitMove(engineName, engineLabel, applyMove) {
  if (isAnimating || isThinking || !engineMod || !currentState || currentState.outcome !== "Ongoing") {
    return false;
  }
  const rawParam = parseInt($("engine-param").value, 10) || 3;
  const param =
    engineName === "mcts"
      ? rawParam < 20
        ? 120
        : rawParam
      : rawParam > 6
        ? 3
        : rawParam;
  const prevState = currentState;
  const myGen = gameGeneration;

  isThinking = true;
  $("thinking-text").textContent = `${engineLabel} 思考中...`;
  $("thinking-badge").hidden = false;
  await new Promise((r) => setTimeout(r, 18));

  let data;
  let elapsed;
  try {
    const t0 = performance.now();
    data = JSON.parse(engineMod.compute_ai(engineName, param, 3, applyMove));
    elapsed = Math.round(performance.now() - t0);
  } finally {
    isThinking = false;
    $("thinking-badge").hidden = true;
  }

  if (gameGeneration !== myGen) return false;

  $("telemetry-actor").textContent = engineLabel;
  $("m-best").textContent = data.best_notation || "—";
  $("m-score").textContent = formatScore(data.score, data.mate_in);
  $("m-depth").textContent = data.note ? data.note : `深度 ${data.stats.completed_depth}`;
  $("m-nodes").textContent = `${data.stats.nodes} / ${data.stats.qnodes}`;
  $("m-tt").textContent = `${data.stats.tt_hits} / ${data.stats.tt_cutoffs}`;
  $("m-time").textContent = `${elapsed} ms`;
  $("pv-label").textContent = "主变路径 (PV)：";
  $("pv-line").textContent = (data.pv || []).join(" ") || "—";

  renderTopMovesList(data.top_moves || [], applyMove);

  if (applyMove) {
    selectedSquare = null;
    hintMoves = [];
    moveActors = moveActors.slice(0, prevState.history.length);
    moveActors.push({ kind: "moon", name: engineLabel, timeMs: elapsed });
    const noteSuffix = data.note ? ` | ${data.note}` : "";
    appendBotLog(
      [
        `[第 ${prevState.ply + 1} 步] ${engineLabel} -> ${data.best_notation} | 评估 ${formatScore(data.score, data.mate_in)} | 深度 ${data.stats.completed_depth}${noteSuffix} | ${elapsed} ms`,
      ]
    );
    await transitionWithAnimation(prevState, data.state, data.best_notation);
    if (gameGeneration !== myGen) return false;
    refreshLiveWinRate();
    if (!bothSidesAi()) {
      maybeTriggerNextTurn();
    }
    return true;
  } else {
    hintMoves = data.top_moves || [];
    soundEngine.playSelect();
    renderBoard();
    refreshLiveWinRate();
    return true;
  }
}

async function runPythonMove(bot) {
  if (!studioOnline) {
    showToast("请使用 node bin/moon-studio.mjs 启动统一服务（且本机已安装 Python 3）");
    return false;
  }
  const prevState = currentState;
  const myGen = gameGeneration;
  const depth = Math.max(1, Math.min(parseInt($("engine-param").value, 10) || 2, 6));

  const botTitle = bot.label || bot.filename;
  isThinking = true;
  $("thinking-text").textContent = `🐍 ${botTitle} 计算中...`;
  $("thinking-badge").hidden = false;

  let data;
  try {
    const resp = await fetch("/api/bots/move", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        bot_id: bot.id,
        game: prevState.game,
        start_fen: currentStartFen,
        fen: prevState.fen || "",
        moves: prevState.history || [],
        legal_moves: prevState.legal_moves || [],
        cells: prevState.cells || [],
        rows: prevState.rows,
        cols: prevState.cols,
        turn: prevState.turn,
        ply: prevState.ply,
        depth,
      }),
    });
    data = await resp.json();
    if (!resp.ok || !data.ok) {
      throw new Error(data.error || `HTTP ${resp.status}`);
    }
  } catch (err) {
    isThinking = false;
    $("thinking-badge").hidden = true;
    appendBotLog([`[错误] 🐍 ${botTitle}: ${err.message}`]);
    showToast(`Python 脚本出错：${err.message}`);
    return false;
  }

  isThinking = false;
  $("thinking-badge").hidden = true;
  if (gameGeneration !== myGen) return false;

  const move = (data.move || "").trim();
  const logLines = [...(data.io_log || [])];
  if (!move) {
    logLines.push(`✗ 脚本未返回有效走法`);
    appendBotLog(logLines, `--- 第 ${prevState.ply + 1} 步 · 🐍 ${botTitle} ---`);
    showToast(`Python 脚本 ${botTitle} 未返回走法`);
    return false;
  }

  // Strictly validate & apply Python bot's move via compiled MoonBit engine!
  const applied = JSON.parse(engineMod.play_move(move));
  if (applied.error) {
    logLines.push(`✗ MoonBit 规则裁判拒收非法走法 "${move}": ${applied.error}`);
    appendBotLog(logLines, `--- 第 ${prevState.ply + 1} 步 · 🐍 ${botTitle} ---`);
    showToast(`🐍 ${botTitle} 输出了非法走法 "${move}"，已被 MoonBit 裁判拦截！`);
    return false;
  }

  logLines.push(`✓ MoonBit 规则裁判核验合法，落子 ${move}（耗时 ${data.time_ms} ms）`);
  appendBotLog(logLines, `--- 第 ${prevState.ply + 1} 步 · 🐍 ${botTitle} ---`);

  $("telemetry-actor").textContent = `🐍 ${botTitle}`;
  $("m-best").textContent = move;
  $("m-score").textContent = data.score != null ? formatScore(data.score, null) : "脚本自评";
  $("m-depth").textContent = data.protocol === "function" ? "choose_move" : data.protocol.toUpperCase();
  $("m-nodes").textContent = "外部 Python";
  $("m-tt").textContent = "MoonBit 核验 ✓";
  $("m-time").textContent = `${data.time_ms} ms`;
  $("pv-label").textContent = "脚本思考说明：";
  $("pv-line").textContent = data.thought || `${botTitle} 返回走法 ${move}`;

  selectedSquare = null;
  hintMoves = [];
  moveActors = moveActors.slice(0, prevState.history.length);
  moveActors.push({ kind: "python", name: botTitle, timeMs: data.time_ms });

  await transitionWithAnimation(prevState, applied, move);
  if (gameGeneration !== myGen) return false;
  refreshLiveWinRate();
  if (!bothSidesAi()) {
    maybeTriggerNextTurn();
  }
  return true;
}

function renderTopMovesList(topMoves, isApplied) {
  const list = $("top-moves-list");
  list.innerHTML = "";
  if (!topMoves.length) {
    list.innerHTML = `<div class="empty-hint">暂无 Top-K 候选数据</div>`;
    return;
  }
  for (let i = 0; i < topMoves.length; i++) {
    const m = topMoves[i];
    const row = document.createElement("div");
    row.className = "top-move-row";
    row.innerHTML = `<span><strong>#${i + 1} ${escapeHtml(m.notation)}</strong></span><span>${m.score} cp${m.visits > 0 ? ` · ${m.visits} visits (${m.win_rate_pct}%)` : ""}</span>`;
    row.onclick = () => {
      if (!isApplied && currentState.outcome === "Ongoing" && !isThinking && !isAnimating) {
        applyHumanMove(m.notation);
      }
    };
    list.appendChild(row);
  }
}

function startGame(kind, fen = "") {
  stopAutoPlay();
  gameGeneration += 1;
  isAnimating = false;
  isThinking = false;
  $("thinking-badge").hidden = true;

  currentGameKind = kind;
  currentStartFen = fen || "";
  selectedSquare = null;
  lastMoveSquares = { from: null, to: null };
  hintMoves = [];
  moveActors = [];
  $("gameover-banner").hidden = true;
  resetTelemetry();

  document.querySelectorAll(".tab").forEach((t) => {
    t.classList.toggle("active", t.dataset.game === kind);
  });
  renderPresets();

  if (typeof engineMod.set_variety_seed === "function") {
    const freshSeed = ((Date.now() ^ Math.floor(Math.random() * 0x7fffffff)) & 0x7fffffff) || 1;
    engineMod.set_variety_seed(freshSeed);
  }
  const res = JSON.parse(engineMod.create_game(kind, fen));
  if (res.error) {
    showToast(res.error);
    return;
  }
  currentState = res;
  renderStatus();
  renderBoard();
  refreshLiveWinRate();
  maybeTriggerNextTurn();
}

// ==========================================
// Drag-and-Drop Setup (.py anywhere or in box)
// ==========================================

function setupDragAndDrop() {
  const dropzone = $("py-dropzone");
  const fileInput = $("py-file-input");
  const overlay = $("global-drop-overlay");
  let dragCounter = 0;

  dropzone.onclick = () => fileInput.click();
  dropzone.onkeydown = (e) => {
    if (e.key === "Enter" || e.key === " ") {
      e.preventDefault();
      fileInput.click();
    }
  };
  fileInput.onchange = () => {
    if (fileInput.files?.[0]) {
      importPythonFile(fileInput.files[0]);
      fileInput.value = "";
    }
  };

  dropzone.addEventListener("dragover", (e) => {
    e.preventDefault();
    dropzone.classList.add("drag-over");
  });
  dropzone.addEventListener("dragleave", () => {
    dropzone.classList.remove("drag-over");
  });
  dropzone.addEventListener("drop", (e) => {
    e.preventDefault();
    e.stopPropagation();
    dropzone.classList.remove("drag-over");
    overlay.hidden = true;
    dragCounter = 0;
    const f = e.dataTransfer?.files?.[0];
    if (f) importPythonFile(f);
  });

  window.addEventListener("dragenter", (e) => {
    if (e.dataTransfer?.types?.includes("Files")) {
      dragCounter += 1;
      overlay.hidden = false;
    }
  });
  window.addEventListener("dragover", (e) => {
    if (e.dataTransfer?.types?.includes("Files")) {
      e.preventDefault();
    }
  });
  window.addEventListener("dragleave", () => {
    dragCounter = Math.max(0, dragCounter - 1);
    if (dragCounter === 0) overlay.hidden = true;
  });
  window.addEventListener("drop", (e) => {
    if (e.dataTransfer?.files?.length) {
      e.preventDefault();
      dragCounter = 0;
      overlay.hidden = true;
      importPythonFile(e.dataTransfer.files[0]);
    }
  });
}

// ==========================================
// Initialization
// ==========================================

async function init() {
  try {
    engineMod = await loadEngine();
  } catch (err) {
    $("status-turn").textContent = "引擎未加载";
    showToast(err.message);
    return;
  }
  $("svg-defs-host").innerHTML = engineMod.svg_defs();

  rebuildPlayerSelects(false);
  setupDragAndDrop();

  document.querySelectorAll(".tab").forEach((btn) => {
    btn.onclick = () => startGame(btn.dataset.game, "");
  });

  document.documentElement.dataset.theme = "salon";
  $("theme-select").value = "salon";
  $("theme-select").onchange = (e) => {
    document.documentElement.dataset.theme = e.target.value;
  };

  soundEngine.setSfxEnabled(true);
  $("btn-sfx-toggle").textContent = "🔊 音效开";
  $("btn-sfx-toggle").classList.add("active");
  $("btn-sfx-toggle").onclick = () => {
    const next = !soundEngine.sfxEnabled;
    soundEngine.setSfxEnabled(next);
    $("btn-sfx-toggle").textContent = next ? "🔊 音效开" : "🔇 音效关";
    $("btn-sfx-toggle").classList.toggle("active", next);
    if (next) soundEngine.playSelect();
  };

  $("btn-bgm-toggle").textContent = "🎵 BGM 开";
  $("btn-bgm-toggle").classList.add("active");
  soundEngine.startBgm().then((on) => {
    $("btn-bgm-toggle").textContent = on ? "🎵 BGM 开" : "🎵 BGM 关";
    $("btn-bgm-toggle").classList.toggle("active", on);
  });
  $("btn-bgm-toggle").onclick = async () => {
    const on = await soundEngine.toggleBgm();
    $("btn-bgm-toggle").textContent = on ? "🎵 BGM 开" : "🎵 BGM 关";
    $("btn-bgm-toggle").classList.toggle("active", on);
  };

  $("step-delay").oninput = () => {
    const sec = (getStepDelayMs() / 1000).toFixed(2);
    $("step-delay-label").textContent = `${sec} s`;
  };

  $("btn-auto-toggle").onclick = () => {
    if (!bothSidesAi()) return;
    if (isAutoPlaying) {
      stopAutoPlay();
      showToast("已暂停自动对弈，可随时点击「⏭ 走一步」单步推进");
    } else {
      if (currentState && currentState.outcome !== "Ongoing") {
        startGame(currentGameKind, currentStartFen);
      }
      isAutoPlaying = true;
      updateAutoPlayButton();
      stepCurrentPlayer().then((ok) => {
        if (ok && isAutoPlaying && currentState?.outcome === "Ongoing") {
          scheduleNextAutoStep();
        } else if (!ok) {
          stopAutoPlay();
        }
      });
    }
  };

  $("btn-ai-step").onclick = () => {
    stopAutoPlay();
    stepCurrentPlayer();
  };

  $("btn-hint").onclick = () => {
    stopAutoPlay();
    runMoonBitMove("alphabeta", "🌙 MoonBit 提示分析", false);
  };

  $("btn-undo").onclick = () => {
    stopAutoPlay();
    gameGeneration += 1;
    isThinking = false;
    $("thinking-badge").hidden = true;
    hintMoves = [];
    selectedSquare = null;
    lastMoveSquares = { from: null, to: null };
    $("gameover-banner").hidden = true;
    const steps = !bothSidesAi() && anySideAi() ? 2 : 1;
    currentState = JSON.parse(engineMod.undo_move(steps));
    moveActors = moveActors.slice(0, currentState.history.length);
    soundEngine.playUndo();
    renderStatus();
    renderBoard();
    refreshLiveWinRate();
  };

  $("btn-redo").onclick = () => {
    stopAutoPlay();
    gameGeneration += 1;
    hintMoves = [];
    selectedSquare = null;
    $("gameover-banner").hidden = true;
    currentState = JSON.parse(engineMod.redo_move());
    soundEngine.playUndo();
    renderStatus();
    renderBoard();
    refreshLiveWinRate();
  };

  $("btn-reset").onclick = () => startGame(currentGameKind, "");
  $("btn-rematch").onclick = () => startGame(currentGameKind, currentStartFen);
  $("btn-close-banner").onclick = () => { $("gameover-banner").hidden = true; };

  $("btn-load-fen").onclick = () => {
    startGame(currentGameKind, $("fen-input").value);
  };
  $("btn-copy-fen").onclick = async () => {
    if (currentState?.fen) {
      await navigator.clipboard.writeText(currentState.fen);
      showToast("已复制当前 FEN 到剪贴板");
    }
  };
  if ($("btn-scroll-top")) {
    $("btn-scroll-top").onclick = () => window.scrollTo({ top: 0, behavior: "smooth" });
  }
  $("btn-clear-log").onclick = clearBotLog;
  $("btn-download-template").onclick = downloadTemplatePy;
  $("btn-close-code-modal").onclick = () => { $("code-modal").hidden = true; };
  $("code-modal").onclick = (e) => {
    if (e.target === $("code-modal")) $("code-modal").hidden = true;
  };

  const onPlayerChanged = () => {
    stopAutoPlay();
    renderStatus();
    maybeTriggerNextTurn();
  };
  $("first-player").onchange = onPlayerChanged;
  $("second-player").onchange = onPlayerChanged;
  $("btn-swap-sides").onclick = () => {
    const a = $("first-player").value;
    const b = $("second-player").value;
    $("first-player").value = b;
    $("second-player").value = a;
    onPlayerChanged();
    showToast("已交换先手与后手执棋方");
  };

  // Quick matchup shortcuts (100% Zero-Python Native MoonBit!)
  $("qm-human-moon").onclick = () => {
    stopAutoPlay();
    $("first-player").value = "human";
    $("second-player").value = "moon:neon";
    if ((parseInt($("engine-param").value, 10) || 3) > 6) {
      $("engine-param").value = "3";
    }
    renderStatus();
    showToast("已切换：你（先手）vs 🌙 Gemini 4 Neon");
  };

  $("qm-human-mcts").onclick = () => {
    stopAutoPlay();
    $("first-player").value = "human";
    $("second-player").value = "moon:mcts";
    if ((parseInt($("engine-param").value, 10) || 3) < 40) {
      $("engine-param").value = "120";
    }
    renderStatus();
    showToast("已切换：你（先手）vs 🌙 MoonBit UCT MCTS（120 次模拟）");
  };

  $("qm-neon-hydro").onclick = () => {
    stopAutoPlay();
    $("first-player").value = "moon:neon";
    $("second-player").value = "moon:hydrogen";
    if ((parseInt($("engine-param").value, 10) || 3) > 6) {
      $("engine-param").value = "3";
    }
    renderStatus();
    showToast("已就绪：🌙 Gemini 4 Neon（深度旗舰）vs 🌙 Gemini 4 Hydrogen（轻快速攻），点击「▶ 开始自动对弈」！");
  };

  if ($("qm-neon-mcts")) {
    $("qm-neon-mcts").onclick = () => {
      stopAutoPlay();
      $("first-player").value = "moon:neon";
      $("second-player").value = "moon:mcts";
      if ((parseInt($("engine-param").value, 10) || 3) > 6) {
        $("engine-param").value = "3";
      }
      renderStatus();
      showToast("已就绪：⚔️ Gemini 4 Neon（PVS+LMR）vs MoonBit MCTS（蒙特卡洛树搜索），点击「▶ 开始自动对弈」！");
    };
  }

  $("qm-free").onclick = () => {
    stopAutoPlay();
    $("first-player").value = "human";
    $("second-player").value = "human";
    renderStatus();
    showToast("已切换为自由摆棋模式（双方均由手动操作）");
  };

  startGame("chess", "");
  await probeStudioBackend();
}

init();
