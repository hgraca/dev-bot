---
date: 2026-12-17
keywords: ["opencode", "session-id", "subagent", "injectSessionId", "root-session"]
---

# A subagent's DEV_BOT_SESSION_ID is the child session id, not the root

In opencode the harness adapter injects `DEV_BOT_SESSION_ID` from the calling session (`shell.env` in v1, the `export` prefix `stampShellCall` adds in `tool.execute.before` in v2). A delegated agent runs in its own child session, so its `DEV_BOT_SESSION_ID` is the child id, while a primary session's wrap-up runs with the root id. Anything that attributes artefacts to "the session" — e.g. the throwaway-container label `com.devbot.root_session` swept by `devbot:reconcile-work` — must resolve the chain up `parentID` to the session with no parent.

`resolveRootSession` in both `src/harnesses/opencode/on-hooks-utils.ts` and `src/harnesses/opencode-v2/on-hooks-utils.ts` walks `parentID` (via `client.session.get({path:{id}})` in v1, `ctx.session.get({sessionID: id})` in v2) and exposes `DEV_BOT_ROOT_SESSION_ID`. Two rules it must keep:

- only a chain that ends at a session with no parent yields a root; a failed or null lookup, a cycle, or the depth bound returns the original caller id (never a half-walked parent), and
- a fallback result is not cached, so a transient lookup failure does not pin a child to its own id for the rest of the session.

Claudecode needs no chain walk: its `DEV_BOT_SESSION_ID` is written once at `SessionStart` and a subagent's Bash inherits the same preamble, so the session id is already the root.
