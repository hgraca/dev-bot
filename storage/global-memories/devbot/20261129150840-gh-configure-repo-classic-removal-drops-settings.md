---
date: 2026-11-29
keywords: ["devbot", "gh-configure-repo", "branch-protection", "ruleset", "classic-protection"]
aliases: ["remove-classic-protection", "branch ruleset downgrade", "protected branch migration"]
trigger-on: ["branch-protection-migration", "gh-configure-repo-apply"]
---

## `gh-configure-repo --remove-classic-protection` carries only the status checks

The tool reads the whole classic protection object but moves only `required_status_checks` (and its
strict flag) into the ruleset it writes; everything else the classic rule held is dropped, and the
approval count is hardcoded to 1. So on a repo whose classic rule required three approvals and signed
commits, `--remove-classic-protection` silently leaves one approval and no signature requirement.
What is lost: the approval count beyond 1, code-owner reviews, stale-review dismissal, last-push
approval, the dismissal and bypass allowances, signed commits, linear history, admin enforcement,
push restrictions, merge queue, required deployments, lock branch, fork syncing, and the force-push
and deletion allowances. Read the classic rule first
(`gh api repos/<owner>/<name>/branches/<branch>/protection`) and state what will go before passing
the flag. Two related traps: classic protection only binds admins when the rule has **Do not allow
bypassing the above settings** enabled (by default admins bypass it), so the override usually bites
write-role actors, not the operator running the tool; and a private repo on a free plan answers 403
for rulesets and classic protection alike — org ownership does not change that, only a paid plan
(Pro / Team / Enterprise) does.
