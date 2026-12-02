---
date: 2026-12-02
keywords: ["claudecode", "mcp", "permissions", "consent", "headless"]
aliases:
  ["auto-allow mcp tools", "claude_mcp_allow", "devbot-managed-permissions"]
see: ["ADRs/20261201112851-v2-declares-unported-v1-hooks.md"]
---

## dev-bot grants its own MCP servers' tools, and records what it granted

Claude Code asks permission the first time a session calls an MCP tool. That prompt is a real consent boundary — a tool reads files and reaches the network — but an unattended session cannot answer it, so a server dev-bot had just wired was unusable headlessly: the audit's `websearch` probe was refused and recorded as unproven. The adapter-level fix (the audit launcher passing `--allowedTools`) solved only the audit.

**Decided:** `init.sh` writes one `mcp__<server>__*` rule per MCP server it registered, into `.claude/settings.local.json`, for every project. The rule names a server, never a blanket `mcp__*` (which the host ignores as an unanchored glob anyway), and a `.` or space in a server name becomes `_`.

**It tracks what dev-bot wired, not what is installed.** Every rule written is recorded in `.claude/.devbot-managed-permissions`; the record is what makes "ours to remove" decidable. A server a later run no longer registers has its rule retired, a rule the project wrote itself is never touched, and a second run writes nothing. A project that does not want the grant sets `"claude_mcp_allow": false` in its project config — that path reconciles to an empty set rather than skipping, so rules dev-bot wrote earlier are retired too.

**The trade, stated once:** enabling a module now widens what a headless session on that project may call, without a prompt. That is the point — a headless run cannot ask — and the record is what keeps it reversible and visible in the settings file.

**Unproven when written:** whether `permissions.allow` accepts the `mcp__<server>__*` form. The official permissions docs list `mcp__puppeteer__*` as an allow rule; a review of the change rejected it as invalid for this file. The launcher's own flag was removed in the same change so the next audit round settles it by behaviour: with no flag, the audit's `websearch` probe answers only if the rule works, and a refusal shows as a §4 NOTE rather than a FAIL.
