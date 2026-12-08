---
date: 2026-11-18
keywords: ["graphify", "mcp", "request_handlers", "serve-shim"]
aliases: ["graphify tools disappeared", "graphify MCP failed permanently"]
trigger-on: ["graphify-mcp-serve-shim", "mcp-sdk-version-mismatch"]
---

## The graphify serve shim breaks on mcp 2.x and the tools vanish silently

`graphifyy` declares `mcp>=1,<3`, and a devbot install resolved `mcp 2.3.0`, but `graphify-serve-shim.py` wired `tools/call` and `tools/list` through `server.request_handlers` — an mcp 1.x-only dict. On 2.x the shim raises `AttributeError: 'Server' object has no attribute 'request_handlers'. Did you mean: '_request_handlers'?` before serving, so opencode marks the local MCP server failed **permanently** (it does not hot-restart) and every `graphify_*` tool disappears for the session while the `graphify` CLI keeps working. The only trace is `.agents/logs/graphify-mcp.log`. Fixed in GET-E/dev-bot PR #115 (merged to `main` as `20ce5176`): detect `hasattr(server, "request_handlers")` for 1.x, else use `get_request_handler(method)` / `add_request_handler(method, params_type, handler)`, whose handler takes `(ctx, params)` and returns the result model directly instead of a `ServerResult`. Two traps in that port: capture the upstream handler **before** `add_request_handler` (reading it back afterwards returns your own wrapper and recurses forever), and mcp 2.x renamed the tool field `inputSchema` to `input_schema`. Pinning `mcp<2` in the uv tool env is a valid stopgap because graphifyy allows 1.x, but `uv tool upgrade` re-resolves and re-breaks it.
