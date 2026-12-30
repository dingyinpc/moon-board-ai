#!/usr/bin/env node
// Unified moon-board-ai Visual Arena Launcher:
// - Runs 100% natively on compiled MoonBit (web/engine.js) even with ZERO Python installed.
// - Automatically detects local Python when present so users can drag-and-drop any `.py` script
//   (`def choose_move(state)` or UCI/UCCI) into the browser for zero-touch live play!
// - Supports one-click launch (`--open --auto-exit`) with full child/grandchild process-tree
//   cleanup on tab close, in-page Exit button, Ctrl+C, or console window close.
import http from "node:http";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import crypto from "node:crypto";
import { spawn, spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const webDir = path.join(repoRoot, "web");
const botsDir = path.join(repoRoot, "tools", "bots");
const cacheDir = path.join(os.tmpdir(), "moon-board-ai-studio");
fs.mkdirSync(cacheDir, { recursive: true });

let host = "127.0.0.1";
let port = 8080;
let autoOpen = false;
let autoExit = false;
const args = process.argv.slice(2);
for (let i = 0; i < args.length; i++) {
  if ((args[i] === "--port" || args[i] === "-p") && i + 1 < args.length) {
    const p = Number.parseInt(args[++i], 10);
    if (p > 0 && p < 65536) port = p;
  } else if (args[i] === "--host" && i + 1 < args.length) {
    host = args[++i];
  } else if (args[i] === "--open") {
    autoOpen = true;
  } else if (args[i] === "--no-open") {
    autoOpen = false;
  } else if (args[i] === "--auto-exit") {
    autoExit = true;
  }
}

function detectPython() {
  const probes = process.platform === "win32"
    ? [["python", ["--version"]], ["py", ["-3", "--version"]], ["python3", ["--version"]]]
    : [["python3", ["--version"]], ["python", ["--version"]]];
  for (const [cmd, pArgs] of probes) {
    const res = spawnSync(cmd, pArgs, { encoding: "utf8", timeout: 2500 });
    const out = `${res.stdout || ""} ${res.stderr || ""}`.trim();
    const m = out.match(/Python\s+([0-9]+\.[0-9]+\.[0-9]+)/i);
    if (res.status === 0 && m) {
      return { cmd, prefix: pArgs.slice(0, -1), version: m[1] };
    }
  }
  return null;
}

const PY = detectPython();
const trackedProcs = new Set();

function killProcessTreeSync(proc) {
  if (!proc || !proc.pid) return;
  const pid = proc.pid;
  try {
    if (process.platform === "win32") {
      spawnSync("taskkill", ["/PID", String(pid), "/T", "/F"], { stdio: "ignore", timeout: 2500 });
    } else {
      try { process.kill(-pid, "SIGKILL"); } catch (_) {
        try { process.kill(pid, "SIGKILL"); } catch (_) {}
      }
    }
  } catch (_) {}
}

const BUILTIN_CATALOG = [
  {
    id: "builtin:py_ab_baseline.py",
    filename: "py_ab_baseline.py",
    label: "纯 Python Alpha-Beta 基线（速度对比）",
    description: "纯 Python 实现的国际象棋 Alpha-Beta 对照基线，用于与 MoonBit 原生引擎直测加速与棋力差",
  },
  {
    id: "builtin:py_greedy_bot.py",
    filename: "py_greedy_bot.py",
    label: "Python 贪心示例 Bot（1-Ply）",
    description: "轻量 1 层吃子贪心示例脚本（UCI/UCCI 协议，支持三棋）",
  },
  {
    id: "builtin:py_random_bot.py",
    filename: "py_random_bot.py",
    label: "Python 随机基准 Bot",
    description: "极简确定性随机走子基准脚本（UCI/UCCI 协议，支持三棋）",
  },
  {
    id: "builtin:gemini_4_neon_bot.py",
    filename: "gemini_4_neon_bot.py",
    label: "Gemini 4 Neon（Python 壳）",
    description: "通过标准 UCI/UCCI 桥接调用原生 MoonBit 旗舰引擎的示例封装",
  },
];

const FN_RUNNER_PY = [
  "import contextlib, importlib.util, io, json, sys, traceback",
  "p = sys.argv[1]",
  "buf = io.StringIO()",
  "try:",
  "  spec = importlib.util.spec_from_file_location('user_board_bot', p)",
  "  mod = importlib.util.module_from_spec(spec)",
  "  with contextlib.redirect_stdout(buf): spec.loader.exec_module(mod)",
  "  fn = getattr(mod, 'choose_move', None)",
  "  if not callable(fn): raise RuntimeError('Missing callable choose_move(state)')",
  "except Exception as e:",
  "  print(json.dumps({'ok': False, 'error': f'{type(e).__name__}: {e}', 'prints': buf.getvalue()}, ensure_ascii=False), flush=True)",
  "  sys.exit(0)",
  "print(json.dumps({'ok': True, 'ready': True}), flush=True)",
  "for raw in sys.stdin:",
  "  line = raw.strip()",
  "  if not line: continue",
  "  if line == '__QUIT__': break",
  "  buf = io.StringIO()",
  "  try:",
  "    st = json.loads(line)",
  "    with contextlib.redirect_stdout(buf): out = fn(st)",
  "    if isinstance(out, str): mv, th, sc = out.strip(), '', None",
  "    elif isinstance(out, dict): mv, th, sc = str(out.get('move', '')).strip(), str(out.get('thought', '')), out.get('score')",
  "    else: mv, th, sc = str(out).strip(), '', None",
  "    print(json.dumps({'ok': True, 'move': mv, 'thought': th, 'score': sc, 'prints': buf.getvalue()}, ensure_ascii=False), flush=True)",
  "  except Exception as e:",
  "    print(json.dumps({'ok': False, 'error': f'{type(e).__name__}: {e}', 'prints': buf.getvalue()}, ensure_ascii=False), flush=True)",
].join("\n");

class LineProc {
  constructor(cmd, procArgs, cwd) {
    this.queue = [];
    this.waiters = [];
    this.closed = false;
    this.stderr = "";
    this.proc = spawn(cmd, procArgs, {
      cwd,
      stdio: ["pipe", "pipe", "pipe"],
      detached: process.platform !== "win32",
    });
    trackedProcs.add(this.proc);
    let buf = "";
    this.proc.stdout.setEncoding("utf8");
    this.proc.stdout.on("data", (chunk) => {
      buf += chunk;
      let idx;
      while ((idx = buf.indexOf("\n")) >= 0) {
        const line = buf.slice(0, idx).replace(/\r$/, "");
        buf = buf.slice(idx + 1);
        if (this.waiters.length > 0) this.waiters.shift().resolve(line);
        else this.queue.push(line);
      }
    });
    this.proc.stderr.setEncoding("utf8");
    this.proc.stderr.on("data", (c) => { this.stderr += c; });
    const onDone = () => {
      this.closed = true;
      trackedProcs.delete(this.proc);
      while (this.waiters.length > 0) this.waiters.shift().resolve(null);
    };
    this.proc.on("exit", onDone);
    this.proc.on("error", onDone);
  }
  isAlive() { return !this.closed && this.proc.exitCode === null; }
  send(line) {
    if (!this.isAlive()) throw new Error("Python 脚本进程已意外退出");
    this.proc.stdin.write(line + "\n");
  }
  readLine(timeoutMs) {
    if (this.queue.length > 0) return Promise.resolve(this.queue.shift());
    if (this.closed) return Promise.resolve(null);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        const i = this.waiters.indexOf(w);
        if (i >= 0) this.waiters.splice(i, 1);
        reject(new Error(`Python 脚本响应超时 (> ${Math.round(timeoutMs / 1000)}s)`));
      }, timeoutMs);
      const w = { resolve: (v) => { clearTimeout(timer); resolve(v); } };
      this.waiters.push(w);
    });
  }
  close(quitLine, forceSync = false) {
    if (this.isAlive()) {
      try { if (quitLine) this.proc.stdin.write(quitLine + "\n"); } catch (_) {}
      if (forceSync) {
        killProcessTreeSync(this.proc);
        trackedProcs.delete(this.proc);
        this.closed = true;
      } else {
        setTimeout(() => {
          if (this.isAlive()) {
            killProcessTreeSync(this.proc);
            trackedProcs.delete(this.proc);
            this.closed = true;
          }
        }, 250).unref();
      }
    }
  }
}

const importedBots = new Map();
const fnWorkers = new Map();
const uciWorkers = new Map();

function detectProtocol(code) {
  return /^\s*def\s+choose_move\s*\(/m.test(code) ? "function" : "uci";
}

function cleanMoveToken(raw) {
  const m = String(raw || "").match(/\(([a-i0-9]{4,5})\)/i);
  return m ? m[1] : String(raw || "").trim();
}

function toPublicBot(entry) {
  return {
    id: entry.id,
    filename: entry.filename,
    label: entry.label,
    protocol: entry.protocol,
    description: entry.description,
    lines: entry.lines,
    builtin: entry.builtin,
  };
}

function listBuiltins() {
  return BUILTIN_CATALOG.filter((b) => fs.existsSync(path.join(botsDir, b.filename))).map((b) => {
    const filePath = path.join(botsDir, b.filename);
    const code = fs.readFileSync(filePath, "utf8");
    return { ...b, protocol: detectProtocol(code), lines: code.split(/\r?\n/).length, builtin: true };
  });
}

function importBuiltin(builtinId) {
  const meta = BUILTIN_CATALOG.find((b) => b.id === builtinId);
  if (!meta) throw new Error(`未知内置脚本: ${builtinId}`);
  const filePath = path.join(botsDir, meta.filename);
  if (!fs.existsSync(filePath)) throw new Error(`内置脚本不存在: ${meta.filename}`);
  const code = fs.readFileSync(filePath, "utf8");
  const entry = {
    ...meta,
    path: filePath,
    protocol: detectProtocol(code),
    lines: code.split(/\r?\n/).length,
    builtin: true,
  };
  importedBots.set(entry.id, entry);
  return entry;
}

function importCustom(filename, code) {
  const safeName = path.basename(String(filename || "custom_bot.py")).replace(/[^a-zA-Z0-9._-]/g, "_");
  if (!safeName.toLowerCase().endsWith(".py")) throw new Error("请导入 .py 后缀的 Python 脚本");
  if (!String(code || "").trim()) throw new Error("脚本内容为空");
  const id = `custom:${crypto.randomBytes(4).toString("hex")}:${safeName}`;
  const dest = path.join(cacheDir, `${id.replace(/[^a-zA-Z0-9._-]/g, "_")}`);
  fs.writeFileSync(dest, code, "utf8");
  const entry = {
    id,
    filename: safeName,
    label: safeName.replace(/\.py$/i, ""),
    protocol: detectProtocol(code),
    path: dest,
    description: "用户拖入的外部 Python AI 脚本",
    lines: code.split(/\r?\n/).length,
    builtin: false,
  };
  importedBots.set(id, entry);
  return entry;
}

function removeBot(botId) {
  importedBots.delete(botId);
  const fw = fnWorkers.get(botId);
  if (fw) { fw.close("__QUIT__", true); fnWorkers.delete(botId); }
  for (const [k, w] of [...uciWorkers.entries()]) {
    if (k.startsWith(`${botId}::`)) { w.lp.close("quit", true); uciWorkers.delete(k); }
  }
}

async function runFunctionMove(entry, payload) {
  if (!PY) throw new Error("当前机器未检测到 Python，请安装 Python 3 后再运行 .py 脚本（纯 MoonBit 引擎无需 Python）");
  let lp = fnWorkers.get(entry.id);
  if (!lp || !lp.isAlive()) {
    if (lp) lp.close("__QUIT__", true);
    lp = new LineProc(PY.cmd, [...PY.prefix, "-u", "-c", FN_RUNNER_PY, entry.path], repoRoot);
    const readyRaw = await lp.readLine(8000);
    if (!readyRaw) {
      const err = lp.stderr.trim();
      lp.close(null, true);
      throw new Error(`Python 脚本启动失败: ${err || "无输出"}`);
    }
    const ready = JSON.parse(readyRaw);
    if (!ready.ok) {
      lp.close(null, true);
      throw new Error(ready.error || "脚本初始化失败");
    }
    fnWorkers.set(entry.id, lp);
  }
  const state = {
    game: payload.game || "chess",
    fen: payload.fen || "",
    moves: (payload.moves || []).map(cleanMoveToken),
    legal_moves: payload.legal_moves || [],
    cells: payload.cells || [],
    rows: payload.rows || 8,
    cols: payload.cols || 8,
    turn: payload.turn || "First",
    ply: payload.ply || 0,
  };
  const t0 = performance.now();
  lp.send(JSON.stringify(state));
  const raw = await lp.readLine(12000);
  const elapsedMs = Math.round((performance.now() - t0) * 10) / 10;
  if (!raw) {
    fnWorkers.delete(entry.id);
    throw new Error(`脚本进程退出: ${lp.stderr.trim()}`);
  }
  const data = JSON.parse(raw);
  if (!data.ok) throw new Error(data.error || "choose_move 执行失败");
  const ioLog = [`>> choose_move(game=${state.game}, ply=${state.ply}, legal=${state.legal_moves.length})`];
  if (data.prints && data.prints.trim()) {
    for (const ln of data.prints.trim().split(/\r?\n/).slice(0, 6)) ioLog.push(`print | ${ln}`);
  }
  ioLog.push(`<< return move='${data.move}'${data.score != null ? `, score=${data.score}` : ""}`);
  if (data.thought) ioLog.push(`<< thought: ${data.thought}`);
  return {
    ok: true,
    move: data.move || "",
    time_ms: elapsedMs,
    bot_name: entry.label,
    protocol: "function",
    thought: data.thought || "",
    score: data.score ?? null,
    io_log: ioLog,
  };
}

async function readUntil(lp, targets, timeoutMs, ioLog) {
  const collected = [];
  const deadline = Date.now() + timeoutMs;
  while (true) {
    const rem = deadline - Date.now();
    if (rem <= 0) throw new Error(`等待 ${targets.join("/")} 超时`);
    const line = await lp.readLine(rem);
    if (line === null) throw new Error(`脚本意外关闭 stdout: ${lp.stderr.trim()}`);
    collected.push(line);
    ioLog.push(`<< ${line}`);
    const s = line.trim();
    if (targets.some((t) => s === t || s.startsWith(t + " "))) return collected;
  }
}

async function runUciMove(entry, payload) {
  if (!PY) throw new Error("当前机器未检测到 Python，请安装 Python 3 后再运行 .py 脚本（纯 MoonBit 引擎无需 Python）");
  const game = String(payload.game || "chess");
  const proto = game === "xiangqi" ? "ucci" : "uci";
  const okTok = proto === "ucci" ? "ucciok" : "uciok";
  const key = `${entry.id}::${proto}`;
  const ioLog = [];
  let w = uciWorkers.get(key);
  if (!w || !w.lp.isAlive()) {
    if (w) w.lp.close("quit", true);
    const lp = new LineProc(PY.cmd, [...PY.prefix, "-u", entry.path], repoRoot);
    lp.send(proto);
    ioLog.push(`>> ${proto}`);
    const lines = await readUntil(lp, [okTok], 6000, ioLog);
    let engineName = entry.label;
    let needsLegalMoves = false;
    for (const ln of lines) {
      if (ln.toLowerCase().includes("needslegalmoves")) needsLegalMoves = true;
      if (ln.startsWith("id name ")) engineName = ln.slice(8).trim();
    }
    lp.send("isready");
    ioLog.push(">> isready");
    await readUntil(lp, ["readyok"], 6000, ioLog);
    w = { lp, engineName, needsLegalMoves, proto };
    uciWorkers.set(key, w);
  }
  const cleanMoves = (payload.moves || []).map(cleanMoveToken).filter(Boolean);
  let posCmd = payload.start_fen ? `position fen ${payload.start_fen}` : "position startpos";
  if (cleanMoves.length > 0) posCmd += " moves " + cleanMoves.join(" ");
  w.lp.send(posCmd);
  ioLog.push(`>> ${posCmd}`);
  const legal = payload.legal_moves || [];
  if (w.needsLegalMoves) {
    if (payload.fen) { w.lp.send(`fen ${payload.fen}`); ioLog.push(`>> fen ${payload.fen}`); }
    w.lp.send("legalmoves " + legal.join(" "));
    ioLog.push(`>> legalmoves (${legal.length} moves)`);
  }
  const depth = Math.max(1, Math.min(Number(payload.depth) || 2, 8));
  const t0 = performance.now();
  w.lp.send(`go depth ${depth}`);
  ioLog.push(`>> go depth ${depth}`);
  const lines = await readUntil(w.lp, ["bestmove", "nobestmove"], 12000, ioLog);
  const elapsedMs = Math.round((performance.now() - t0) * 10) / 10;
  const infoLines = lines.filter((l) => l.startsWith("info "));
  const last = (lines[lines.length - 1] || "").trim();
  let mv = "";
  if (last.startsWith("bestmove ")) {
    const tok = last.split(/\s+/)[1] || "";
    if (!["(none)", "0000", "none"].includes(tok)) mv = tok;
  }
  return {
    ok: true,
    move: mv,
    time_ms: elapsedMs,
    bot_name: w.engineName,
    protocol: proto,
    thought: infoLines[infoLines.length - 1] || `${w.engineName} (${proto.toUpperCase()}) -> ${mv}`,
    score: null,
    io_log: ioLog,
  };
}

// ==========================================
// Client Lifecycle (SSE + Beacon) & Zero-Orphan Shutdown
// ==========================================

const activeClients = new Map(); // clientId -> lastSeenMs (fallback)
const sseStreams = new Set(); // active SSE http.ServerResponse sockets
let hadClient = false;
let leaveTimer = null;
let shuttingDown = false;

function cleanupAllProcesses() {
  for (const res of [...sseStreams]) {
    try { res.end(); } catch (_) {}
  }
  sseStreams.clear();
  for (const w of fnWorkers.values()) w.close("__QUIT__", true);
  fnWorkers.clear();
  for (const w of uciWorkers.values()) w.lp.close("quit", true);
  uciWorkers.clear();
  for (const proc of [...trackedProcs]) {
    killProcessTreeSync(proc);
    trackedProcs.delete(proc);
  }
}

function shutdownNow(reason) {
  if (shuttingDown) return;
  shuttingDown = true;
  if (leaveTimer) { clearTimeout(leaveTimer); leaveTimer = null; }
  console.log(`[moon-studio] 正在清理全部后台进程并退出 (${reason})...`);
  cleanupAllProcesses();
  try { server.close(); } catch (_) {}
  process.exit(0);
}

function cancelPendingExit() {
  if (leaveTimer) {
    clearTimeout(leaveTimer);
    leaveTimer = null;
  }
}

function scheduleExitIfNoClients(reason) {
  if (!autoExit || shuttingDown || !hadClient) return;
  if (sseStreams.size > 0 || activeClients.size > 0) return;
  cancelPendingExit();
  // 2.5s grace period survives normal F5 / Ctrl+F5 page reloads while exiting promptly on browser close
  leaveTimer = setTimeout(() => {
    if (sseStreams.size === 0 && activeClients.size === 0) {
      shutdownNow(reason);
    }
  }, 2500);
}

function markClientHeartbeat(clientId) {
  if (!clientId) return;
  hadClient = true;
  activeClients.set(clientId, Date.now());
  cancelPendingExit();
}

function markClientLeave(clientId) {
  if (clientId) activeClients.delete(clientId);
  scheduleExitIfNoClients("浏览器页面已关闭");
}

if (autoExit) {
  // Fallback watchdog for non-SSE clients
  setInterval(() => {
    if (!hadClient || shuttingDown || sseStreams.size > 0) return;
    const now = Date.now();
    for (const [cid, ts] of [...activeClients.entries()]) {
      if (now - ts > 10000) activeClients.delete(cid);
    }
    if (activeClients.size === 0 && !leaveTimer) {
      shutdownNow("浏览器连接断开，自动回收进程");
    }
  }, 2000).unref();
}

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".mjs": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".png": "image/png",
  ".webp": "image/webp",
  ".m4a": "audio/mp4",
  ".json": "application/json; charset=utf-8",
};

function sendJson(res, status, obj) {
  const body = Buffer.from(JSON.stringify(obj), "utf8");
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": body.length,
    "Cache-Control": "no-store",
  });
  res.end(body);
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => {
      try { resolve(JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}")); }
      catch (e) { reject(e); }
    });
    req.on("error", reject);
  });
}

const server = http.createServer(async (req, res) => {
  try {
    const parsed = new URL(req.url || "/", `http://${host}:${port}`);
    const p = decodeURIComponent(parsed.pathname);

    if (req.method === "GET" && p === "/api/events") {
      const cid = parsed.searchParams.get("client_id") || `sse_${Date.now()}`;
      res.writeHead(200, {
        "Content-Type": "text/event-stream; charset=utf-8",
        "Cache-Control": "no-cache, no-transform",
        "Connection": "keep-alive",
      });
      res.write(`event: ready\ndata: {"client_id":"${cid}","auto_exit":${autoExit}}\n\n`);
      hadClient = true;
      sseStreams.add(res);
      activeClients.set(cid, Date.now());
      cancelPendingExit();
      const keepAlive = setInterval(() => {
        try {
          res.write(": ping\n\n");
          activeClients.set(cid, Date.now());
        } catch (_) {}
      }, 15000);
      keepAlive.unref();
      req.on("close", () => {
        clearInterval(keepAlive);
        sseStreams.delete(res);
        activeClients.delete(cid);
        scheduleExitIfNoClients("浏览器标签页/窗口已关闭 (SSE 连接断开)");
      });
      return;
    }
    if (req.method === "GET" && p === "/api/health") {
      const cid = parsed.searchParams.get("client_id");
      if (cid) markClientHeartbeat(cid);
      return sendJson(res, 200, {
        ok: true,
        mode: "unified-moonbit",
        auto_exit: autoExit,
        python_available: Boolean(PY),
        python_version: PY ? PY.version : null,
        builtin_bots: listBuiltins(),
        imported_bots: [...importedBots.values()].map(toPublicBot),
        active_workers: trackedProcs.size,
      });
    }
    if (req.method === "POST" && p === "/api/heartbeat") {
      const body = await readJsonBody(req);
      markClientHeartbeat(String(body.client_id || "default"));
      return sendJson(res, 200, { ok: true, clients: activeClients.size });
    }
    if (req.method === "POST" && p === "/api/client-leave") {
      const body = await readJsonBody(req);
      markClientLeave(String(body.client_id || ""));
      return sendJson(res, 200, { ok: true });
    }
    if (req.method === "POST" && p === "/api/shutdown") {
      sendJson(res, 200, { ok: true, message: "Shutting down all processes" });
      setTimeout(() => shutdownNow("用户点击页面退出按钮"), 80);
      return;
    }
    if (req.method === "GET" && p === "/api/bots/source") {
      const id = parsed.searchParams.get("id") || "";
      const entry = importedBots.get(id);
      if (!entry || !fs.existsSync(entry.path)) return sendJson(res, 404, { ok: false, error: "未找到该脚本" });
      return sendJson(res, 200, { ok: true, ...toPublicBot(entry), code: fs.readFileSync(entry.path, "utf8") });
    }
    if (req.method === "POST" && p === "/api/bots/import") {
      const body = await readJsonBody(req);
      const entry = body.builtin_id
        ? importBuiltin(String(body.builtin_id))
        : importCustom(body.filename, body.code);
      return sendJson(res, 200, { ok: true, bot: toPublicBot(entry), imported_bots: [...importedBots.values()].map(toPublicBot) });
    }
    if (req.method === "POST" && p === "/api/bots/remove") {
      const body = await readJsonBody(req);
      removeBot(String(body.bot_id || ""));
      return sendJson(res, 200, { ok: true, imported_bots: [...importedBots.values()].map(toPublicBot) });
    }
    if (req.method === "POST" && p === "/api/bots/move") {
      const body = await readJsonBody(req);
      const entry = importedBots.get(String(body.bot_id || ""));
      if (!entry) return sendJson(res, 404, { ok: false, error: `未找到已导入的 Python 脚本: ${body.bot_id}` });
      if (!body.legal_moves || body.legal_moves.length === 0) {
        return sendJson(res, 200, { ok: true, move: "", time_ms: 0, bot_name: entry.label, protocol: entry.protocol, thought: "无合法走法", score: null, io_log: [] });
      }
      const result = entry.protocol === "function" ? await runFunctionMove(entry, body) : await runUciMove(entry, body);
      return sendJson(res, 200, result);
    }

    const rel = p === "/" ? "index.html" : p.replace(/^\/+/, "");
    let full = path.resolve(webDir, rel);
    if (rel === "engine.js" && !fs.existsSync(full)) {
      const built = path.join(repoRoot, "_build", "js", "release", "build", "bridge", "web", "web.js");
      if (fs.existsSync(built)) full = built;
    } else if (!full.startsWith(webDir)) {
      res.writeHead(403, { "Content-Type": "text/plain; charset=utf-8" });
      return res.end("Forbidden");
    }
    if (!fs.existsSync(full) || fs.statSync(full).isDirectory()) {
      res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
      return res.end("Not Found");
    }
    const stat = fs.statSync(full);
    const ext = path.extname(full).toLowerCase();
    const contentType = MIME[ext] || "application/octet-stream";
    if (req.method === "HEAD") {
      res.writeHead(200, {
        "Content-Type": contentType,
        "Content-Length": stat.size,
        "Accept-Ranges": "bytes",
        "Cache-Control": "no-store",
      });
      return res.end();
    }
    const range = req.headers.range;
    if (range && stat.size > 0) {
      const m = /^bytes=(\d*)-(\d*)$/.exec(range);
      if (m) {
        const start = m[1] ? Number.parseInt(m[1], 10) : 0;
        const end = m[2] ? Math.min(Number.parseInt(m[2], 10), stat.size - 1) : stat.size - 1;
        if (start <= end && start < stat.size) {
          res.writeHead(206, {
            "Content-Type": contentType,
            "Content-Range": `bytes ${start}-${end}/${stat.size}`,
            "Content-Length": end - start + 1,
            "Accept-Ranges": "bytes",
            "Cache-Control": "no-store",
          });
          return fs.createReadStream(full, { start, end }).pipe(res);
        }
      }
    }
    res.writeHead(200, {
      "Content-Type": contentType,
      "Content-Length": stat.size,
      "Accept-Ranges": "bytes",
      "Cache-Control": "no-store",
    });
    fs.createReadStream(full).pipe(res);
  } catch (err) {
    sendJson(res, 400, { ok: false, error: String(err?.message || err) });
  }
});

function openBrowser(url) {
  if (process.platform === "win32") {
    spawn("cmd", ["/c", "start", "", url], { detached: true, stdio: "ignore" }).unref();
  } else if (process.platform === "darwin") {
    spawn("open", [url], { detached: true, stdio: "ignore" }).unref();
  } else {
    spawn("xdg-open", [url], { detached: true, stdio: "ignore" }).unref();
  }
}

for (const sig of ["SIGINT", "SIGTERM", "SIGBREAK", "SIGHUP"]) {
  process.on(sig, () => shutdownNow(`收到信号 ${sig}`));
}
process.on("exit", () => cleanupAllProcesses());

function startListening(tryPort, attemptsLeft) {
  const onErr = (err) => {
    if (err.code === "EADDRINUSE" && attemptsLeft > 0) {
      startListening(tryPort + 1, attemptsLeft - 1);
      return;
    }
    console.error(`[moon-studio] 无法监听端口 ${tryPort}: ${err.message}`);
    cleanupAllProcesses();
    process.exit(1);
  };
  server.once("error", onErr);
  server.listen(tryPort, host, () => {
    server.removeListener("error", onErr);
    port = tryPort;
    const url = `http://${host}:${port}/`;
    const pyMsg = PY ? `Python ${PY.version} 已就绪，请仅导入可信脚本` : "零 Python 纯 MoonBit 模式";
    const exitMsg = autoExit ? " | 关闭页面或窗口将自动清理全部进程" : "";
    console.log(`moon-board-ai Unified Arena listening at ${url} (${pyMsg}${exitMsg})`);
    if (autoOpen) openBrowser(url);
  });
}

startListening(port, 20);
