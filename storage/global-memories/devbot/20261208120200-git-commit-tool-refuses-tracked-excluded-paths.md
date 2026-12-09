---
date: 2026-12-08
keywords: ["devbot", "git-commit", "ignored", "worktree", "memory-vault"]
trigger-on: ["memory-vault-commit", "tracked-ignored-file"]
---

## The `git-commit` tool refuses a tracked-but-excluded path as "ignored"

Committing `.agents/memory/active/project.md` — tracked in git, but under a directory listed in
`.git/info/exclude` — failed with `ERROR: git add failed: The following paths are ignored by one of
your .gitignore files: .agents/memory` and exit 1. The path is not ignored (`git check-ignore`
returns nothing; the file is tracked on both `main` and `origin/main`), and the error names the
*directory* rather than the file, so the tool appears to widen the pathspec before adding. The
refusal reads as a genuine safety stop, which is the damage: the next agent concludes it must not
commit. Workaround that keeps the safety property — commit by pathspec instead of staging, which
touches only the named file: `git commit -m … -- <path>`.
