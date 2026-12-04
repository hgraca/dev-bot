---
date: 2026-11-26
keywords: ["devbot", "up", "lock", "concurrent-start", "flock"]
see: ["ADRs/20261125210000-devbot-start-stamp-gates-the-up-skip.md"]
---

## The devbot up sequence is serialised on one install-level lock

The start stamp is a completion record, not an in-flight marker: `main()` clears it before the first step and writes it last, so a start that overlaps another sees no stamp and would run a second sequence. Two bare starts seconds apart did exactly that — the second stopped and re-rendered the shared datasources gateway while six sessions were live. `bin/up.sh` now holds an install-level `flock` (`storage/run/up.lock`, fd 200) for the whole sequence; the bare start's slow path calls `--if-needed`, which waits for the lock, re-probes — on both the acquired and the fallen-through branch — and skips when the in-flight start completed. The `--is-up` probe stays lock-free and fast (it only asserts this project's recorded state), while an explicit `devbot up` / `make up` still runs its sequence, now serialised. `_run_service_scripts` runs module scripts with fds 200 and 201 closed, so a detached child (graphify's `nohup find`) cannot inherit and pin either lock. The wait is bounded (`DEVBOT_UP_LOCK_WAIT`, default 600s) and falls through unlocked with a warning naming the cap rather than blocking a boot.

`bin/down.sh` takes the same lock on fd 201 (200 carries the session registry), so a manual `down` waits for an in-flight start instead of mutating the stack under it: 30s (`DEVBOT_DOWN_UP_LOCK_WAIT`), then it refuses. The order is fixed — **up lock, then registry** — because `bin/up.sh` spawns module `up.sh` scripts while holding the up lock and `datasources/up-shared.sh` (with its project-phase `up.sh`) takes the registry lock from there; taking them the other way in `down` would let each process wait on the lock the other holds. The last-session teardown already holds the registry lock and therefore takes the up lock **without waiting**, leaving the containers to a start it cannot serialise against; a refused teardown's containers are reclaimed by the next start or explicit `down`.
