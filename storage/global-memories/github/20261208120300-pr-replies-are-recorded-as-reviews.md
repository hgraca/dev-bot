---
date: 2026-12-08
keywords: ["github", "pull-request", "review-loop", "gh-api"]
trigger-on: ["pull-request-review-threads", "review-loop"]
---

## Your own reply to a review thread is recorded as a review

Posting a reply to a PR review comment (`POST /pulls/<n>/comments/<id>/replies`) creates a `COMMENTED`
review authored by the replying account. Consequence: `GET /pulls/<n>/reviews | sort_by(.submitted_at) | last`
returns **your own empty-bodied reply**, so a script that reads "the latest review" sees a blank body and
reports a clean round when the reviewer's findings are untouched. On PR #2866 this made 21 replies look
like 21 reviews. Filter by author — `.user.login | test("copilot"; "i")` — before taking the last entry,
and keep the issue count from that reviewer's own `<details>` list.
