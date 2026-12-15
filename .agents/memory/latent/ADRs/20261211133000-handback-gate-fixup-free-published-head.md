---
date: 2026-12-11
keywords: ["git-fixup-commits", "hand-back", "pull-request", "published-head", "gh-pr-open"]
aliases: ["fixup-free hand-back", "hand-back gate", "no fixup commits when handing back"]
see: ["PDRs/20261110095143-local-review-before-opening-the-pull-request.md", "learnings/20261129102057-03-no-fixup-job-forbids-fixups-on-open-prs.md"]
---

## Gate every pull-request hand-back on a fixup-free published head

A hand-back is any message that presents an open pull request to the user as ready to merge, and no agent may send one while the PR's published head still carries fixup!, squash! or amend! commits. The canonical rule lives in `devbot:git-fixup-commits` as the hand-back gate: it reads `origin/<default>..origin/<branch>` after refreshing both tracking refs with explicit `+` refspecs, fails closed when a ref or the range is unreadable ("cannot verify", never "clean"), and on an offender folds, verifies and publishes the squash before re-checking — while a human-owned publish leaves the PR reported as not ready, or parked in an unattended run. Every hand-back site references it (Worktrees step 7, devbot's assignment end and handover, review-loop Finish, full-review-loop, auto-dev, teamlead, autobot, gh-create-pr), and `gh-pr-open` enforces the check deterministically before creating a PR — the raw `gh pr create` fallback is allowed only from a gate-clean head. A CI no-fixup guard is a backstop, never the gate: it fails a PR the agent would otherwise hand back, so the gate runs before the message, not after the merge.
