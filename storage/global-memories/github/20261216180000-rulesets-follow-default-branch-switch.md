---
date: 2026-12-16
keywords: ["github", "rulesets", "~DEFAULT_BRANCH", "default branch"]
aliases: ["default branch ruleset moves", "switching default branch unprotects old branch"]
---

## Rulesets targeting `~DEFAULT_BRANCH` move with the default branch

A branch ruleset whose `conditions.ref_name.include` is `["~DEFAULT_BRANCH"]` resolves against the repository's current default branch, not the branch that was default when the ruleset was created. Changing `default_branch` via `PATCH repos/<owner>/<repo>` therefore silently moves that protection (including required status checks, PR review, and Copilot review rulesets) onto the new default branch and leaves the previous default completely unprotected. Rulesets targeting an explicit ref (`refs/heads/<name>`) stay where they are, so before switching the default branch make sure the old default is covered by an explicit ruleset and remove any explicit ruleset for the new default that the `~DEFAULT_BRANCH` rulesets now duplicate.
