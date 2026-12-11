---
date: 2026-12-09
keywords: ["devbot", "agent-communication", "waiting-for-subagent", "marker-validation"]
aliases: ["marker rejected twice", "delegation claims nothing"]
---

## `[WAITING_FOR_SUBAGENT]` cannot co-occur with the subagent call it describes, so the idle validator rejects it

The marker requires a `subagent` call in the same message, but the call returns before the marker can be
written: the marker always lands in the following message, which therefore "delegated nothing". The idle
validator rejects it with _"[WAITING_FOR_SUBAGENT] claims a delegation, but this message delegated
nothing — call the subagent first, then end the turn on the marker"_, and re-sending a `subagent`
follow-up that changes nothing does not satisfy it either.

When this happens on a real wait, stop asserting the marker rather than looping on it: state plainly
that the child is running, end the turn on `[BLOCKED]` naming it, and let the child's completion
notification resume the work. The delegation still returns; only the wait marker is unusable in that
position, so the turn reports that it is ending with the work unfinished rather than paused.
