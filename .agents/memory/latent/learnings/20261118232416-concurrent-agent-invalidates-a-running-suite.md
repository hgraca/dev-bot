---
date: 2026-11-18
keywords: ["devbot", "worktree", "concurrent-session", "make-test", "git-add-N"]
---

# Another agent editing the main checkout invalidates a running test suite

## The trap

Several agents can share the dev-bot repository: a session running in the main
checkout while another works in a linked worktree — and that other session may
still be rewriting files in the **main** checkout (its own edit-then-revert
cycle, or a `git restore` of its in-flight work). A `make test` started before
that rewrite reads files that no longer exist and reports failures that have
nothing to do with the change under test.

Observed on 2026-11-18: a full suite reported six failures across
`datasources_init_tests`, `datasources_reload_tests`, `opencode reset_tests` and
one wall-clock assertion. A set of files (including `src/_shared/functions.sh`)
was rewritten at 21:56:26, mid-run. The proof that it was not a regression: the
log reported `D9: reset prunes a disabled datasources key whose manifest is
already gone`, while the file on disk only ever contained `D9: reset prunes a
disabled dynamic module's key when its manifest is gone` — the title existed
only in the other session's transient edit.

A concurrent `git restore`/`reset` also drops an intent-to-add: `git add -N
<new-test>.bats` is silently lost, and `bin/tests/ci_slices_tests.bats`
(`test-bats falls back to the whole tree…`) then fails with 231 vs 232 because
`git ls-files` no longer sees the file while `find` does. That second failure
looks like a real count mismatch and is pure collateral.

## Telling it apart from a regression

- A failing test title that cannot be found in the current file
- File mtimes inside the run window (`find <paths> -newermt '-15 minutes'`)
- The same files pass when re-run alone after the tree settles

## What to do

- Isolate the task in a linked worktree and run the suite there — the main
  checkout stays stable for whoever else is working in it.
- Run it with `env -u DEV_BOT_ROOT`: an inherited `DEV_BOT_ROOT` in an agent
  shell points at the main checkout and makes worktree runs exercise the wrong
  tree (see `learnings/20261009084427-worktree-tests-need-devbot-root-unset.md`).
- When the tree changes mid-run, discard the result and re-run; do not chase
  the failures.
- Re-check `git add -N` after any concurrent reset, and treat an
  `AssertionError: expected 231` count failure as a staging check, not a bug.
