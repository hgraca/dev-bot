---
date: 2026-12-23
keywords: ["gh-pr-watch", "copilot", "review-loop", "gate"]
---

# When a required check is already red, gh-pr-watch cannot wait for the review

`devbot tool gh-pr-watch <pr>` exits `3` on a failing required check before any review
arrives — and once that check is red (the fixup-guard aggregate `test` job, or a CI timing
budget), every later call returns `3` with `0 waits` and the review is never awaited. Wait on
the reviewer's own Actions run instead: `devbot tool gh-deploy-watch <run-id> --repo
<owner>/<repo>` against the run named `Running Copilot Code Review` for the head commit, then
read `/pulls/<pr>/reviews` for the new review. Squash only after the review is clean, and
read the merge gate once on the squashed head, where the fixup guard turns green and the
`--until green` gate can answer `6`.
