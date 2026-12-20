---
date: 2026-12-20
keywords: ["postgres", "advisory-lock", "session", "connection-pool", "shell"]
aliases: ["pg_advisory_lock session scope", "try-advisory-lock pool client"]
---

## PostgreSQL advisory locks belong to the connection, not the transaction

`pg_advisory_lock`/`pg_try_advisory_lock` are session-scoped: acquiring the lock on one pooled client and then running the guarded queries through `pool.query()` (which may check out a different connection) serialises nothing. Either run the guarded statements on the same client that took the lock, or use `pg_advisory_xact_lock` inside one transaction on that client. `pg_try_advisory_lock` returns `false` instead of waiting, so callers must treat an unacquired lock as busy/fail-closed rather than running unlocked.

Across a database shell script and a long-running service, a persistent client session can hold the same named lock for the whole shell section: start a background `psql` with a FIFO on stdin, send `SELECT pg_advisory_lock(hashtext('<name>')::bigint); \echo ACQUIRED`, wait for the marker, then send unlock and close stdin to release. Take the lock on a session base that is also accessible from every caller (a global name, not per-row), and never try to re-acquire the same lock from a second `psql` invocation while the first session still holds it.
