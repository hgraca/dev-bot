---
date: 2026-11-18
keywords: ["devbot", "gitignore", "git pull", "devbot init"]
aliases: ["local changes would be overwritten by merge", "pull blocked"]
---

## devbot init's uncommitted `.gitignore` edit blocks `git pull` once the same rules are merged upstream

`devbot init` appends its `DEVBOT - graphify` and `DEVBOT - module memory` blocks to the tracked `.gitignore` and leaves the edit uncommitted (unlike its other rules, which go to `.git/info/exclude`). After a PR committing those blocks (plus the AI-tooling ignores) is merged, `git pull` in the main checkout aborts with `Your local changes to the following files would be overwritten by merge: .gitignore`. Before discarding, prove nothing is lost: for each added line of `git diff .gitignore`, check `git show origin/main:.gitignore | grep -qxF -- "$line"`. When every line is present, `git checkout .gitignore && git pull` is safe. Keep `graphify-out/` in `.gitignore` itself, never only in the exclude file: the codebase-index watcher reads only `.gitignore`, and without the rule it watches ~80K graphify AST cache files.
