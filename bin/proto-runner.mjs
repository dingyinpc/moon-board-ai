// Shared asynchronous stdin/stdout host for UCI & UCCI MoonBit engines.
// Keeps readline responsive on the main thread while search executes in a Worker
// with a SharedArrayBuffer stop flag so `stop`, `isready`, wall-clock `movetime` /
// clock budgets, and `quit` work cleanly even during deep or infinite searches.
import readline from "node:readline";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import fs from "node:fs";
import { Worker, isMainThread, parentPort, workerData } from "node:worker_threads";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

function resolveStdioJs() {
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
  return target;
}

/**
 * Computes a real wall-clock hard stop budget (ms) for timed `go` commands when
 * no explicit `depth`, `nodes`, or `infinite` token is present. Returns null if untimed.
 */
function computeWallClockBudgetMs(mode, tokens, isFirstToMove) {
  let explicitDepthOrNodes = false;
  let isInfinite = false;
  let movetime = -1;
  let wtime = -1;
  let btime = -1;
  let winc = 0;
  let binc = 0;
  let timeMs = -1;
  let incMs = 0;
  let movestogo = 25;

  const parseIntSafe = (s) => (/^\d+$/.test(s) ? Number.parseInt(s, 10) : -1);

  for (let i = 1; i < tokens.length; i++) {
    const tok = tokens[i];
    if (tok === "infinite") {
      isInfinite = true;
    } else if ((tok === "depth" || tok === "nodes") && i + 1 < tokens.length) {
      explicitDepthOrNodes = true;
      i++;
    } else if (tok === "movetime" && i + 1 < tokens.length) {
      movetime = parseIntSafe(tokens[++i]);
    } else if (tok === "wtime" && i + 1 < tokens.length) {
      wtime = parseIntSafe(tokens[++i]);
    } else if (tok === "btime" && i + 1 < tokens.length) {
      btime = parseIntSafe(tokens[++i]);
    } else if (tok === "winc" && i + 1 < tokens.length) {
      winc = Math.max(0, parseIntSafe(tokens[++i]));
    } else if (tok === "binc" && i + 1 < tokens.length) {
      binc = Math.max(0, parseIntSafe(tokens[++i]));
    } else if (tok === "time" && i + 1 < tokens.length) {
      timeMs = parseIntSafe(tokens[++i]);
    } else if (tok === "increment" && i + 1 < tokens.length) {
      incMs = Math.max(0, parseIntSafe(tokens[++i]));
    } else if (tok === "movestogo" && i + 1 < tokens.length) {
      const m = parseIntSafe(tokens[++i]);
      if (m >= 1) movestogo = m;
    }
  }

  if (isInfinite || explicitDepthOrNodes) return null;
  if (movetime >= 0) {
    // Leave tiny safety margin so GUI clock does not flag
    return Math.max(20, movetime - 15);
  }
  if (mode === "uci") {
    const rem = isFirstToMove ? wtime : btime;
    const inc = isFirstToMove ? winc : binc;
    if (rem >= 0) {
      const alloc = Math.floor(rem / movestogo + inc * 0.5);
      return Math.max(25, Math.min(alloc, Math.max(25, Math.floor(rem * 0.4))));
    }
  } else if (timeMs >= 0) {
    const alloc = Math.floor(timeMs / movestogo + incMs * 0.5);
    return Math.max(25, Math.min(alloc, Math.max(25, Math.floor(timeMs * 0.4))));
  }
  return null;
}

/** Tracks side-to-move for clock budget calculation (`First` = White/Red, `Second` = Black). */
function inferSideAfterPosition(tokens) {
  let firstToMove = true;
  let idx = 1;
  if (tokens[idx] === "startpos") {
    idx++;
  } else if (tokens[idx] === "fen") {
    idx++;
    const fenTokens = [];
    while (idx < tokens.length && tokens[idx] !== "moves") {
      fenTokens.push(tokens[idx++]);
    }
    if (fenTokens.length >= 2 && fenTokens[1].toLowerCase() === "b") {
      firstToMove = false;
    }
  }
  if (idx < tokens.length && tokens[idx] === "moves") {
    const moveCount = tokens.length - idx - 1;
    if (moveCount % 2 === 1) firstToMove = !firstToMove;
  }
  return firstToMove;
}

export async function runProtocolEntry(mode, entryFileUrl) {
  if (!isMainThread) {
    const { stopBuf, mode: workerMode } = workerData;
    const stopView = new Int32Array(stopBuf);
    const mod = await import(pathToFileURL(resolveStdioJs()).href);
    const setProbe = mod[`${workerMode}_set_stop_probe`];
    const setSink = mod[`${workerMode}_set_info_sink`];
    const handleLine = mod[`${workerMode}_handle_line`];

    if (typeof setProbe === "function") {
      setProbe(() => Atomics.load(stopView, 0) !== 0);
    }
    if (typeof setSink === "function") {
      setSink((line) => {
        parentPort.postMessage({ type: "out", line });
      });
    }

    parentPort.on("message", (msg) => {
      if (!msg || msg.type !== "line") return;
      const reply = JSON.parse(handleLine(msg.line));
      parentPort.postMessage({
        type: "done",
        lines: reply.lines,
        quit: Boolean(reply.quit),
      });
    });
    return;
  }

  // Main thread: verify stdio.js exists early before spawning worker
  resolveStdioJs();

  const stopBuf = new SharedArrayBuffer(4);
  const stopView = new Int32Array(stopBuf);
  const worker = new Worker(new URL(entryFileUrl), {
    workerData: { stopBuf, mode },
  });

  const queue = [];
  let busy = false;
  let busyIsGo = false;
  let busyIsInfinite = false;
  let activeTimer = null;
  let workerExited = false;
  let rlClosed = false;
  let firstToMove = true;

  const rl = readline.createInterface({
    input: process.stdin,
    crlfDelay: Infinity,
  });

  function clearActiveTimer() {
    if (activeTimer !== null) {
      clearTimeout(activeTimer);
      activeTimer = null;
    }
  }

  function shutdown(code = 0) {
    clearActiveTimer();
    if (!workerExited) {
      workerExited = true;
      worker.terminate().finally(() => {
        rl.close();
        process.exit(code);
      });
    } else {
      rl.close();
      process.exit(code);
    }
  }

  function pump() {
    if (busy || queue.length === 0) {
      if (rlClosed && !busy && queue.length === 0) {
        shutdown(0);
      }
      return;
    }
    const item = queue.shift();
    busy = true;
    busyIsGo = item.isGo;
    busyIsInfinite = item.isInfinite;
    clearActiveTimer();
    if (item.isGo) {
      Atomics.store(stopView, 0, item.preStopped ? 1 : 0);
      if (!item.preStopped && item.budgetMs !== null) {
        activeTimer = setTimeout(() => {
          Atomics.store(stopView, 0, 1);
        }, item.budgetMs);
      }
    }
    worker.postMessage({ type: "line", line: item.line });
  }

  worker.on("message", (msg) => {
    if (!msg) return;
    if (msg.type === "out") {
      process.stdout.write(msg.line + "\n");
      return;
    }
    if (msg.type === "done") {
      clearActiveTimer();
      for (const out of msg.lines) {
        process.stdout.write(out + "\n");
      }
      busy = false;
      busyIsGo = false;
      busyIsInfinite = false;
      if (msg.quit) {
        shutdown(0);
        return;
      }
      pump();
    }
  });

  worker.on("error", (err) => {
    process.stderr.write(`Worker error: ${err?.stack || err}\n`);
    shutdown(1);
  });

  rl.on("line", (raw) => {
    const clean = raw.replace(/^\uFEFF/, "").trim();
    if (!clean) return;
    const tokens = clean.split(/\s+/);
    const cmd = tokens[0];

    if (cmd === "position") {
      firstToMove = inferSideAfterPosition(tokens);
    } else if (
      cmd === "ucinewgame" ||
      cmd === "uccinewgame" ||
      (cmd === "setoption" && tokens.length >= 2 && tokens[1].toLowerCase() === "newgame")
    ) {
      firstToMove = true;
    }

    if (cmd === "stop") {
      if (busy && busyIsGo) {
        clearActiveTimer();
        Atomics.store(stopView, 0, 1);
      } else {
        let marked = false;
        for (let i = queue.length - 1; i >= 0; i--) {
          if (queue[i].isGo) {
            queue[i].preStopped = true;
            marked = true;
            break;
          }
        }
        if (!marked && !busy && queue.length === 0) {
          queue.push({ line: clean, isGo: false, isInfinite: false, budgetMs: null, preStopped: false });
          pump();
        }
      }
      return;
    }

    if (cmd === "isready" && busy && busyIsGo) {
      // UCI/UCCI requires immediate `readyok` even while calculating
      process.stdout.write("readyok\n");
      return;
    }

    if (cmd === "quit") {
      // Abort any currently active search immediately (batch-piped `go` still in `queue` completes first)
      if (busy && busyIsGo) {
        clearActiveTimer();
        Atomics.store(stopView, 0, 1);
      }
      queue.push({ line: clean, isGo: false, isInfinite: false, budgetMs: null, preStopped: false, isQuit: true });
      pump();
      return;
    }

    // If a new position/newgame/go arrives while an infinite search was left unstopped, stop it safely
    if (
      busy &&
      busyIsInfinite &&
      (cmd === "position" || cmd === "ucinewgame" || cmd === "uccinewgame" || cmd === "go")
    ) {
      Atomics.store(stopView, 0, 1);
    }

    const isGo = cmd === "go";
    const isInfinite = isGo && tokens.includes("infinite");
    const budgetMs = isGo ? computeWallClockBudgetMs(mode, tokens, firstToMove) : null;
    queue.push({ line: clean, isGo, isInfinite, budgetMs, preStopped: false });
    pump();
  });

  rl.on("close", () => {
    rlClosed = true;
    if (busy && busyIsInfinite && queue.every((it) => !it.isQuit)) {
      Atomics.store(stopView, 0, 1);
    }
    if (!busy && queue.length === 0) {
      shutdown(0);
    }
  });
}
