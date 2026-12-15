---
date: 2026-12-10
keywords: ["gh-pr-watch", "no-fixup", "review-loop", "copilot"]
---

# The dev-bot merge gate is red until the squash is published

`test` on dev-bot is a required check that **depends on the `no-fixup` guard**, so it fails for as
long as the branch carries `fixup!` commits — by design, not as a defect. `gh-pr-watch --until green`
therefore answers `3` (failing required check) throughout a review loop and only reports `6` after
the squash has been force-pushed. Read the gate twice: once to learn the loop converged, and once
more on the squashed head. The same runs for the `no-fixup` job itself, which is excluded from the
gate by name but must be green on the final branch.

Two things to check rather than infer:

- **Copilot's review body can contradict itself** — a preamble claiming "an active issue remains"
  above a section headed `**No open issues**`. The section counts and the `previously missed` list are
  the evidence; a clean thread list alone is not a clean review.
- **Review effort is Lite** unless changed in the Reviewers panel; the body records it as
  `Review effort: Lite`. An unattended run cannot set it, so it records the level instead.
