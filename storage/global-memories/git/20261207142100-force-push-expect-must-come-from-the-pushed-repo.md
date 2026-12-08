---
date: 2026-12-07
keywords: ["git", "force-with-lease", "git-force-push", "expect"]
aliases: ["empty expect stale info", "ls-remote run from the wrong repo"]
trigger-on: ["git-force-push", "force-with-lease"]
---

## The `--expect` lease value must be read from the repository being pushed

`devbot tool git-force-push --expect <sha>` runs `--force-with-lease=<branch>:<sha>`, where an
empty expectation means "this ref must not exist" — so an already-pushed branch is rejected
`! [rejected] … (stale info)` and the tool reports it as a bare git failure with nothing naming the
cause. The trap is reading the value from the wrong directory: `git ls-remote origin …` run in a
polyrepo root (which has no such remote) exits non-zero, `cut -f1` yields an empty string, and the
push dies for a reason unrelated to the branch. Always run the `ls-remote`/`rev-parse` with
`-C <repo>` and confirm the captured value is a full object id before calling the tool.
