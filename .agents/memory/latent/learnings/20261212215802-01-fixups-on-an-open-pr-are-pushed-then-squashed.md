---
date: 2026-12-12
keywords: ["git", "fixup", "no-fixup", "gh-review-loop"]
aliases: ["fixup pushed to an open PR", "no-fixup red during the review loop"]
supersedes: ["learnings/20261129102057-03-no-fixup-job-forbids-fixups-on-open-prs.md"]
---

# A PR-stage fixup is pushed during the loop and squashed before hand-back

`.github/workflows/ci.yml` runs `no-fixup` (rejecting `fixup!`/`squash!`/`amend!` subjects in the PR range) and the required gate job `test` depends on it, so any fixup on a pull request keeps that gate red. `devbot:gh-review-loop` still records every correction as a fixup and pushes it: Copilot re-reviews only a new tip, so a round's fixes have to reach `origin/<branch>` or the next request reviews the same code.

Both hold at once. The fixups are pushed for the review rounds, then squashed into their targets and published with a leased force-push before the hand-back, and the merge gate is read once on the squashed head — which is what the adapter means by treating a `fixup`-named check as red by design mid-loop. Verified on #340: `no-fixup` FAILURE and `test-slice` pending through three review rounds, 6/6 checks green and `MERGEABLE` after the fold, with `tree_after == tree_before` proving the rewrite changed history only.

The older note's constraint is narrower than it reads: no fixup subject may sit on the **published head**. Treating it as "never fix up once a PR is open" would force plain commits and leave the reviewer looking at stale code.
