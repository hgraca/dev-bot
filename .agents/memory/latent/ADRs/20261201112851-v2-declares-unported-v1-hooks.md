---
date: 2026-12-01
keywords:
  [
    "opencode-v2",
    "hooks",
    "auto-recover",
    "watchdog",
    "harness-parity",
    "audit",
  ]
aliases:
  ["v2 plugin hooks", "auto-recover is missing on v2", "silent-stall watchdog"]
---

## A V1 plugin hook with no v2 implementation is declared, not emulated

An opencode-v2 host runs no V1 plugin factories. A module that expresses a hook
as `"plugin": "{module}/hooks/opencode/on-*.ts"` therefore loses that behaviour
on v2 unless something replaces it, and three hooks are declared that way:
`agent-communication-idle`, `auto-recover` and `watchdog-silent-stall`.

**Decided: `auto-recover` and `watchdog-silent-stall` are explicitly NOT
implemented on opencode-v2.** This is a settled state, not a port waiting on a
trigger. A v2 host runs no V1 plugin factories, and neither hook gets a v2
equivalent; the operator runs opencode-v2 and reports no practical loss from
either (no missed recovery, no stalled session it wanted nudged). The adapter
declares the difference per hook rather than emulating anything: `v2CoveredBy` in
a module's `hooks.json` names the v2 package that carries a behaviour
(`agent-communication-idle` runs as `.opencode/plugins/agent-communication-idle`,
logged at info as relocated), and a hook without that key is **warned about by
name**, because its behaviour is inactive here. The warning is an inventory
line, not a defect: an audit that sees it cites this decision and records
"verified, no change" — it must not raise a FAIL or re-derive the gap as an
unknown.

**Consequences on opencode-v2.** A transient provider error is not retried by
`auto-recover`, so the session ends where the v1 path would have resumed it, and
`watchdog-silent-stall` does not nudge a session that stops producing output. The
claudecode and v1-opencode paths are unaffected. Nothing else degrades: the
hooks' _manifests_ still load, and the modules that own them stay installed.

**Why not port them now.** The interception surface exists — the v2 adapter
already dispatches `session.error` and `session.idle` to manifest hooks, and
`agent-communication-herdr` proves a module's own logic can be wrapped against
the v2 client — so this is deferred work, not an impossibility. A port needs a
client wrapper (`lib.ts` in the herdr shape), the module's existing
`checkAndAcquire`/watchdog state machine reused unchanged, and tests for both the
decision and the registration; the v1 plugins are 61 and 194 lines. That is its
own change, not a configuration fix, and it is not a prerequisite for anything
currently shipping.

**Revisit only on evidence**, not on a milestone: an operator reporting a v2
session that died on a transient provider error and would have continued, or one
that stalled with no nudge wanted. Absent that, the absence stands — porting a
recovery loop that re-prompts sessions carries its own risk (double-fire, loops),
and the v1 state machine's lock and backoff exist for exactly that reason.
