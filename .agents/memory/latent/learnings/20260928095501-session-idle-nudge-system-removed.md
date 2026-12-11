---
date: 2026-09-28
keywords: ["devbot", "agent-communication", "nudge", "plugin", "session-idle"]
superseded_by: ["learnings/20261111120200-agent-communication-idle-validator.md"]
---

# The session-idle nudge system is gone; agent-communication is a marker validator

> **Superseded in part by** `learnings/20261111120200-agent-communication-idle-validator.md` (2026-11-11) — agent-communication now consumes `session.idle` through a log-only validator plugin.

Notes about "nudge plugins" — `agent-communication`, `remember-session` and `auto-recover` injecting
hidden `{ hidden: true }` prompts on `session.idle` — describe a system that no longer exists.
`agent-communication` is now a marker-validation MCP tool
(`src/agentic/agent-communication/tools/agent-communication.mcp.sh`) that checks a message's last
non-empty line against the marker set its skill's `## Canonical Status Markers` table defines (read the
table, not this note: the set changes). The idle pass that runs it is
`hooks/opencode/on-session-idle-validate.ts`, wired through `hooks.json`, and it injects no nudge;
`src/agentic/memory/hooks/opencode/` (the remember-session plugin) is gone. Treat any memory referring
to nudge prompts, `NEEDS_INPUT` suppression in an idle plugin, or the watermark as historical.
