---
date: 2026-12-01
keywords: ["opencode-v2", "hooks", "auto-recover", "watchdog", "harness-parity", "audit"]
aliases: ["v2 plugin hooks", "auto-recover is missing on v2", "silent-stall watchdog"]
---

## A V1 plugin hook with no v2 implementation is declared, not emulated

An opencode-v2 host runs no V1 plugin factories. A module that expresses a hook
as `"plugin": "{module}/hooks/opencode/on-*.ts"` therefore loses that behaviour
on v2 unless something replaces it, and three hooks are declared that way:
`agent-communication-idle`, `auto-recover` and `watchdog-silent-stall`.

**Decided:** the adapter does not emulate an unported hook. It reports the
difference per hook — `v2CoveredBy` in the module's `hooks.json` names the v2
package that carries the behaviour (`agent-communication-idle` runs as
`.opencode/plugins/agent-communication-herdr`, logged at info as relocated), and
anything without that key is logged as a **warning naming it**, because its
behaviour is inactive. The absence is a recorded property of this host, not a
finding to re-derive in every audit round: an audit that sees the warning cites
this decision instead of spending a NOTE on a hole it cannot rule out.

**Consequences on opencode-v2.** A transient provider error is not retried by
`auto-recover`, so the session ends where the v1 path would have resumed it, and
`watchdog-silent-stall` does not nudge a session that stops producing output. The
claudecode and v1-opencode paths are unaffected. Nothing else degrades: the
hooks' *manifests* still load, and the modules that own them stay installed.

**Why not port them now.** The interception surface exists — the v2 adapter
already dispatches `session.error` and `session.idle` to manifest hooks, and
`agent-communication-herdr` proves a module's own logic can be wrapped against
the v2 client — so this is deferred work, not an impossibility. A port needs a
client wrapper (`lib.ts` in the herdr shape), the module's existing
`checkAndAcquire`/watchdog state machine reused unchanged, and tests for both the
decision and the registration; the v1 plugins are 61 and 194 lines. That is its
own change, not a configuration fix, and it is not a prerequisite for anything
currently shipping.

**Revisit when** an opencode-v2 session is expected to self-heal — before
opencode-v2 becomes the default harness for users who rely on recovery, or when
the v2 plugin API exposes a first-class interception point that makes the port a
wiring change rather than a wrapper.
