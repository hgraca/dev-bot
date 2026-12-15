---
date: 2026-12-14
keywords: ["github", "ruleset", "bypass", "mergeStateStatus", "branch-protection"]
aliases: ["no bypass checkbox", "merge without waiting missing", "bypass option absent"]
---

## The merge bypass option is hidden while a non-bypassable rule still blocks

A ruleset bypass actor lets a merge skip that ruleset's requirements, but GitHub renders the
"Merge without waiting for requirements to be met (bypass branch protections)" option only when
bypassing would actually unblock the merge. If any _other_ rule with no bypass actor is still
unmet, the option is absent — which looks exactly like "you lack permission to bypass" even
though the actor is correctly configured. Two observed cases: a required status check that lives
in a bypass-less ruleset and is red, and a branch reported `BEHIND` while
`strict_required_status_checks_policy: true` (the up-to-date requirement is part of the checks
ruleset, so it inherits its missing bypass). Diagnose by clearing the non-bypassable blocker —
`gh pr update-branch` for `BEHIND`, or fixing the red check — then re-read the merge box; do not
start by changing the bypass role, which is usually already right.
