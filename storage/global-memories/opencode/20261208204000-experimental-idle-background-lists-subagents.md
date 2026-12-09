---
date: 2026-12-08
keywords: ["opencode", "experimental.idle", "subagent", "plugin-hook"]
aliases: ["session hook background list", "SessionIdle.background"]
---

## `experimental.idle` reports subagents in its required `background` list

The v2 `session.hook("experimental.idle")` payload carries `background`, a required
`ReadonlyArray<SessionIdleBackground>` whose entries are `{kind, sessionID, ...}`; `kind` is one of
`shell`, `subagent`, `codemode`, `image`, `video`, and a delegation entry adds `childSessionID`,
`agent` and `description` while its `sessionID` is the **spawning** session (a child's own work
appears in the child's list, not the parent's). That makes it the source for "what is still running
for this session": filter by `entry.sessionID === sessionID`, and use `kind` as the discriminator
when one claim should be backed by one kind of work and not another — a running delegation does not
back a shell-wait claim. Read the shapes from `@opencode/plugin/dist/promise/session.d.ts` rather
than inferring them from fixtures, and remember the pass re-runs when background work ends, so a
verdict must be idempotent per message.
