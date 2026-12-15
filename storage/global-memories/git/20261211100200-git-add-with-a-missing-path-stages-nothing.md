---
date: 2026-12-11
keywords: ["git", "add", "pathspec", "commit"]
aliases: ["pathspec did not match any files", "git add fails whole command", "silent partial commit"]
---

## `git add -- <paths>` fails entirely when one path does not exist

`git add -A file1 file2 missing.txt` exits non-zero with `fatal: pathspec 'missing.txt' did not match
any files` and stages **nothing** — it is not best-effort. A batch script that runs
`git add -A composer.json composer.lock dev-tools.sh .dev-tools-manifest` therefore silently commits
only what was already staged (the `git rm` deletions), producing a commit that looks complete.

The trap is compounded by `git commit` afterwards succeeding: if anything is staged, the commit goes
through and the missing pieces are simply absent from it. This shipped 17 pull requests whose
`composer.json` bump and manifest were left in the working tree.

Two habits prevent it: build the path list from files that exist (`for f in …; do [ -e "$f" ] && paths+=("$f"); done`),
and verify the result (`git show --stat HEAD` must list every file the intent required).
