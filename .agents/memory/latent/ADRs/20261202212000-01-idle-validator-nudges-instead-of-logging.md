---
date: 2026-12-02
keywords: ["agent-communication", "WAITING_FOR_PTY", "nudge", "session.idle"]
see: ["learnings/20261111120200-agent-communication-idle-validator.md"]
---

## The idle validator nudges an unbacked wait instead of only logging it

The session-idle pass was log-only by deliberate design: injecting on `session.idle` re-entered the same hook, and the assistant-message dedupe key made that a loop hazard. That decision is narrowed, not reversed. Where a host can reach the agent without buying a new turn, a turn ending on `[WAITING_FOR_PTY]` with nothing running is now corrected in the same execution: opencode v2 hooks `experimental.idle` — whose admitted input runs "in the same execution instead of the Session going idle" — and decides from the host's own `background` list rather than from message parts; Claude Code's Stop hook emits `hookSpecificOutput.additionalContext`, which reaches Claude Code only because the manifest sets `forward: true` on the dispatcher. opencode v1 keeps the log-only pass. The validator reports the case as its own exit code (3), so a host can tell an unbacked claim from a missing marker, and both 1 and 3 remain findings that mark the message checked. There is deliberately no nudge cap: each failing turn is corrected again, bounded only by a per-message dedupe and Claude Code's own limit on consecutive Stop continuations.
