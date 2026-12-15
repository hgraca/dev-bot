---
date: 2026-12-12
keywords: ["make", "shell", "command-line", "expansion", "injection"]
aliases: ["make $(shell) injection", "command-line variable auto-export"]
trigger-on: ["make-command-line-variable", "make-shell-injection"]
---

## A command-line make variable is re-expanded when exported or used

A variable set as `make VAR=...` is recursively expanded and auto-exported, and a makefile's `VAR := ...` is ignored unless prefixed with `override`; the recursive value is expanded when Make builds a child environment (recipes and `$(shell)`), so an embedded `$(shell ...)` runs even when the value is only meant to be validated. `$(value VAR)` inside a `$(shell ...)` argument returns the raw text without rescanning, while expanding a simple variable that holds raw text (`$(VAR)` in a recipe) rescans and executes it. Validate with `override VAR := $(value VAR)` followed by `export VAR`, and read the raw value with `$(value VAR)` (not `$(VAR)`) wherever it is interpolated into a shell command; a value carrying `$` or a single quote is then rejected as data, not executed. The same trap applies to `%%`/`%` suffix stripping: `${VAR%%/realms/*}` strips at the first occurrence, so strip the exact final segment (`${VAR%/realms/${LAST}}`) when a path may contain the delimiter earlier.
