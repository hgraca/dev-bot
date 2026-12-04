---
date: 2026-12-03
keywords: ["review-loop", "reviewer", "findings", "severity"]
aliases: ["observation not a finding", "declined finding", "Copilot caught what we waived"]
---

# A reviewer's "observation" is the external reviewer's finding

## What happened

The local review of the worktree `.env` change ran three rounds. Every finding it raised was fixed and closed, but two items it wrote up as "observations — explicitly not findings, no action required" became findings on the pull request:

- `worktree.sh`'s header still called `.kube`/`.certs` "the runtime state it only reads", the exact overstatement the same review had just corrected in `SKILL.md`. Copilot raised it as an open issue.
- `full-audit.sh`'s repair snippet hard-coded `.env` with `cp -p`, while the sentence beside it names `.kube`/`.certs` directory symlinks, which `cp -p` refuses. Copilot raised it as a previously-missed issue.

Each declined observation cost a full remote round — re-request, wait, fixup, re-review — which is precisely what the local gate exists to prevent.

## The rule

A finding is not a severity judgement plus a fix obligation; it is an assertion about the code. Raise it as a finding whenever either holds:

- it names a defect the same change left behind in a neighbouring file — the change corrected the claim in one place and not the other;
- it is a command or example that cannot work for the cases the sentence beside it lists.

"Low", "informational" and "pre-existing" are severity labels, not exemptions. Let the loop and the human judge whether to act; the external reviewer will not decline them, so declining one locally only moves the work to the remote round.
