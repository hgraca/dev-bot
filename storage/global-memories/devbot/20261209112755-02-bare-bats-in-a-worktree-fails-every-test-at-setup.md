---
date: 2026-12-09
keywords: ["devbot", "bats", "worktree", "mutation-testing"]
aliases: ["Could not find library bats-support", "every test fails at setup"]
---

## A bare `bats` run in a linked worktree fails every test at setup, which a mutation harness reads as success

`bats` invoked directly needs `bats-support` and `bats-assert` on `BATS_LIB_PATH`; the Makefile sets it
from `npm root -g`. Without it, **every** test fails in `setup()` with `Could not find library
'bats-support'`, so a run reports a wall of `not ok` regardless of the code.

The trap is a verification loop that asserts "the suite went red, therefore my injected defect was
caught": a harness that only counts failures passes on a run where nothing executed at all. Always run
`bats` on the unmutated tree first and require it green, then inject the defect and require **that one
named test** to fail. `bats-run` sets the path itself, so it is the safer default for a real run.
