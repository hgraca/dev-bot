---
date: 2026-12-10
keywords: ["github", "ruleset", "required-status-checks", "bypass-actors"]
aliases: ["ruleset blocks direct push", "required check GH006", "bypass actor admin 5"]
trigger-on: ["github-ruleset-required-checks"]
---

## A ruleset's `required_status_checks` also blocks direct pushes — add bypass actors

A branch ruleset with `required_status_checks` does not only gate pull-request merges: a direct push to the branch is rejected (`GH006: Required status check "…" is failing`) unless the pusher is a bypass actor, because the pushed commit has no passing checks yet. To require checks on PRs while keeping automated direct pushes working, add `required_status_checks` without a `pull_request` rule, and list `bypass_actors` with `bypass_mode: "always"`: the automation's GitHub App as `{"actor_type":"Integration","actor_id":<app id>}` (app id from `GET /orgs/{org}/installations`), plus `{"actor_type":"RepositoryRole","actor_id":5}` for admin and optionally `{"actor_type":"OrganizationAdmin"}` (no id). The built-in GitHub Actions integration cannot be a bypass actor — the API rejects it (`must be part of the ruleset source or owner organization`) — so a `GITHUB_TOKEN` push to the protected branch cannot bypass; make the automation push with a named GitHub App and bypass that app. Verify per repo with `GET /repos/{owner}/{repo}/rules/branches/{branch}` and by confirming a real automated push lands after activation.
