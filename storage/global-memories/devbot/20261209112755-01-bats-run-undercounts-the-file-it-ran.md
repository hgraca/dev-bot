---
date: 2026-12-09
keywords: ["devbot", "bats-run", "test-count", "verification"]
aliases: ["bats-run reports 10 of 16", "wrong test count"]
---

## `bats-run` reports fewer tests than the suite file holds

`bats-run` prints a summary count that can undercount the file it ran: a 16-test file reported
`10 passed, 0 failed`, and later an 18-test file reported `10 passed`. The count is not a window over
the output — the file's `@test` count disagrees with it — so a suite that stopped enumerating would
still read as passing.

Verify any count that matters with `bats` directly (`BATS_LIB_PATH="$(npm root -g)" bats <file>`), and
treat a suspiciously round or unchanged number as a signal to check rather than a pass. The pass/fail
verdict is reliable; the count is not.
