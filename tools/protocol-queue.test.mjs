// Exercise real pipes. A single write keeps go queued behind position.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { createInterface } from "node:readline";
import { test } from "node:test";

async function withEngine(mode, check) {
  const child = spawn(process.execPath, ["bin/moon-" + mode + ".mjs"], {
    stdio: ["pipe", "pipe", "inherit"],
  });
  const closed = once(child, "close");
  const lines = createInterface({ input: child.stdout })[Symbol.asyncIterator]();
  const send = (commands) => child.stdin.write(commands + "\n");
  async function reply() {
    for (;;) {
      const { value, done } = await lines.next();
      assert.ok(!done, "engine exited before replying");
      if (!value.startsWith("info ")) return value;
    }
  }
  // Closing the child also releases a pending read if an infinite search stalls.
  const deadline = setTimeout(() => child.kill(), 5000);
  try {
    send(mode);
    while ((await reply()) !== mode + "ok") { /* skip id and options */ }
    await check(send, reply, () => child.stdin.end());
    const [code, signal] = await closed;
    assert.equal(signal, null, "engine failed to exit before deadline");
    assert.equal(code, 0);
  } finally {
    clearTimeout(deadline);
    child.kill();
  }
}

for (const mode of ["uci", "ucci"]) {
  const infinite = mode === "uci" ? "go infinite" : "go depth infinite";
  const ponder = mode === "uci" ? "go ponder wtime 2000 btime 2000" : "go ponder time 2000";
  for (const go of [infinite, ponder]) {
    test(mode + " exits when quit arrives in the same batch as " + go, async () => {
      await withEngine(mode, async (send, reply) => {
        // Keep stdin open so EOF cannot mask a missing quit interrupt.
        send("position startpos\n" + go + "\nquit");
        if (mode === "ucci") {
          let last = await reply();
          if (last.startsWith("bestmove ") || last === "nobestmove") last = await reply();
          assert.equal(last, "bye");
        }
      });
    });
  }

  test(mode + " cancels a queued infinite search at EOF", async () => {
    await withEngine(mode, async (send, _reply, endInput) => {
      send("position startpos\n" + infinite);
      endInput();
    });
  });

  test(mode + " answers queued readiness checks before stop", async () => {
    await withEngine(mode, async (send, reply) => {
      send("position startpos\n" + infinite + "\nisready\nisready");
      assert.equal(await reply(), "readyok");
      assert.equal(await reply(), "readyok");
      send("stop");
      assert.match(await reply(), /^bestmove [a-i][0-9][a-i][0-9]/);
      send("quit");
      if (mode === "ucci") assert.equal(await reply(), "bye");
    });
  });

  test(mode + " applies an immediate ponderhit to the queued search", async () => {
    const clocks = mode === "uci" ? "wtime 2000 btime 2000" : "time 2000";
    await withEngine(mode, async (send, reply) => {
      send("position startpos\ngo ponder " + clocks + " movestogo 20\nponderhit");
      assert.match(await reply(), /^bestmove [a-i][0-9][a-i][0-9]/);
      send("quit");
      if (mode === "ucci") assert.equal(await reply(), "bye");
    });
  });
}
