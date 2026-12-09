---
date: 2026-12-08
keywords: ["opencode", "session_v2", "sqlite", "session", "time_busy"]
---

## `session_v2` also holds migrated 1.x rows, so any query over it needs the 2.x version predicate

opencode-v2's `session_v2` table is shared with migrated v1 sessions, so a naive
`select … where parent_id = ?` returns children that are not v2 delegations at all — reading one
shifts every positional pairing after it and records a duration for the wrong run. Filter with the
same predicate the stats adapter uses: `and (version like '2.%' or version like '0.0.0--%')`. The
second arm is a source build, which reports `0.0.0--<timestamp>` and must not be dropped.

Two more traps in the same table. `time_busy` is a **timestamp**, not an accumulated duration — it
holds the last-activity instant (it equals `time_created` on a brand-new row), so `time_busy −
time_created` is always ~0. Duration is `time_idle − time_created`, with `time_idle` NULL while the
session has not gone quiet. And `agent` is not normalised: the same reviewer appears as both
`reviewer` and `devteam/reviewer`, so fold a leading `devteam/` before grouping or comparing.
