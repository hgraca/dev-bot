---
date: 2026-11-29
keywords: ["shell", "makefile", "lint", "typecheck", "gate"]
aliases: ["make lint stops at typecheck", "prettier never ran locally", "chained check aborts early", "linters did not run"]
---

## A lint target that aborts on a missing tool reports "failed" for a check that never ran

When `lint` carries another target as a prerequisite (`lint: typecheck`) and that prerequisite exits non-zero because a tool is not installed — `typescript` missing, so `typecheck` prints "run npm install" and errors — make stops **before the recipe starts**, so every linter in the recipe (shellcheck, prettier, py_compile) never runs, while the same target in CI, where the tools are installed, runs them all. The failure message names the missing tool, which reads as an environment nuisance rather than as "no linting happened", and the checks that would have caught the defect — a hand-written markdown table that prettier wants realigned — stay silent locally and fail on the remote. Treat a prerequisite failure as zero checks run, not as a partial pass: run the checks that cover the changed files directly (`prettier --check` on the edited markdown, `shellcheck` on the edited script) instead of reporting the gate as green, and prefer a target whose checks all run and aggregate their failures to one that stops at the first unavailable tool.
