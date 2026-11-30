---
date: 2026-11-28
keywords: ["full-review-loop", "unattended", "review-loop", "assignee", "force-push"]
aliases: ["automatic review path", "no check-in review", "PR assigned to me"]
see: ["learnings/20261128184500-02-prose-guards-bind-a-cell-not-a-word.md"]
---

## `full-review-loop` runs unattended to the force-push, and its pull request is always assigned to `@me`

The command stopped for approval at every gate the skills it drives own — the fixup squash plan, `gh-create-pr`'s question round and plan confirmation, the review loop's finish — so a run was interactive in name only, and each pause was a decision the command had already implied. The rule now is that nothing is asked between the first local review and the hand-over of the force-push: a gate-answer table in the command covers the five skills it drives (including the `devbot:auto-dev`-keyed carve-outs, which now name this command too), every plan is still printed because that print is the record of what was rewritten, and the run stops only on a real blocker — a `CONFLICTING`/`DIRTY` pull request, a wait that expired after the loop's one longer re-run on either leg, a failing tool, or a decision only the user can make. The pull request is always assigned to `@me` and opened ready for review, with a refused assignment retried once through `gh pr edit --add-assignee @me` rather than recreated. The merge and the force-push stay the user's, and the hand-over names Copilot's recorded review effort, which is the one setting the run cannot apply itself.
