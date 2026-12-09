---
date: 2026-12-09
keywords:
  ["review-implementation", "skill-budget", "progressive-disclosure", "slices"]
aliases: ["review skill split", "check index", "trigger slices"]
see: ["learnings/20261204132459-prose-shell-recipe-absorbs-review-rounds.md"]
---

## A review skill's checks live in per-surface slices, and the body carries the procedure

The `review-implementation` skill had grown to 1,588 lines / ~38,700 words in 57 commits, because
`improve-reviewing` appends one check per external review finding and its final pass forbids deleting a
property — a loop with no ceiling. It is now 487 lines: the numbered procedure, a check index and the
report template stay in `SKILL.md`, and 185 checks live in `references/`, one file per surface (tests,
shell, docs, concurrency, storage, io, config, ui, architecture, packaging, plus php/laravel/kubernetes/
make). A review opens `generic-checks.md` always and the other slices whose trigger the diff meets.

The index is a reading order, not a filter: the report names which files were read, so a skipped slice
cannot read as clean. The 500-line body ceiling that `create-skill` states is enforced by a test, which
is what stops the regression the split exists to fix. `improve-reviewing` now routes a new check to a
slice and is barred from adding a workflow step, so the append target is small and the procedure stays
stable.
