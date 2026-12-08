---
date: 2026-12-07
keywords: ["shell", "makefile", "pipeline", "exit-status", "jq"]
aliases: ["jq | sed hides failure", "guard fails open", "pipefail in make"]
---

## A `cmd | sed` pipeline in a Makefile recipe reports `sed`'s status, so a failing `jq` fails open

`cur=$(helm list -o json | jq … | sed …)` succeeds whenever `sed` succeeds — that is, whenever jq prints nothing. A guard built on that reads "no release" for "the lookup broke" and waves the dangerous path through. Two ways out: run each stage in its own assignment (`out=$(cmd) || die; val=$(jq … <<<"$out") || die;`) so the failing stage's status is the one tested, or set `SHELL := /bin/bash` and start the recipe with `set -o pipefail`. Prefer the separate assignments: the failure is named where it happens. Test the guard behaviourally with stub binaries on `PATH` (a stub `helm` that exits 1, one that prints `[]`, one that prints malformed JSON) rather than grepping the recipe.
