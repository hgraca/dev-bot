---
date: 2026-11-23
keywords: ["git", "rebase", "fixup", "GIT_EDITOR", "vi"]
aliases: ["rebase --continue hangs", "commit -e", "rebase todo # separator"]
trigger-on: ["git-fixup-commit", "git-rebase-continue"]
---

## `git rebase --continue` after a fixup conflict opens an editor and hangs in a non-tty session

Resolving a `fixup!` conflict means `git rebase --continue`, and for a fixup entry git runs `git commit --amend … -e`: it opens the message editor. `GIT_SEQUENCE_EDITOR=:` (or `GIT_SEQUENCE_EDITOR=true`) does **not** cover it — that only replaces the todo editor — so with no `GIT_EDITOR` set the continue launches `vi` and blocks forever in an agent session with no tty (observed hanging until killed, both for the main session and a parallel one on the same machine). Always continue with `GIT_EDITOR=true git rebase --continue`. Two related details: the generated todo line is `pick <sha> # <subject>`, so a scripted reword matched by subject must allow the `#` between sha and subject (a pattern of `pick <sha> <subject>` silently matches nothing and the rebase completes with the old message); and a late-authored fixup conflicts exactly as `20260925162100-autosquash-late-fixups-conflict-fold-subset.md` describes, so resolve by keeping the corrected side by hand rather than trusting a side-taking checkout.
