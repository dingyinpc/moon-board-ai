#!/usr/bin/env node
// Real stdin/stdout UCCI Chinese Chess engine launcher backed by MoonBit (bridge/stdio)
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
  const clean = line.replace(/^\uFEFF/, "");
  const reply = JSON.parse(mod.ucci_handle_line(clean));
  for (const out of reply.lines) {
    process.stdout.write(out + "\n");
  }
  if (reply.quit) {
    rl.close();
    process.exit(0);
  }
});
