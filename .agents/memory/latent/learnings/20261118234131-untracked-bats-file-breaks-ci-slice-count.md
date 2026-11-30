---
date: 2026-11-18
keywords: ["bats", "ci-slices", "untracked", "test-bats"]
aliases: ["new test file count mismatch", "test-bats expected count"]
---

# A new BATS file must be staged or the CI-slice guard fails the suite

`bin/tests/ci_slices_tests.bats` → **"test-bats falls back to the whole tree when given no list"**
derives its expected count from `git ls-files '*.bats'` and compares it with the count the Makefile's
fallback prints, which walks the tree. A newly written test file that is present on disk but not yet
`git add`ed therefore makes the two counts disagree (231 expected vs 232 actual in this session).

## Why it matters

The failure looks like a real regression in the file-splitting logic and arrives at the very end of a
~10 minute `make test` run, so it invites debugging that logic instead of the index state. `git
status --short` shows an untracked `??` test file, which is the tell.

## What to do

Stage the new test file before running the full suite (`git add <file>.bats`), or re-run just
`bats bin/tests/ci_slices_tests.bats` after staging to confirm. Any other suite failure at the same
time is unrelated to this one and must be read separately.
