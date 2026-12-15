---
date: 2026-12-14
keywords: ["github-actions", "dependabot", "required-status-check", "secrets"]
aliases: ["if github.actor dependabot skips build", "dependabot PR build skipped", "dependabot secret node auth token"]
trigger-on: ["github-actions-dependabot-pr-ci"]
---

## A job-level `if: github.actor != 'dependabot[bot]'` silently disables the merge gate

A workflow that guards its build or test job with `if: ${{ github.actor != 'dependabot[bot]' }}` reports the required check as **skipped** on every Dependabot PR — and a skipped job counts as success. The gate therefore never runs on exactly the pull requests with the highest dependency risk: in one incident a wave of Dependabot majors merged into `main` with the build skipped every time, leaving the branch broken (stub `@types` package, ESM-only major, formatting-major lint failure).

Why the guard exists: Dependabot-triggered runs do not receive ordinary Actions secrets, so a private-registry token (`NODE_AUTH_TOKEN`) is unavailable and `npm`/`yarn install` fails. The fix is not the guard — it is to add the token as a **Dependabot secret** (repository or organisation level) and remove the job-level `if:`. Where a later step needs a secret that is not available to Dependabot runs (e.g. a coverage upload with `fail_ci_if_error: true`), scope **only that step** with the actor check, leaving build, tests and lint running.

Check for this pattern when a required check has never reported on a Dependabot PR: `gh run list` shows the whole workflow as `skipped`, not failing.
