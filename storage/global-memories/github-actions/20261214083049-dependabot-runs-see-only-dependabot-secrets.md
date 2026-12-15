---
date: 2026-12-14
keywords: ["github-actions", "dependabot", "secrets", "pull-request"]
aliases: ["dependabot secrets missing", "ssh-private-key argument is empty"]
trigger-on: ["github-actions-dependabot-secrets"]
---

## Dependabot-triggered runs see only Dependabot secrets, run the base branch's workflow, and keep their privileges on a re-run

A workflow whose `pull_request`, `push`, `pull_request_review` or `pull_request_review_comment` run is triggered by Dependabot is treated exactly like a run from a fork: the `secrets` context exposes only the **Dependabot** secret store, so every Actions secret resolves to the empty string — which surfaces as `The ssh-private-key argument is empty` or a blank app id rather than as an authentication error. Two consequences are easy to miss. A Dependabot pull request also executes the **base branch's** copy of the workflow, so a fix sitting on the Dependabot branch or on any other branch changes nothing until it reaches the branch the pull request targets. And re-running the failed job does not help: a re-run keeps the original run's privileges and the original merge ref, so it fails identically — the pull request needs a new head commit, which `@dependabot rebase` produces. The remedy is to store the same credential name in the Dependabot store as well; Dependabot secrets are a separate store and are never inherited from an Actions secret, so there is no toggle to "share" one.
