---
date: 2026-11-26
keywords: ["lock", "_devbot_lock_wait", "flock", "error-reporting", "devbot"]
aliases: ["lock helper false cause", "one return code two causes"]
---

# A shared helper with one failure code makes every caller's message lie

`_devbot_lock_wait` returned 1 for two unrelated outcomes — "the wait expired" and "the lock file could never be opened" — and printed the caller's message only on the timeout path. Reporting the unopenable case by reusing that message made 16 of its 20 call sites state a cause that did not happen: `bin/update.sh` printed "another devbot update is in progress" and skipped the update when the real problem was a `storage/run` it could not create, and every `_devbot_lock_wait … "… lock held >Ns"` caller would point the operator at a holder that never existed.

## The rule

The helper owns the diagnosis, the caller owns the context. A branch whose failure has a different cause emits its own message — the caller's `msg` is written for the branch the caller understands and must not be reused for the other. Keep one return code when callers only ever ask "did I get it" (`if ! …; then proceed`), and emit the accurate line at the failure point.

## Why it survived review once

The conflation predated the follow-up, and the timeout wording looks fine at the definition site — the defect is only visible at a call site that passes a message. Grep the call sites, not the helper: if a message asserts a state (`held by another process`), check which of the helper's exits can produce it.
