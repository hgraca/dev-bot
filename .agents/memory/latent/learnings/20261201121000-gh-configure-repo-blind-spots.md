---
date: 2026-12-01
keywords: ["gh-configure-repo", "ruleset", "code-owner", "branch-protection"]
aliases: ["reset-other-rulesets misses disabled rulesets", "code-owner review dropped by the ruleset"]
---

# gh-configure-repo has two blind spots around what a ruleset can express

## Disabled rulesets can never be deleted by `--reset-other-rulesets`

The tool builds its "other rulesets" list from `rules/branches/<default>` — the **effective**
rules — and a ruleset with `enforcement: disabled` contributes no rules there, so it never appears
in that list and is never deleted. On `GET-E/positioning-activities` a disabled ruleset
`At least one dev should approve` (id 1991552) survived `--apply --reset-other-rulesets`; the
advertised plan said nothing about it and the run reported success. Deleting one requires
`gh api -X DELETE repos/<owner>/<repo>/rulesets/<id>`, which the tool never does.

## The pull_request rule hardcodes `require_code_owner_review: false`

GitHub's ruleset schema **does** support the field — the tool emits it, always false. So migrating a
repo with classic `require_code_owner_reviews: true` and a real `.github/CODEOWNERS` silently drops
the gate: `GET-E/core` (owners on `Dockerfile`, `/.docker/`, `/database/migrations/`) would have
merged such changes on any single approval. Check for a CODEOWNERS file before applying; it is the
one setting the tool cannot carry, unlike `strict` and the required checks.

Both gaps are silent — the run reports `APPLIED` and the effective rules look right.
