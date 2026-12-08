---
date: 2026-11-24
keywords: ["opencode", "mcp", "type-http", "v1-migration", "malformed-config"]
aliases: ["mcp server missing after migration", "notion mcp not loaded"]
trigger-on: ["opencode-mcp-config", "mcp-transport-type"]
---

## MCP servers declared with `type: http` are silently dropped in opencode v2

V2 requires remote MCP servers to declare `type: "remote"`. A config that still says `type: "http"` — the v1 spelling — is rejected at load and the server never reaches the tool list. The only evidence is one log line per startup in `~/.local/share/opencode/log/opencode.log`:

```
configuration normalization diagnostic source=…/opencode.jsonc path=$.mcp.servers.notion
kind=invalid action="skipped malformed recognized value"
```

The symptom is an MCP that `devbot tool project-for-path --key mcps` reports as `enabled` while `search({namespace: "<name>"})` returns nothing, and `opencode mcp list` does not show it at all. dev-bot's `src/harnesses/opencode-v2/lib/migrate_v1.py` copies v1 entries verbatim (only inverting `enabled` into `disabled`) without translating the transport name, so any project that used `http` in v1 loses that server on migration. Fix the entry to `"type": "remote"`; MCP servers reload when the config file is saved, so no restart is needed once the name is valid.
