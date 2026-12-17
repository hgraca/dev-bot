---
date: 2026-12-17
keywords: ["devbot", "gh-pr-watch", "copilot", "review-loop"]
trigger-on: ["gh-pr-watch", "copilot-review-loop"]
---

## `gh-pr-watch` can return the previous review right after a re-request

After answering a Copilot review and re-requesting one with the GraphQL `requestReviews` mutation, running `gh-pr-watch <pr> --no-request` immediately can exit at once (`0 wait(s)`, outcome `review-failed`) with the _previous_, already-answered review — before the new review has landed. Sleep a few seconds after the verified `review_requested` event (or simply re-run the watch) so it waits for the fresh round; a second invocation then waits properly and returns the new review.
