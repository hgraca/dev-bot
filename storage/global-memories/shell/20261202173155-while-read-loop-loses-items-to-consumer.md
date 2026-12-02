---
date: 2026-12-02
keywords: ["shell", "while-read-loop", "stdin", "makefile", "test-gate"]
aliases: ["test loop skips files", "loop stops early", "process substitution drained"]
---

## A `while read` loop loses every remaining item when its body runs a stdin-consuming command

A `while IFS= read -r f; do …; done <(list)` loop gives its body the list itself as stdin, so a command inside the body that reads stdin to EOF silently swallows the rest of the list — the loop then ends early and reports success. In dev-bot a python test runner spawned a stdio MCP server (`serve.mcp.sh` → `docker run -i`), which consumed the process-substitution stream after the 24th of 41 files, so `make test` was green while every `src/_shared/**` and `src/harnesses/**` test never ran. Redirect each body invocation's stdin (`… </dev/null`, as the bats runner already did) **and** assert the loop's reach: count iterations against `find … | wc -l` and fail on any mismatch, because `$(…)` inside the body cannot be trusted to have run at all. A gate whose coverage is unverified is worse than no gate.
