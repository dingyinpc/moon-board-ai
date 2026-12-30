// Shared asynchronous stdin/stdout host for UCI (April 2006) & UCCI (v3.0) MoonBit engines.
// Keeps readline responsive on the main thread while search executes in a Worker
// with a SharedArrayBuffer stop flag so `stop`, `ponderhit`, `isready`, wall-clock
// `movetime`/clock budgets, `go infinite`, `go ponder`, and `quit` follow protocol specs.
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

const GO_KEYWORDS = new Set([
  "searchmoves",
  "ponder",
  "draw",
  "wtime",
  "btime",
  "winc",
  "binc",
  "time",
  "opptime",
  "increment",
  "oppincrement",
  "movestogo",
  "depth",
  "nodes",
  "mate",
  "movetime",
  "infinite",
  "simulations",
]);

/**
 * Parses `go` timing & search mode flags.
 * Returns `{ isInfinite, isPonder, immediateBudgetMs, ponderBudgetMs }`.
 */
function parseGoHostTiming(mode, tokens, isFirstToMove, ucciUseMillisec) {
  let explicitDepthOrNodesOrMate = false;
  let isInfinite = false;
  let isPonder = false;
  let movetime = -1;
  let wtime = -1;
  let btime = -1;
  let winc = 0;
  let binc = 0;
  let timeRaw = -1;
  let incRaw = 0;
  let movestogo = 25;

  const parseIntSafe = (s) => (/^\d+$/.test(s) ? Number.parseInt(s, 10) : -1);

  for (let i = 1; i < tokens.length; i++) {
    const tok = tokens[i];
    if (tok === "infinite") {
      isInfinite = true;
    } else if (tok === "ponder") {
      isPonder = true;
    } else if (tok === "searchmoves") {
      while (i + 1 < tokens.length && !GO_KEYWORDS.has(tokens[i + 1])) {
        i++;
      }
    } else if ((tok === "depth" || tok === "nodes" || tok === "mate") && i + 1 < tokens.length) {
      if (tok === "depth" && tokens[i + 1] === "infinite") {
        isInfinite = true;
      } else {
        explicitDepthOrNodesOrMate = true;
      }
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
      timeRaw = parseIntSafe(tokens[++i]);
    } else if (tok === "increment" && i + 1 < tokens.length) {
      incRaw = Math.max(0, parseIntSafe(tokens[++i]));
    } else if ((tok === "opptime" || tok === "oppincrement" || tok === "simulations") && i + 1 < tokens.length) {
      i++;
    } else if (tok === "movestogo" && i + 1 < tokens.length) {
      const m = parseIntSafe(tokens[++i]);
      if (m >= 1) movestogo = m;
    }
  }

  let computedBudgetMs = null;
  if (!isInfinite && !explicitDepthOrNodesOrMate) {
    const unit = mode === "ucci" && !ucciUseMillisec ? 1000 : 1;
    if (movetime >= 0) {
      computedBudgetMs = Math.max(20, movetime * unit - 15);
    } else if (mode === "uci") {
      const rem = isFirstToMove ? wtime : btime;
      const inc = isFirstToMove ? winc : binc;
      if (rem >= 0) {
        const alloc = Math.floor(rem / movestogo + inc * 0.5);
        computedBudgetMs = Math.max(25, Math.min(alloc, Math.max(25, Math.floor(rem * 0.4))));
      }
    } else if (timeRaw >= 0) {
      const rem = timeRaw * unit;
      const inc = incRaw * unit;
      const alloc = Math.floor(rem / movestogo + inc * 0.5);
      computedBudgetMs = Math.max(25, Math.min(alloc, Math.max(25, Math.floor(rem * 0.4))));
    }
  }

  if (isPonder) {
    return {
      isInfinite: false,
      isPonder: true,
      immediateBudgetMs: null,
      ponderBudgetMs: computedBudgetMs !== null ? computedBudgetMs : 400,
    };
  }
  return {
    isInfinite,
    isPonder: false,
    immediateBudgetMs: computedBudgetMs,
    ponderBudgetMs: null,
  };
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
  let busyIsPonder = false;
  let busyPonderBudgetMs = null;
  let busyStopReceived = false;
  let busyDrawOnPonderhit = false;
  let lastStreamedScore = 1;
  let deferredDone = null;
  let activeTimer = null;
  let workerExited = false;
  let rlClosed = false;
  let firstToMove = true;
  let ucciUseMillisec = true;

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

  function finishDone(msg) {
    clearActiveTimer();
    deferredDone = null;
    for (let out of msg.lines) {
      if (
        mode === "ucci" &&
        busyDrawOnPonderhit &&
        out.startsWith("bestmove ") &&
        !out.endsWith(" draw") &&
        lastStreamedScore <= 0
      ) {
        out = out + " draw";
      }
      process.stdout.write(out + "\n");
    }
    busy = false;
    busyIsGo = false;
    busyIsInfinite = false;
    busyIsPonder = false;
    busyPonderBudgetMs = null;
    busyStopReceived = false;
    busyDrawOnPonderhit = false;
    lastStreamedScore = 1;
    if (msg.quit) {
      shutdown(0);
      return;
    }
    pump();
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
    busyIsPonder = item.isPonder;
    busyPonderBudgetMs = item.ponderBudgetMs;
    busyStopReceived = Boolean(item.preStopped);
    deferredDone = null;
    clearActiveTimer();
    if (item.isGo) {
      Atomics.store(stopView, 0, item.preStopped ? 1 : 0);
      if (!item.preStopped && item.immediateBudgetMs !== null) {
        activeTimer = setTimeout(() => {
          Atomics.store(stopView, 0, 1);
        }, item.immediateBudgetMs);
      }
    }
    worker.postMessage({ type: "line", line: item.line });
    // A GUI can send position, go and control commands in a single write.
    // Wait for earlier setup to finish, then handle these before the search ends.
    if (item.isGo) {
      for (const control of item.controls) {
        if (control === "isready") process.stdout.write("readyok\n");
        else handlePonderHit(control === "ponderhit draw");
      }
    }
  }

  function handlePonderHit(draw) {
    if (!busyIsPonder || busyStopReceived) return;
    busyIsPonder = false;
    busyDrawOnPonderhit = mode === "ucci" && draw;
    if (deferredDone !== null) {
      finishDone(deferredDone);
    } else {
      clearActiveTimer();
      activeTimer = setTimeout(() => {
        Atomics.store(stopView, 0, 1);
      }, busyPonderBudgetMs ?? 400);
    }
  }

  worker.on("message", (msg) => {
    if (!msg) return;
    if (msg.type === "out") {
      if (mode === "ucci") {
        const m = msg.line.match(/\bscore\s+(-?\d+)\b/);
        if (m) lastStreamedScore = Number.parseInt(m[1], 10);
      }
      process.stdout.write(msg.line + "\n");
      return;
    }
    if (msg.type === "done") {
      // Per UCI 2006 & UCCI 3.0 specs: `go infinite` and `go ponder` must NOT emit `bestmove`
      // before receiving `stop` or `ponderhit` (unless stdin closed / quit requested).
      if (
        busyIsGo &&
        (busyIsInfinite || busyIsPonder) &&
        !busyStopReceived &&
        !rlClosed &&
        !queue.some((it) => it.isQuit)
      ) {
        deferredDone = msg;
        return;
      }
      finishDone(msg);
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
    } else if (mode === "ucci" && cmd === "setoption") {
      const lower = tokens.map((t) => t.toLowerCase());
      const idx = lower.indexOf("usemillisec");
      if (idx >= 0) {
        const val = lower[idx + 1] === "value" ? lower[idx + 2] : lower[idx + 1];
        if (val === "true") ucciUseMillisec = true;
        if (val === "false") ucciUseMillisec = false;
      }
    }

    if (cmd === "stop") {
      if (busy && busyIsGo) {
        busyStopReceived = true;
        clearActiveTimer();
        if (deferredDone !== null) {
          finishDone(deferredDone);
        } else {
          Atomics.store(stopView, 0, 1);
        }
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
          queue.push({
            line: clean,
            isGo: false,
            isInfinite: false,
            isPonder: false,
            immediateBudgetMs: null,
            ponderBudgetMs: null,
            preStopped: false,
          });
          pump();
        }
      }
      return;
    }

    const pendingGo = queue.at(-1);
    if (pendingGo?.isGo && (cmd === "isready" || cmd === "ponderhit")) {
      pendingGo.controls.push(cmd === "ponderhit" && tokens[1]?.toLowerCase() === "draw"
        ? "ponderhit draw" : cmd);
      return;
    }

    if (cmd === "ponderhit") {
      if (busy && busyIsGo && busyIsPonder) {
        handlePonderHit(tokens[1]?.toLowerCase() === "draw");
      } else if (!busy) {
        queue.push({
          line: clean,
          isGo: false,
          isInfinite: false,
          isPonder: false,
          immediateBudgetMs: null,
          ponderBudgetMs: null,
          preStopped: false,
        });
        pump();
      }
      return;
    }

    if (cmd === "isready" && busy && busyIsGo) {
      // UCI/UCCI requires immediate `readyok` even while calculating or pondering
      process.stdout.write("readyok\n");
      return;
    }

    if (cmd === "quit") {
      if (busy && busyIsGo) {
        busyStopReceived = true;
        clearActiveTimer();
        if (deferredDone !== null) {
          queue.push({
            line: clean,
            isGo: false,
            isInfinite: false,
            isPonder: false,
            immediateBudgetMs: null,
            ponderBudgetMs: null,
            preStopped: false,
            isQuit: true,
          });
          finishDone(deferredDone);
          return;
        }
        Atomics.store(stopView, 0, 1);
      }
      queue.push({
        line: clean,
        isGo: false,
        isInfinite: false,
        isPonder: false,
        immediateBudgetMs: null,
        ponderBudgetMs: null,
        preStopped: false,
        isQuit: true,
      });
      pump();
      return;
    }

    if (
      busy &&
      (busyIsInfinite || busyIsPonder) &&
      (cmd === "position" || cmd === "ucinewgame" || cmd === "uccinewgame" || cmd === "go")
    ) {
      busyStopReceived = true;
      if (deferredDone !== null) {
        finishDone(deferredDone);
      } else {
        Atomics.store(stopView, 0, 1);
      }
    }

    const isGo = cmd === "go";
    const timing = isGo
      ? parseGoHostTiming(mode, tokens, firstToMove, ucciUseMillisec)
      : { isInfinite: false, isPonder: false, immediateBudgetMs: null, ponderBudgetMs: null };
    queue.push({
      line: clean,
      isGo,
      controls: [],
      isInfinite: timing.isInfinite,
      isPonder: timing.isPonder,
      immediateBudgetMs: timing.immediateBudgetMs,
      ponderBudgetMs: timing.ponderBudgetMs,
      preStopped: false,
    });
    pump();
  });

  rl.on("close", () => {
    rlClosed = true;
    if (busy && (busyIsInfinite || busyIsPonder)) {
      busyStopReceived = true;
      if (deferredDone !== null) {
        finishDone(deferredDone);
        return;
      }
      if (queue.every((it) => !it.isQuit)) {
        Atomics.store(stopView, 0, 1);
      }
    }
    if (!busy && queue.length === 0) {
      shutdown(0);
    }
  });
}
