---
date: 2026-11-29
keywords: ["ci", "required check", "no-fixup", "red main"]
aliases: ["branch inherits red check", "missing CI run", "test gate failure"]
---

# A red required check may come from a main commit that never ran CI

`origin/main` sat at `2dae39d0 feat(agents): simplify subagents permissions` with two failing tests in `src/_shared/tests/shell-strategy_tests.bats`, and `gh run list --repo GET-E/dev-bot --commit 2dae39d0` returned **nothing**: the commit landed without a CI run, so it was the first commit to reach a branch and immediately turn every PR's required `test` check red. `gh pr checks` cannot tell that apart from a failure the branch caused.

When a PR's required check fails in code the diff never touches, before debugging the branch: `gh run list --commit <base-sha>` (empty means no run at all), then run the failing test file locally against the base. Also note `test` in `.github/workflows/ci.yml` is `needs: [test-slice, no-fixup]`, so a branch carrying `fixup!` commits can only ever show `test` red until the squash is published — that red is expected, and `no-fixup` is the check to read.
