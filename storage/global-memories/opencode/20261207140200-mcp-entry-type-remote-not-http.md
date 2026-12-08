---
date: 2026-12-07
keywords: ["opencode", "mcp", "mcp-servers", "type-remote"]
aliases: ["type http does not load", "opencode mcp config shape"]
---

## An OpenCode MCP entry is `mcp.servers` + `type: "remote"` — `type: "http"` silently does not load

OpenCode's own config takes `{ "mcp": { "servers": { "<name>": { "type": "remote", "url": ..., "headers": {...}, "disabled": false } } } }`. `type: "http"` belongs to the dev-bot **module manifest** schema (`src/agentic/<module>/mcp.json`), which is translated per harness — pasting that shape into `opencode.jsonc` yields an entry the harness does not load, with no error. Copy the shape from a working entry in the same file (`signoz`, `sentry`, `atlassian` are all `remote` + `url` + optional `headers`); `{env:VAR}` substitution works inside `headers`.
