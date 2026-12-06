// Shared asynchronous stdin/stdout host for UCI & UCCI MoonBit engines.
// Keeps readline responsive on the main thread while search executes in a Worker
// with a SharedArrayBuffer stop flag so `stop` and `isready` work mid-search.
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
      if (msg.isGo) {
        parentPort.postMessage({ type: "search_started" });
      }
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
  let workerExited = false;
  let rlClosed = false;

  const rl = readline.createInterface({
    input: process.stdin,
    crlfDelay: Infinity,
  });

  function shutdown(code = 0) {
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
    if (item.isGo) {
      // Only preserve stop flag if user already sent `stop` specifically targeting a queued infinite search
      Atomics.store(stopView, 0, item.preStopped ? 1 : 0);
    }
    worker.postMessage({ type: "line", line: item.line, isGo: item.isGo });
  }

  worker.on("message", (msg) => {
    if (!msg) return;
    if (msg.type === "out") {
      process.stdout.write(msg.line + "\n");
      return;
    }
    if (msg.type === "search_started") {
      return;
    }
    if (msg.type === "done") {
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

    if (cmd === "stop") {
      if (busy && busyIsGo) {
        Atomics.store(stopView, 0, 1);
      } else {
        // Check if there is an unstarted `go infinite` waiting in queue
        let marked = false;
        for (let i = queue.length - 1; i >= 0; i--) {
          if (queue[i].isGo && queue[i].isInfinite) {
            queue[i].preStopped = true;
            marked = true;
            break;
          }
        }
        if (!marked && !busy && queue.length === 0) {
          queue.push({ line: clean, isGo: false, isInfinite: false });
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
      if (busy && busyIsInfinite) {
        Atomics.store(stopView, 0, 1);
      }
      queue.push({ line: clean, isGo: false, isInfinite: false, isQuit: true });
      pump();
      return;
    }

    const isGo = cmd === "go";
    const isInfinite = isGo && tokens.includes("infinite");
    queue.push({ line: clean, isGo, isInfinite, preStopped: false });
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
