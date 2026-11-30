---
date: 2026-11-25
keywords: ["devbot", "review-loop", "gh-review-loop", "adapter", "full-loop"]
aliases: ["review loop split", "copilot adapter", "reviewer-agnostic loop"]
---

# A review loop splits into policy plus one adapter per reviewer

## The pattern

The reviewer-agnostic part of a review loop — convergence ("a round introduces no new findings"),
one `fixup!` per finding, answering every finding including a false positive, gating before history
is rewritten, squashing, never merging — belongs in **one** skill (`devbot:review-loop`, `dev`
module). Each reviewer then gets an adapter that supplies only what is that reviewer's and that
host's: how to request, how to await, where findings are written, and the host's gate.
`devbot:gh-review-loop` is the GitHub Copilot adapter; a local round needs no adapter beyond the
`@reviewer` / `@code-reviewer` delegation.

## Why it matters

Every adapter that restates the policy drifts, and the local loop loses its home. Before the split,
`gh-review-loop` carried the whole cycle inline, so `@reviewer`'s loop was scattered across
`software-development` step 5 and `address-review`. Keeping host commands out of `dev` is the other
half: `dev` is host-agnostic, `github` owns `gh`.

## Orchestration consequence

A command that runs the loop twice (local, then remote) must stop each invocation **before the
skill's own `Finish`**, or both squashes and the handover run twice. `devbot:full-loop` says so in
each step; the loop's `Finish` stays the single owner of squash + hand-over.

## Evidence

`refactor(dev)` / `feat(dev)` 2026-11-25 (ARC-1104, PR #192): policy in
`src/agentic/dev/skills/review-loop/SKILL.md`, mechanics in
`src/agentic/github/skills/gh-review-loop/SKILL.md`, orchestration in
`src/agentic/dev/commands/full-loop.md`.
