---
date: 2026-11-29
keywords: ["git", "rulesets", "branch-protection", "private-repo", "403"]
aliases: ["Upgrade to GitHub Pro", "cannot list rulesets", "protect the default branch"]
trigger-on: ["github-branch-protection", "github-rulesets"]
---

## GitHub rulesets and classic branch protection are paid features on a private repository

On a **private** repository owned by a user on the free plan, both `GET /repos/{o}/{r}/rulesets` and `GET
/repos/{o}/{r}/branches/{b}/protection` answer `403 "Upgrade to GitHub Pro or make this repository public
to enable this feature."` — the feature is not merely unavailable, the endpoints refuse. Discovery order
matters: check plan/visibility _before_ attempting to configure protection, or the failure surfaces as a
confusing parse error three layers down. Two ways out: make the repository public (rulesets are free
there), or upgrade the account to Pro/Team. On a private free repo there is **no** server-side gate
available, so a client-side `pre-push` hook is the only compensation and any `--no-verify` bypasses it.
An organisation ruleset is a third case: listing one needs an `admin:org` token, so a session without it
cannot see a check that is required only there.
