---
date: 2026-12-01
keywords: ["devbot", "commit", "pathspec", "worktree"]
trigger-on: ["devbot-tool-commit"]
---

## `devbot tool commit` refuses a directory pathspec

Passing a folder — `devbot tool commit -m "…" -- resources/js/pages/guests` — aborts with
`refusing a whole-tree pathspec: 'resources/js/pages/guests' — name the files`. It stages exactly
the paths it is given so a foreign staged entry cannot ride along, and a directory defeats that
guarantee.

Name the files. `git status --porcelain | awk '{print $2}'` is the quick way to turn the working tree
into the list, which is also a useful check that everything you meant to commit is in it.

The tool also owns the message for a fixup: `--fixup <sha>` writes its own `fixup! …` subject, so
passing `-m` beside it fails with `--fixup writes its own message; drop -m and --message-file`.
