---
date: 2026-11-19
keywords: ["skills", "lock", "rename", "concurrency", "init"]
---

# A shared skills dir is swapped by staging, rename and recovery

Three properties of `_*_install_skills` in `src/agentic/{sentry,signoz}/functions.sh`,
each one found by a separate review round, each cheap to get wrong.

## The lock must span the fetch, with a re-check under it

Locking only the copy lets N parallel `devbot init --all` project workers run N
network fetches and N destructive rewrites, each tearing down what the previous
one just finished. Acquire the lock first, then re-check `--if-missing` under it
so the losers `_skip` instead of fetching. Measured: two concurrent runs went
from 2 fetches to 1.

## A failed lock is not a reason to proceed unlocked

`_devbot_lock_wait … || true` (borrowed from the npm-cache precedent, which must
never block an install forever) is wrong for a directory swap: two unlocked
writers interleave `mv`, and `mv src dst/` onto a surviving `dst` moves _inside_
it — a nested tree that satisfies every "non-empty" check forever. Abort with a
warning and leave the directory untouched instead.

## Staging + rename, old tree parked until the new one lands

`cp … || true` leaves a non-empty partial install that later runs trust. Instead:
copy into `storage/<mod>/.skills.staging.$$`, verify it is non-empty, park the
old tree at `.skills.previous.$$`, rename the new one in, restore on failure.
The two renames are not crash-atomic, so recover under the lock: a leftover
`.skills.previous.*` is restored when the live path is missing and discarded
when it is not.

Tests that pin this: `init.sh warns instead of reporting success when the swap
fails`, `init.sh leaves the installed skills untouched when the lock is
unavailable`, `update.sh keeps the installed skills when the swap fails` (a
counting `mv` stub), `init.sh restores a tree parked by an interrupted swap`.
