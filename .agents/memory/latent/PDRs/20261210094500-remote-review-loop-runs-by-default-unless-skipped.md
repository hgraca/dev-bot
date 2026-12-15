---
date: 2026-12-10
keywords: ["review", "pull-request", "copilot", "default"]
aliases: ["review loop default", "skip the copilot loop", "one handover"]
see: ["PDRs/20261120151807-review-pr-and-copilot-chain-is-automatic.md", "PDRs/20261110095143-local-review-before-opening-the-pull-request.md"]
supersedes: ["PDRs/20261120151807-review-pr-and-copilot-chain-is-automatic.md"]
---

## Opening a pull request runs the remote review loop by default

Stakeholder rule (2026-12-09). When the agent opens a pull request it runs the remote review loop
without asking — GitHub Copilot through `devbot:gh-review-loop`, or the host's equivalent on another
host, where the mechanics are the host's and are asked for rather than invented. The loop is skipped
only when the human said so for that pull request; the plan approval in `devbot:gh-create-pr` step 6
is where they say it, so the opt-out is reachable without a separate question. Two exceptions are
named rather than inferred: the finish-flow publishers (`devbot:commit-memories`,
`devbot:improve-reviewing`), whose pull request is the review itself and whose typed publish never
requests one, and the single documented handover — `devbot:full-review-loop` takes the loop over at
its step 5 because it owns both squashes, so the loop runs once either way.

This supersedes **in part** the earlier rule that the whole chain runs without asking: the local
review gate before the pull request still asks in an interactive session, and only the remote half
became default-on. The question that was actually costing a turn — "do you want the Copilot loop?" —
is the one retired.
