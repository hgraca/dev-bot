---
date: 2026-12-02
keywords: ["git", "standing-branch", "rebase", "force-push", "lease"]
aliases: ["local branch behind remote", "force push dropped commits", "stale ref before rebase"]
---

## A standing branch's local ref can lag its remote — reset it before you rebase

On a branch that several sessions append to (a standing memory or reviewer pull request), the local ref is not the branch: it can sit many commits behind `origin/<branch>` while the remote carries other sessions' work. Rebasing from the stale local ref produces a rewritten branch that lacks those commits, and the force-push then deletes them — the lease passes, because the lease only guards against the remote moving under you, not against you basing the rewrite on an old snapshot. Observed at seven commits.

So before any rebase of a shared branch: `git fetch origin "<branch>"`, `git reset --hard "origin/<branch>"`, and confirm `git rev-list --left-right --count "origin/<branch>"...HEAD` prints `0 0`. Two supporting habits from the same run: derive a lease with `git rev-parse "origin/<branch>"` rather than a typed SHA (a mistyped `--expect` is refused, which is the tool working, not a failure to work around), and re-read the default branch immediately before pushing — a repository merging under you makes the branch read as behind, and the diff then shows main's newer work as deletions.

See also `learnings/20261102205200-autosquash-diff-hash-check-base-moved.md` for why the diff-hash squash check is invalid once the base has moved.
