#!/usr/bin/env node
// Persistent stdin/stdout JSON referee worker backed by MoonBit (bridge/stdio)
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

rl.on("line", (line) => {
  const clean = line.replace(/^\uFEFF/, "").trim();
  if (!clean) return;
  let req;
  try {
    req = JSON.parse(clean);
  } catch (err) {
    process.stdout.write(JSON.stringify({ ok: false, error: String(err) }) + "\n");
    return;
  }
  if (req.cmd === "new") {
    process.stdout.write(mod.referee_new(req.game || "chess", req.fen || "") + "\n");
  } else if (req.cmd === "step") {
    process.stdout.write(mod.referee_step(req.move || "") + "\n");
  } else if (req.cmd === "quit") {
    rl.close();
    process.exit(0);
  } else {
    process.stdout.write(JSON.stringify({ ok: false, error: "unknown cmd" }) + "\n");
  }
});
