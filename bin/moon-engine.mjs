#!/usr/bin/env node
// Persistent multi-game native MoonBit AI engine worker (Chess + Xiangqi + Gomoku)
// Runs compiled MoonBit PVS + Aspiration + LMR + History + Opening Books + Gomoku VCF.
import readline from "node:readline";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import fs from "node:fs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const candidates = [
  path.join(__dirname, "stdio.js"),
  path.resolve(__dirname, "../_build/js/release/build/bridge/stdio/stdio.js"),
];
const target = candidates.find((p) => fs.existsSync(p));
if (!target) {
  process.stderr.write(
    "Error: stdio.js not built. Run `moon build bridge/stdio --target js --release` first.\n"
  );
  process.exit(1);
}

const mod = await import(pathToFileURL(target).href);

const rl = readline.createInterface({
  input: process.stdin,
  crlfDelay: Infinity,
});

rl.on("line", (raw) => {
  const clean = raw.replace(/^\uFEFF/, "").trim();
  if (!clean) return;
  let req;
  try {
    req = JSON.parse(clean);
  } catch (err) {
    process.stdout.write(JSON.stringify({ move: "", score: 0, thought: String(err) }) + "\n");
    return;
  }
  const cmd = req.cmd || "search";
  const profile = String(req.profile || "neon");
  if (cmd === "quit") {
    rl.close();
    process.exit(0);
  } else if (cmd === "reset") {
    mod.engine_reset(profile);
    process.stdout.write(JSON.stringify({ ok: true }) + "\n");
    return;
  }
  const game = String(req.game || "chess").toLowerCase();
  const depth = Number.isInteger(req.depth) ? req.depth : (game === "chess" ? 4 : 3);
  const maxNodes = Number.isInteger(req.max_nodes) ? req.max_nodes : 350000;
  const applyHist = Boolean(req.apply_history);
  let out;
  if (game === "xiangqi") {
    const histCsv = Array.isArray(req.history) ? req.history.join(",") : String(req.history || "");
    out = mod.engine_search_xiangqi(String(req.fen || ""), histCsv, applyHist, profile, depth, maxNodes);
  } else if (game === "gomoku" || game === "gomoku9") {
    const size = Number.isInteger(req.size) ? req.size : (game === "gomoku9" ? 9 : 15);
    const cellsStr = Array.isArray(req.cells)
      ? req.cells.map((c) => (c === "X" || c === "O" ? c : ".")).join("")
      : String(req.cells || "");
    const firstToMove = req.turn !== "Second";
    out = mod.engine_search_gomoku(size, cellsStr, firstToMove, profile, depth, maxNodes);
  } else {
    const histCsv = Array.isArray(req.history) ? req.history.join(",") : String(req.history || "");
    out = mod.engine_search_chess(String(req.fen || ""), histCsv, applyHist, profile, depth, maxNodes);
  }
  process.stdout.write(out + "\n");
});
