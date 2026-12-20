---
date: 2026-12-18
keywords: ["github-actions", "slack", "channels", "workflow", "variables"]
---

## A `vars.<NAME> || 'fallback'` expression silently chooses the fallback when the variable is unset

A workflow input written as `SLACK_CHANNELS: ${{ vars.SLACK_DEPLOYMENTS_CHANNELS || 'alerts' }}` looks self-documenting but gives two routes: the repository (or organisation) variable when set, and the literal fallback when it is not — and the workflow file alone cannot tell you which one runs. Check the repo variables with `gh api repos/<owner>/<repo>/actions/variables` before concluding; organisation-level variables need `admin:org`, which the session token usually lacks, so an unset repo variable does not prove the fallback applies. A staging workflow whose fallback drifts from its production sibling (one `alerts`, the other `deployments`) routes deploy notifications to the wrong channel until someone sets the variable, and a variable-name drift (`_CHANNEL` vs `_CHANNELS`) breaks the override silently even when the variable is set. Keep the fallback identical across staging and production, and keep the variable name identical across every repo in an organisation so one credential applies everywhere.
