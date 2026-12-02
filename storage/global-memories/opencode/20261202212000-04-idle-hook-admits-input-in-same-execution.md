---
date: 2026-12-02
keywords: ["opencode", "experimental.idle", "session.synthetic", "background"]
trigger-on: ["opencode-plugin-idle-hook", "synthetic-message-injection"]
---

## A v2 `experimental.idle` hook runs before idle and admitted input replaces idling

`ctx.session.hook("experimental.idle", cb)` runs when a session finishes model work with no pending input, just before it goes idle — and its own documentation is the reason to prefer it over the `session.idle` event for any hook that must talk back: "Input admitted by the hook, such as a synthetic message, runs in the same execution instead of the Session going idle." The agent therefore continues without a new turn boundary, and the hook does not re-enter for the same message.

`cb` receives `{ sessionID, background }`. `background` lists work still running, and each entry carries the owning `sessionID` — the idle session itself, or a descendant. A descendant's job (a shell a subagent left running) wakes that descendant, not the parent, so a decision that means "will this session be woken" must compare `entry.sessionID` against the idle `sessionID` rather than test the array for emptiness. The hook runs again when the session's own background work finishes, so a plugin that can admit input needs a per-message guard even though the same message is not nudged twice in one pass.
