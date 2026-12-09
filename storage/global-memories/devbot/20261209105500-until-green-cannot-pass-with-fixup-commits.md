---
date: 2026-12-09
keywords: ["devbot", "gh-pr-watch", "fixup-commits", "copilot-review"]
aliases: ["No fixup! commits fails", "gh-pr-watch --no-request"]
trigger-on: ["gh-pr-watch-until-green", "pr-fixup-squash"]
---

## `--until green` cannot pass while `fixup!` commits are on the branch

In a repository whose gate includes the `No fixup! commits` check, `devbot tool gh-pr-watch --until green` reports failure for the whole range the fixups are present — that check is _supposed_ to fail until the branch is squashed, so "green" is unreachable and the watch looks like the change is broken. Watch with `--no-request` while reviewing (it reports state, review decision and the non-fixup checks), squash with `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/<default>`, force-push with `--expect <pre-squash sha>`, and only then run `--until green`. Treat a single red `No fixup! commits` on an otherwise green PR as the signal to squash, never as a defect to fix.
