---
date: 2026-12-04
keywords: ["review-loop", "copilot", "prose-recipe", "convergence"]
aliases: ["endless review rounds", "shell snippet edge cases"]
---

# A shell recipe written in prose absorbs an unbounded review tail

A fourteen-round Copilot loop on one prose skill ended with `No open issues` but no approval: the
summary said human validation was appropriate because the change is a destructive cleanup described in
prose that no test executes. Every round after the fifth found a real edge in the **recipe**, not in
the intent — staged mode bits, a symlink at the path, a variable shadowing the path array, a restore
that failed silently, a lock whose scope was claimed but not held.

Two things follow. First, when a skill carries a multi-line shell recipe, the loop's currency is
recipe edges: expect several rounds and fold each one rather than debating whether it matters, because
each was a genuine defect. Second, the fix that ends the tail is extraction: a recipe with more than a
handful of conditionals belongs in a tool with unit tests — the same session shipped `memory-residue`
for exactly that reason and it was reviewed far faster than the prose around it.

Do not read `No open issues` as approval: check the review's decision field, which stayed
`REVIEW_REQUIRED` while the summary said "needs a closer look".
