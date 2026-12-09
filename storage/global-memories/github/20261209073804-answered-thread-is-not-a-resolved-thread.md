---
date: 2026-12-09
keywords: ["github", "pull-request", "review-loop", "review-thread"]
aliases: ["unresolved thread", "open issues count", "revise comment"]
trigger-on: ["pr-review-loop", "copilot-review-loop"]
---

## A review thread answered is not a thread resolved

In a pull-request review loop, replying to a finding leaves its thread open: the next review counts
the already-answered finding again, so the round never converges and each reply costs another review
cycle. Reply **and** resolve in the same pass, a false positive included — only a resolved thread stops
being re-raised, and the reviewer never reads the reply as a fix. Read the review body's own counts
("N open issues", "N resolved since last review") over the thread list, since a review can show a clean
thread list while the body still enumerates open issues; and treat a body whose prose still names a
finding it simultaneously marks resolved as noise — the declared count and the wait tool's exit code
are the authority, not the summary sentence.
