---
date: 2026-12-02
keywords: ["mcp-meta", "tools-mcp", "discovery", "launcher"]
aliases: ["tool registration contract"]
---

# The devbot-tools discovery contract: a clean exit, a name and a description

`runMcpMeta` in `src/agentic/tools-mcp/server/start-tools-mcp.ts` exposes a `*.mcp.sh` only when `mcp-meta` exits 0 **and** the trimmed stdout parses to an object with a truthy string `name`; the caller then skips it unless `description` is truthy too. A document with a name but no description is silently dropped, so a tool can look fine from a shell and never appear in the palette.

## Two launchers must never be executed

`src/agentic/chrome-devtools/serve.mcp.sh` falls through to `exec node …` and `src/agentic/sonarqube/serve.mcp.sh` to `exec bun …` (the stdio bridge to its HTTP gateway, after ensuring the container) — neither answers `mcp-meta`. Invoking them to discover tools starts a real long-lived server — and for SonarQube can start its gateway container — on any machine where that runtime resolves, and the call only ends at the timeout. A scan must skip them by path and assert the set separately; `test_tool_routing.py` also asserts neither file mentions `mcp-meta`, which catches a launcher that later grows into a tool.
