---
date: 2026-12-11
keywords: ["git", "fetch", "remote-tracking", "refspec", "fetch-head"]
aliases: ["git fetch bare branch name does not update origin ref", "stale remote-tracking ref"]
---

## A fetch given bare refnames fills FETCH_HEAD, not the tracking refs

`git fetch origin <default> <branch>` with bare names does not update `refs/remotes/origin/<default>` or `refs/remotes/origin/<branch>` on every git version — it can leave only FETCH_HEAD behind, so a later `git log origin/<default>..origin/<branch>` reads stale refs and can call a rewritten published branch clean. Fetch with explicit destinations instead: `git fetch origin "+refs/heads/<default>:refs/remotes/origin/<default>" "+refs/heads/<branch>:refs/remotes/origin/<branch>"`. The leading `+` is required whenever the branch may have been rewritten (a published squash is non-fast-forward), otherwise the tracking-ref update is rejected and the ref stays stale. Guard the whole path: a failed fetch or an unreadable ref must mean "cannot verify", never "no offenders".
