---
date: 2026-11-21
keywords: ["git", "worktree", "exclude", "info/exclude", "init"]
---

# `.git/info/exclude` must be resolved through git, not joined by hand

Five init paths built `<project>/.git/info/exclude` literally. In a linked worktree `.git` is a
**file** (a gitdir pointer), so `mkdir -p .git/info` fails with `Not a directory`: four modules
(memory, repomix, graphify, mdctx) printed "initializing failed" for work they had mostly done, and
mdctx's `[[ -d .git ]]` guard skipped the worktree silently.

`git -C <dir> rev-parse --git-path info/exclude` answers the file git actually reads — the shared
common-dir exclude for a worktree, the enclosing repository's for a nested directory (which also
avoids fabricating a `<dir>/.git` that git then treats as a broken repo). It returns a path relative
to the invocation directory (`nested/../.git/info/exclude`), so normalise with
`cd "$(dirname …)" && pwd -P` before using it. Only when git fails (not a repository) fall back to
the literal path.
