---
date: 2026-12-01
keywords: ["git-commit", "devbot-tool", "deletion", "pathspec"]
aliases: ["git-commit fails on a removed file", "committing a file deletion"]
---

# `devbot tool git-commit` cannot commit a pure deletion

The tool stages each path it is given with `git add <path>`, so a file that no longer exists makes it
fail before committing:

```
ERROR: git add failed: fatal: pathspec '.github/CODEOWNERS' did not match any files
```

Removing the file first (`git rm .github/CODEOWNERS`) does not help — the path is still gone from the
worktree, so the same `git add` fails. There is no `--deleted` flag; `--whole-rename` only covers the
old side of a staged move.

The workaround is a plain `git commit` in the isolated worktree (never in a shared main checkout,
where the pathspec discipline exists to protect other agents' staged work). Removing `core`'s
CODEOWNERS needed exactly this.
