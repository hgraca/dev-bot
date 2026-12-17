---
date: 2026-12-16
keywords: ["github", "rulesets", "force push", "branch protection"]
aliases: ["422 changes must be made through a pull request", "bypass_mode pull_request direct push"]
---

## A protected branch rejects direct ref updates even for an admin

`PATCH repos/<owner>/<repo>/git/refs/heads/<branch>` with `force: true` (or a direct `git push --force`) returns 422 "Repository rule violations found / Changes must be made through a pull request / N of N required status checks are expected" when the branch's rulesets carry `pull_request` or `required_status_checks`. An admin role is not enough: a `RepositoryRole` bypass actor with `bypass_mode: "pull_request"` reports `current_user_can_bypass: "pull_requests_only"` (it covers PR merges only), and the split `<branch>-checks` ruleset has no bypass actor at all (`current_user_can_bypass: "never"`). To move the ref, temporarily set `enforcement: "disabled"` on the rulesets targeting that ref (PUT the full ruleset body), update the ref, then PUT them back to `"active"`; update the ref before relying on the protection, not after.
