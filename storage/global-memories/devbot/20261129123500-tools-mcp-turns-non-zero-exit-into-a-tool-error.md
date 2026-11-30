---
date: 2026-11-29
keywords: ["devbot", "tools-mcp", "exit-code", "unsupported-envelope"]
trigger-on: ["tools-mcp-tool-contract"]
---

## tools-mcp turns any non-zero tool exit into an MCP tool error

A `tools-mcp`-served tool must exit **0** for every answer the agent is meant to read, including a structured refusal such as `{"status":"unsupported"}`. The runner rejects a non-zero exit and reports a tool error, so the envelope never reaches the model — the tool appears broken instead of declining. Discrimination belongs in the payload (`status`, an `ok: false` field), never in the exit code. Reserved for genuine failures only: usage errors, engine failures, unreachable backends.
