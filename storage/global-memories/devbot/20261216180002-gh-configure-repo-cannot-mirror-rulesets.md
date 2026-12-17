---
date: 2026-12-16
keywords: ["devbot", "gh-configure-repo", "rulesets", "branch protection"]
aliases: ["copy ruleset to another branch", "mirror branch protection"]
---

## `gh-configure-repo` writes the standard, it cannot mirror an existing ruleset

`gh-configure-repo` only builds the standard two rulesets: its PR rule body is hardcoded and omits fields a live ruleset may carry (notably `require_extra_approval_for_unattributed_changes: true`), it has no way to create or copy a `copilot_code_review` ruleset, and it does not copy required checks into a differently named ruleset unless each `--required-check <context>` is supplied again. It also matches existing rulesets by `name` only, so `--default-branch <branch>` without a distinct `--ruleset-name` retargets the existing `default-branch` ruleset and unprotects the real default branch. To give another branch exactly the same protections as an existing one, read each ruleset JSON from `GET repos/<owner>/<repo>/rulesets/<id>`, change only `name` and `conditions.ref_name.include`, and `POST` the copy; verify parity afterwards by comparing `rules` and `bypass_actors`.
