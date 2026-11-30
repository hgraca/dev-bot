---
date: 2026-11-29
keywords: ["git", "pathspec", "git mv", "staged index", "rename"]
aliases: ["git commit -- path leaves the old path staged", "rename detection on the staged index"]
trigger-on: ["git-commit-pathspec", "git-mv-commit"]
---

## Committing a staged rename through a pathspec needs the index, read before staging

`git commit -m <msg> -- <paths>` does not commit the index: it rebuilds a temporary one from the named paths at HEAD, so a `git mv old new` named only by `new` lands as an addition while `old`'s deletion stays staged for ever — and can then ride into whatever commit next names it. Completing the pair correctly has three traps. **(1) Detection.** Read `git diff --cached --name-status -M -z` (tokens `R<score>\0src\0dst\0`; only `R` and `C` carry two paths, `B` is a one-path break) and add the source to the pathspec only when the pair's destination is a path the caller named. **(2) Order.** Read that diff **before** `git add`: after staging, an edited file falls below git's 50% similarity and the pair vanishes, and a foreign staged deletion can pair with a file the caller just added — sweeping another agent's work into the commit. **(3) Path conversion, where it fails silently.** `rev-parse --show-prefix` prints an **empty line** at the repository root, so a combined `.strip()`ed two-line parse collapses to one element and any branch keyed on `len(lines) == 2` never runs — use two separate calls. And `realpath` on the whole path resolves a tracked **symlink** to its target, so the path stops matching git's; resolve the parent directories only and keep the basename. Because the index cannot tell your move from another agent's, make the completion opt-in rather than automatic.
