---
title: "GitHub"
description: "Create a repository, protect or reset its default branch and settings, open a pull request from a branch or work one locally, and scaffold a GitHub Pages docs site."
commands: ["gh-create-repo", "gh-address-review", "gh-make-review", "gh-create-pr", "gh-review-loop"]
skills: ["gh-create-repo", "gh-configure-repo", "gh-create-pr", "gh-review-loop", "gh-pages"]
tools: ["gh-configure-repo", "gh-pr-open", "gh-pr-watch", "gh-deploy-watch"]
---

Create a repository, open a pull request from a branch, or pull one down and work on it locally —
review its changeset, or address the comments it already has.

## What it does

- **`gh-create-repo`** — creates a repository with a README-only first commit, then protects the default
  branch with a ruleset: a mandatory pull request, with a bypass policy the caller chooses. Merged
  head branches are deleted on merge.
- **`gh-configure-repo`** — protects the default branch of a repository that already exists, or resets
  its settings: the ruleset, the required checks, and the merge settings, dry run first. Carries the
  traps — a free-plan private repository answers 403, and a required check is the job's `name:` that
  must have reported on a pull request once or it blocks every one of them.
- **`gh-create-pr`** — opens a pull request from a branch onto the default branch.
- **`gh-make-review`** — checks out a PR and code-reviews its changeset locally.
- **`gh-address-review`** — reads a PR's review comments and addresses them locally.
- **`gh-review-loop`** — the Copilot adapter for the `dev` module's review loop: requesting, verifying,
  waiting and reading a Copilot review on a pull request, until a round introduces no new findings and
  every required check is green with the pull request mergeable.
- **`gh-pages`** — scaffolds a Jekyll documentation site deployed to GitHub Pages: a project site, or
  the org-level umbrella that indexes every project's docs site.
- **`gh-deploy-watch`** — waits for a GitHub Actions deploy run to appear and finish: a run id or URL, or
  a workflow with a branch or commit, polled until its verdict and printed as one digest. Exit codes
  carry the outcome, so a caller never parses the digest.

`gh-configure-repo` resets a repository that already exists to the same standard: the pull-request and
merge settings, merged-branch cleanup, and **two** default-branch rulesets — `<name>` for the PR rules
(the override applies there) and `<name>-checks` for the required status checks, which carries no
bypass so an override can never merge a red check. Legacy classic protection is kept unless
`--remove-classic-protection` is passed. It is a dry run by default, writes only with `--apply`, and
is idempotent.

`gh-create-repo`, `gh-configure-repo` and `gh-create-pr` are the module's writes to GitHub: creating a
repository and its ruleset, reconfiguring an existing one, and creating a pull request plus the
`git push -u origin <branch>` a never-pushed branch needs. The review commands keep their output
local — no replies, comments or resolutions are posted back — except in the Copilot loop, where
marking each finding resolved is the point.

`gh-pr-open` runs those writes as one call, and its `--type` mode is the finish flow's publisher: a
`review-improvement`, `global-memories` or `proj-memories` call carries the stream's standing title,
its repository — the dev-bot one for the global streams, the checkout's own for project memories —
and, for the memory streams, the standing body. It is told the worktree to publish from (`--cwd`),
appends to the branch's open pull request, refuses a twin or a push remote that is not the pull
request's repository, and reports one it finds after creating. Publishing a session's memories or
reviewer improvements is therefore one deterministic command instead of a push and a `gh pr create`
spelled out in each skill.

## Configuration

Needs the `gh` CLI and `jq`, authenticated on the machine; the module's lifecycle scripts install and
update both. No project configuration is required.

## See also

- [Polyrepo sessions](/polyrepo-sessions) — how this module scopes itself to the owning project
- [Git](/modules/agentic/git) — the commit and history skills these commands lean on
- [Self-improvement](/modules/agentic/self-improvement) — improving what the reviewer catches
