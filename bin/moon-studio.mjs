#!/usr/bin/env node
// Zero-Python static HTTP launcher for moon-board-ai Web Arena.
// Runs 100% natively on compiled MoonBit (web/engine.js) without requiring Python.
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const webDir = path.join(repoRoot, "web");

let port = 8080;
const args = process.argv.slice(2);
for (let i = 0; i < args.length; i++) {
  if ((args[i] === "--port" || args[i] === "-p") && i + 1 < args.length) {
    const p = Number.parseInt(args[i + 1], 10);
    if (p > 0 && p < 65536) port = p;
  }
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

const server = http.createServer((req, res) => {
  const urlPath = decodeURIComponent((req.url || "/").split("?")[0]);
  if (urlPath === "/api/health") {
    res.writeHead(404, { "Content-Type": "application/json; charset=utf-8" });
    res.end(JSON.stringify({ studio: false, mode: "pure-moonbit" }));
    return;
  }
  const rel = urlPath === "/" ? "index.html" : urlPath.replace(/^\/+/, "");
  let full = path.resolve(webDir, rel);
  if (rel === "engine.js" && !fs.existsSync(full)) {
    const built = path.join(repoRoot, "_build", "js", "release", "build", "bridge", "web", "web.js");
    if (fs.existsSync(built)) full = built;
  } else if (!full.startsWith(webDir)) {
    res.writeHead(403, { "Content-Type": "text/plain; charset=utf-8" });
    res.end("Forbidden");
    return;
  }
  if (!fs.existsSync(full) || fs.statSync(full).isDirectory()) {
    res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
    res.end("Not Found");
    return;
  }
  const ext = path.extname(full).toLowerCase();
  res.writeHead(200, { "Content-Type": MIME[ext] || "application/octet-stream" });
  fs.createReadStream(full).pipe(res);
});

server.listen(port, "127.0.0.1", () => {
  console.log(`moon-board-ai Pure-MoonBit Arena (Zero Python) running at http://127.0.0.1:${port}/`);
});
