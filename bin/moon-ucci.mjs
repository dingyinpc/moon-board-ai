#!/usr/bin/env node
// Real stdin/stdout UCCI Chinese Chess engine launcher backed by MoonBit (bridge/stdio)
import { runProtocolEntry } from "./proto-runner.mjs";

await runProtocolEntry("ucci", import.meta.url);
