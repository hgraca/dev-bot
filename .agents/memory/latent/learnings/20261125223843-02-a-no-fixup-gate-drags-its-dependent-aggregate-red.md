---
date: 2026-11-25
keywords: ["no-fixup", "ci.yml", "review-loop", "gate", "fixups"]
aliases: ["aggregate gate", "test job needs no-fixup"]
---

# A no-fixup guard drags its dependent aggregate gate red too

## The trap

`.github/workflows/ci.yml` declares `test: needs: [test-slice, no-fixup]`. On a branch carrying
`fixup!` commits **both** `no-fixup` and `test` fail — `test` fails only because `no-fixup` did, not
because a slice failed. A review loop whose gate excludes only the check literally named `no-fixup`
still sees `test` red and will not converge.

## How to read the gate

Read the failing job's `needs` before treating red as a code failure. The signature is a 4-second
failure of the aggregate job while every `test-slice` passed and `no-fixup` failed in 5 seconds. On a
fixup-carrying branch, exclude both; require both green on the squashed head — the human's
`--force-with-lease` push re-runs them, and a squash never changes the tree, so the slices stay
green.
