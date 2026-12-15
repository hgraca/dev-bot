---
date: 2026-11-20
keywords: ["review", "pull-request", "copilot", "workflow"]
aliases: ["review-PR-copilot chain", "do not ask about the review", "default review loop"]
see: ["PDRs/20261110095143-local-review-before-opening-the-pull-request.md", "PDRs/20261210094500-remote-review-loop-runs-by-default-unless-skipped.md"]
superseded_by: ["PDRs/20261210094500-remote-review-loop-runs-by-default-unless-skipped.md"]
---

## A PR-ready changeset goes straight through review, PR and the Copilot loop

> **Superseded in part by** `PDRs/20261210094500-remote-review-loop-runs-by-default-unless-skipped.md` (2026-12-10) — the remote review loop is default-on again, but the local review gate before the pull request still asks.

Stakeholder rule (2026-11-20). When a changeset is ready to open a pull request, run the whole chain
without asking first: the local review loop, then the pull request, then the Copilot review loop. The
per-assignment question "do you want a review?" is retired — the answer is always yes, and asking it
only adds a turn.

The chain, in order: delegate the changeset to the reviewer and address every finding as a fixup
(`devbot:address-review`); squash the fixups so the pushed branch is clean
(`devbot:git-fixup-commits`); open the pull request (`devbot:gh-create-pr`, which requests Copilot); then
loop the Copilot review until a round introduces no new findings and every required check is green
(`devbot:gh-review-loop`). Pause only where the chain already demands a decision the human owns: the
squash plan before history is rewritten, and the force-push, which the agent never runs.

Two things carry over from the earlier rule and its sibling skills, because the loops are where they
matter: a review round ends only when a round introduces nothing new — `0 open issues` in a heading is
not the same as a clean round, since the summary beneath it can still name a real defect — and every
finding is either fixed or answered with a reason, never silently dropped.
