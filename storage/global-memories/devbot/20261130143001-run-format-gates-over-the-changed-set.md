---
date: 2026-11-30
keywords: ["devbot", "format-gates", "pint", "prettier", "commit-protocol"]
trigger-on: ["commit-protocol", "format-check"]
---

## Run the formatter over the diff, never over the files you remember

The commit protocol asks for every `format-*` tool to run over the files the commit changes. Running them over a hand-picked list fails in a way CI catches and you do not: three commits in one session went out with a style failure because the list was composed from memory, or because the file was formatted and then edited again afterwards. Resolve the set mechanically — `git diff --name-only <base>` for tracked files plus `git status --porcelain` for new ones, filtered by extension — and run the tool over exactly that set immediately before committing. A formatter run that happened before the last edit proves nothing about the file as it now stands.
