#!/usr/bin/env node
// Real stdin/stdout UCI Chess engine launcher backed by MoonBit (bridge/stdio)
import { runProtocolEntry } from "./proto-runner.mjs";

await runProtocolEntry("uci", import.meta.url);
