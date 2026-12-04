---
date: 2026-12-04
keywords: ["devbot", "git-commit", "gitignore"]
aliases: ["git add ignored but tracked", "memory vault commit", "commit_memory worktree"]
---

## The git-commit tool refuses a path git excludes, even when that file is tracked

`devbot tool git-commit` runs `git add` on the paths it is given, and `git add` fails on a path matched by an ignore rule even when the file carries a committed history — `.agents/memory/**` in a repo that both commits its vault (`commit_memory: true`) and lists it in `.git/info/exclude` is the common case. The tool reports `ERROR: git add failed: The following paths are ignored by one of your .gitignore files: .agents/memory` and aborts the whole commit, so a batch of unrelated changes dies with it. Workaround: stage the file explicitly — `git add <file>` prints the same warning yet does stage it — confirm with `git diff --cached --name-only` that nothing else rode along, then commit by pathspec with `git commit -F <message-file> -- <file>`. The pathspec is what keeps a shared index's foreign staged entries out, so the isolation the tool exists to provide is preserved.
