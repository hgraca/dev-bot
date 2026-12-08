---
date: 2026-10-01
keywords: ["opencode", "mcp", "enabled", "config"]
trigger-on: ["opencode-mcp-config"]
---

## OpenCode 1.18.34 ignores `enabled: false` inside a full MCP server definition

An `mcp` entry written as a complete definition with the flag off — `{ "type": "remote", "url": "...", "enabled": false }` (or a `type: local` + `command` equivalent) — is **still started**. Verified live on opencode 1.18.34: four servers declared `enabled: false` in `opencode.jsonc` (atlassian, playwright, sentry, signoz) all appeared in the agent's tool palette; `signoz` and `sentry` answered real calls, and the `playwright` wrapper was running as a child process with a live container. The opencode config schema (`https://opencode.ai/config.json`) documents `enabled` as "Enable or disable the MCP server on startup" and offers a _second_ MCP variant that is a bare `{ "enabled": boolean }` override object — so the in-definition flag is evidently not honoured, while the bare-override form is the intended disable mechanism.

Consequence: a server the user switched off still consumes tool-schema context and may reach the network. Fix by emitting a disabled server as the bare override `{ "enabled": false }` (with the definition supplied elsewhere) or by omitting it from the generated `mcp` block entirely — and verify live, never by trusting the flag. A secondary cause to rule out is a stale resolved config cached in `~/.local/share/opencode/opencode.db` (the server's port string was present there). Re-check on a newer opencode before attributing this to dev-bot; if the in-definition flag is honored upstream, the bug is the generator.
