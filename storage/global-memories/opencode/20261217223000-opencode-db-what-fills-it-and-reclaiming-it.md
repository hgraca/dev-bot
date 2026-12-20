---
date: 2026-12-17
keywords: ["opencode", "sqlite", "vacuum", "prune", "diagnostics"]
aliases: ["opencode.db 12 GB", "shrink opencode database", "opencode db bloat"]
trigger-on: ["opencode-database"]
---

## What fills opencode.db, and how to reclaim it

Measured on a real 12.0 GB database: `event` 4.0 GB (all rows keyed to legacy v1 `session` ids — v2 sessions live in `session_v2` and produce none), v1 `part` 3.7 GB, v2 `session_part` 0.62 GB + `session_message` 0.33 GB, and 2.4 GB of freelist pages already deleted but never returned to the OS. The v1 store is frozen once a database is migrated to v2, so its `part` rows are the bulk. Delete aged sessions (both stores — `session_v2` cascades `session_message`/`session_part`), delete their `event_sequence` rows so `event` cascades, then **VACUUM** — without it the file stays 12 GB even after the deletes because the freelist is not returned; a 30-day prune + VACUUM took 12.0 GB → 1.39 GB. Every write/edit part also carries a workspace-wide LSP diagnostics map: stripping that alone reclaimed 5.8 GB (5190 rows) in that database before the age prune and does not need VACUUM to be repeated twice if done in the same pass. VACUUM needs an exclusive lock, so a running opencode process makes it fail with "database is locked" — rows go, space is not reclaimed: stop all opencode processes first or plan to re-run the VACUUM. `dbstat` sizing (`SELECT name, SUM(pgsize)/1e6 MB FROM dbstat GROUP BY name ORDER BY MB DESC`) is exact but takes minutes on a 12 GB file.
