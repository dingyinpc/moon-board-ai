#!/usr/bin/env node
// Zero-Python interactive terminal Human-vs-MoonBit game player.
// Powered 100% by compiled MoonBit (bridge/web -> web/engine.js) for Chess, Xiangqi & Gomoku.
import readline from "node:readline";
import path from "node:path";
import fs from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const candidates = [
  path.resolve(__dirname, "../web/engine.js"),
  path.resolve(__dirname, "../_build/js/release/build/bridge/web/web.js"),
];
const target = candidates.find((p) => fs.existsSync(p));
if (!target) {
  process.stderr.write(
    "Error: MoonBit web bridge not built. Run `moon build bridge/web --target js --release` first.\n"
  );
  process.exit(1);
}

const mod = await import(pathToFileURL(target).href);

let game = "chess";
let aiEngine = "neon";
let aiParam = 3;
let humanFirst = true;
let seedOverride = null;

const args = process.argv.slice(2);
for (let i = 0; i < args.length; i++) {
  const a = args[i].toLowerCase();
  if ((a === "--game" || a === "-g") && i + 1 < args.length) {
    game = args[++i].toLowerCase();
  } else if (a === "chess" || a === "xiangqi" || a === "gomoku" || a === "gomoku9") {
    game = a;
  } else if ((a === "--ai" || a === "--engine") && i + 1 < args.length) {
    aiEngine = args[++i].toLowerCase();
  } else if ((a === "--depth" || a === "--param") && i + 1 < args.length) {
    aiParam = Math.max(1, Number.parseInt(args[++i], 10) || 3);
  } else if (a === "--seed" && i + 1 < args.length) {
    seedOverride = Number.parseInt(args[++i], 10) || 0;
  } else if (a === "--second") {
    humanFirst = false;
  }
}
if (typeof mod.set_variety_seed === "function") {
  const s = seedOverride !== null ? seedOverride : (((Date.now() ^ Math.floor(Math.random() * 0x7fffffff)) & 0x7fffffff) || 1);
  mod.set_variety_seed(s);
}

function printBoard(state) {
  console.log("\n" + mod.render_ascii());
  const sideText =
    state.game === "xiangqi"
      ? state.turn === "First" ? "红方" : "黑方"
      : state.game === "gomoku"
        ? state.turn === "First" ? "黑子 (X)" : "白子 (O)"
        : state.turn === "First" ? "白方 (White)" : "黑方 (Black)";
  console.log(
    `[${state.game}] 第 ${state.ply} 步 | 轮到: ${sideText} | 状态: ${state.outcome} | AI: MoonBit ${aiEngine} (param=${aiParam})`
  );
}

function isHumanTurn(state) {
  if (state.outcome !== "Ongoing") return false;
  return (state.turn === "First" && humanFirst) || (state.turn === "Second" && !humanFirst);
}

function runAiTurn() {
  const t0 = performance.now();
  const res = JSON.parse(mod.compute_ai(aiEngine, aiParam, 3, true));
  const dt = Math.round(performance.now() - t0);
  const note = res.note ? ` | ${res.note}` : "";
  console.log(
    `\n🌙 MoonBit (${aiEngine}) 落子: ${res.best_notation} | 评估: ${res.score} | 节点: ${res.stats.nodes} | 耗时: ${dt} ms${note}`
  );
  if (res.pv && res.pv.length > 0) {
    console.log(`   主变 PV: ${res.pv.join(" ")}`);
  }
  printBoard(res.state);
  return res.state;
}

let state = JSON.parse(mod.create_game(game, ""));
console.log("=== moon-board-ai | 纯 MoonBit 零 Python 终端人机对弈 ===");
console.log("指令: 直接输入走法（国象 e2e4 / 象棋 炮二平五 或 h2e2 / 五子棋 h8）");
console.log("      hint（Top-3提示）| undo | redo | level <neon|hydrogen|mcts|beginner|intermediate|hard|master> | game <chess|xiangqi|gomoku> | swap | fen | quit");
printBoard(state);

if (!isHumanTurn(state) && state.outcome === "Ongoing") {
  state = runAiTurn();
}

const rl = readline.createInterface({
  input: process.stdin,
  output: process.stdout,
  prompt: "\n你的走法> ",
});

rl.prompt();
rl.on("line", (raw) => {
  const line = raw.trim();
  if (!line) {
    rl.prompt();
    return;
  }
  const parts = line.split(/\s+/);
  const cmd = parts[0].toLowerCase();

  if (cmd === "quit" || cmd === "exit" || cmd === "q") {
    console.log("再见！感谢使用纯 MoonBit 棋类引擎 moon-board-ai。");
    rl.close();
    process.exit(0);
  } else if (cmd === "hint") {
    const res = JSON.parse(mod.compute_ai(aiEngine, aiParam, 3, false));
    console.log(`💡 MoonBit 推荐: ${res.best_notation} (score=${res.score}${res.note ? ", " + res.note : ""})`);
    for (let i = 0; i < (res.top_moves || []).length; i++) {
      const m = res.top_moves[i];
      console.log(`   #${i + 1} ${m.notation}  score=${m.score}  win=${m.win_rate_pct}%`);
    }
  } else if (cmd === "undo") {
    state = JSON.parse(mod.undo_move(2));
    printBoard(state);
  } else if (cmd === "redo") {
    state = JSON.parse(mod.redo_move());
    printBoard(state);
  } else if (cmd === "fen") {
    console.log(`FEN: ${state.fen || "(五子棋无 FEN)"}`);
  } else if (cmd === "swap") {
    humanFirst = !humanFirst;
    console.log(`已切换：你现在执${humanFirst ? "先手" : "后手"}。`);
    if (!isHumanTurn(state) && state.outcome === "Ongoing") {
      state = runAiTurn();
    }
  } else if (cmd === "level" && parts.length >= 2) {
    aiEngine = parts[1].toLowerCase();
    if (parts.length >= 3) aiParam = Math.max(1, Number.parseInt(parts[2], 10) || aiParam);
    console.log(`已切换 MoonBit AI 为: ${aiEngine} (param=${aiParam})`);
  } else if (cmd === "game" && parts.length >= 2) {
    game = parts[1].toLowerCase();
    state = JSON.parse(mod.create_game(game, ""));
    printBoard(state);
    if (!isHumanTurn(state) && state.outcome === "Ongoing") {
      state = runAiTurn();
    }
  } else {
    const next = JSON.parse(mod.play_move(line));
    if (next.error) {
      console.log(`❌ 非法走法: ${next.error}`);
    } else {
      state = next;
      printBoard(state);
      if (!isHumanTurn(state) && state.outcome === "Ongoing") {
        state = runAiTurn();
      }
    }
  }
  rl.prompt();
});
