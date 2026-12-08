#!/usr/bin/env node
// Pure-MoonBit adjudicated AI-vs-AI match & Elo duel runner (replaces legacy tools/ai_duel.py).
// Pits any two engines/scripts (MoonBit UCI/UCCI/Neon/Hydrogen OR any Python UCI/UCCI bot)
// against each other with alternating first-mover turns and MoonBit rule & Elo reporting.
import path from "node:path";
import fs from "node:fs";
import { spawn } from "node:child_process";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const bridgePath = path.resolve(repoRoot, "_build/js/release/build/bridge/stdio/stdio.js");
if (!fs.existsSync(bridgePath)) {
  console.error("Error: MoonBit stdio bridge not built. Run `moon build bridge/stdio --target js --release` first.");
  process.exit(1);
}
const mod = await import(pathToFileURL(bridgePath).href);

const opts = {
  game: "chess",
  botA: "node bin/moon-uci.mjs",
  botB: "node bin/moon-uci.mjs",
  nameA: "Bot-A",
  nameB: "Bot-B",
  games: 2,
  depth: 2,
  maxPlies: 120,
  timeoutMs: 12000,
  fen: "",
  json: false,
};

const argv = process.argv.slice(2);
for (let i = 0; i < argv.length; i++) {
  const k = argv[i];
  const v = argv[i + 1];
  if (k === "--game" && v) { opts.game = v.toLowerCase(); i++; }
  else if (k === "--bot-a" && v) { opts.botA = v; i++; }
  else if (k === "--bot-b" && v) { opts.botB = v; i++; }
  else if (k === "--name-a" && v) { opts.nameA = v; i++; }
  else if (k === "--name-b" && v) { opts.nameB = v; i++; }
  else if (k === "--games" && v) { opts.games = Math.max(1, Number.parseInt(v, 10) || 2); i++; }
  else if (k === "--depth" && v) { opts.depth = Math.max(1, Number.parseInt(v, 10) || 2); i++; }
  else if (k === "--max-plies" && v) { opts.maxPlies = Math.max(2, Number.parseInt(v, 10) || 120); i++; }
  else if (k === "--fen" && v) { opts.fen = v; i++; }
  else if (k === "--json") { opts.json = true; }
}

function splitCmd(cmd) {
  const out = [];
  const re = /"([^"]*)"|'([^']*)'|(\S+)/g;
  let m;
  while ((m = re.exec(cmd)) !== null) out.push(m[1] ?? m[2] ?? m[3]);
  return out;
}

class UciBot {
  constructor(name, cmd, proto) {
    this.name = name;
    this.proto = proto;
    this.okTok = proto === "ucci" ? "ucciok" : "uciok";
    this.needsLegalMoves = false;
    this.queue = [];
    this.waiters = [];
    this.closed = false;
    const parts = splitCmd(cmd);
    this.proc = spawn(parts[0], parts.slice(1), { cwd: repoRoot, stdio: ["pipe", "pipe", "pipe"] });
    let buf = "";
    this.proc.stdout.setEncoding("utf8");
    this.proc.stdout.on("data", (c) => {
      buf += c;
      let idx;
      while ((idx = buf.indexOf("\n")) >= 0) {
        const ln = buf.slice(0, idx).replace(/\r$/, "");
        buf = buf.slice(idx + 1);
        if (this.waiters.length > 0) this.waiters.shift().resolve(ln);
        else this.queue.push(ln);
      }
    });
    const done = () => { this.closed = true; while (this.waiters.length) this.waiters.shift().resolve(null); };
    this.proc.on("exit", done);
    this.proc.on("error", done);
  }
  send(line) { if (!this.closed) this.proc.stdin.write(line + "\n"); }
  readLine(timeoutMs) {
    if (this.queue.length > 0) return Promise.resolve(this.queue.shift());
    if (this.closed) return Promise.resolve(null);
    return new Promise((resolve, reject) => {
      const t = setTimeout(() => {
        const i = this.waiters.indexOf(w);
        if (i >= 0) this.waiters.splice(i, 1);
        reject(new Error(`${this.name} timed out`));
      }, timeoutMs);
      const w = { resolve: (v) => { clearTimeout(t); resolve(v); } };
      this.waiters.push(w);
    });
  }
  async readUntil(targets, timeoutMs) {
    const out = [];
    const deadline = Date.now() + timeoutMs;
    while (true) {
      const rem = deadline - Date.now();
      if (rem <= 0) throw new Error(`${this.name} timed out waiting for ${targets.join("/")}`);
      const ln = await this.readLine(rem);
      if (ln === null) throw new Error(`${this.name} exited unexpectedly`);
      out.push(ln);
      const s = ln.trim();
      if (targets.some((t) => s === t || s.startsWith(t + " "))) return out;
    }
  }
  async init() {
    this.send(this.proto);
    const lines = await this.readUntil([this.okTok], opts.timeoutMs);
    for (const ln of lines) {
      if (ln.toLowerCase().includes("needslegalmoves")) this.needsLegalMoves = true;
    }
    this.send("isready");
    await this.readUntil(["readyok"], opts.timeoutMs);
  }
  async newGame() {
    this.send(this.proto === "ucci" ? "uccinewgame" : "ucinewgame");
    this.send("isready");
    await this.readUntil(["readyok"], opts.timeoutMs);
  }
  async chooseMove(startFen, fen, moves, legalMoves) {
    let pos = startFen ? `position fen ${startFen}` : "position startpos";
    if (moves.length > 0) pos += " moves " + moves.join(" ");
    this.send(pos);
    if (this.needsLegalMoves) {
      if (fen) this.send(`fen ${fen}`);
      this.send("legalmoves " + legalMoves.join(" "));
    }
    const t0 = performance.now();
    this.send(`go depth ${opts.depth}`);
    const lines = await this.readUntil(["bestmove", "nobestmove"], opts.timeoutMs);
    const ms = Math.round(performance.now() - t0);
    const last = (lines[lines.length - 1] || "").trim();
    let mv = "";
    if (last.startsWith("bestmove ")) {
      const tok = last.split(/\s+/)[1] || "";
      if (!["(none)", "0000", "none"].includes(tok)) mv = tok;
    }
    return { mv, ms };
  }
  close() {
    if (!this.closed) {
      try { this.send("quit"); } catch (_) {}
      setTimeout(() => { if (!this.closed) try { this.proc.kill(); } catch (_) {} }, 250).unref();
    }
  }
}

const proto = opts.game === "xiangqi" ? "ucci" : "uci";
const botA = new UciBot(opts.nameA, opts.botA, proto);
const botB = new UciBot(opts.nameB, opts.botB, proto);

try {
  await botA.init();
  await botB.init();
  mod.duel_start(opts.game, opts.nameA, opts.nameB);

  for (let g = 0; g < opts.games; g++) {
    const aFirst = g % 2 === 0;
    await botA.newGame();
    await botB.newGame();
    let st = JSON.parse(mod.referee_new(opts.game, opts.fen));
    if (!st.ok) throw new Error(st.error || "Failed to create game");

    const moves = [];
    let aMoves = 0, aMs = 0, bMoves = 0, bMs = 0;
    let winner = "Draw", reason = "max-plies", forfeitBy = "";

    while (st.outcome === "Ongoing" && st.ply < opts.maxPlies) {
      const isA = (st.turn === "First" && aFirst) || (st.turn === "Second" && !aFirst);
      const actor = isA ? botA : botB;
      try {
        const { mv, ms } = await actor.chooseMove(opts.fen, st.fen, moves, st.legal_moves);
        if (isA) { aMoves++; aMs += ms; } else { bMoves++; bMs += ms; }
        if (!mv) {
          winner = isA ? "B" : "A";
          forfeitBy = isA ? "A" : "B";
          reason = `${actor.name} returned empty move`;
          break;
        }
        const next = JSON.parse(mod.referee_step(mv));
        if (!next.ok) {
          winner = isA ? "B" : "A";
          forfeitBy = isA ? "A" : "B";
          reason = `${actor.name} illegal move '${mv}'`;
          break;
        }
        moves.push(next.played || mv);
        st = next;
      } catch (err) {
        winner = isA ? "B" : "A";
        forfeitBy = isA ? "A" : "B";
        reason = `${actor.name} error: ${err.message}`;
        break;
      }
    }

    if (!forfeitBy) {
      if (st.outcome === "WinFirst") { winner = aFirst ? "A" : "B"; reason = "adjudicated win"; }
      else if (st.outcome === "WinSecond") { winner = aFirst ? "B" : "A"; reason = "adjudicated win"; }
      else if (st.outcome === "Draw") { winner = "Draw"; reason = "rule draw"; }
      else { winner = "Draw"; reason = `max-plies (${opts.maxPlies})`; }
    }
    mod.duel_record_game(winner, aFirst, st.ply, reason, aMoves, aMs, bMoves, bMs, forfeitBy);
  }

  console.log(opts.json ? mod.duel_summary_json() : mod.duel_summary_text());
} finally {
  botA.close();
  botB.close();
}
