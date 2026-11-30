---
date: 2026-11-28
keywords: ["bats", "prose-guard", "mutation-testing", "table-cell", "command-file"]
aliases: ["skill file assertion", "documentation test", "presence-only grep"]
see: ["PDRs/20261128184500-01-full-review-loop-runs-unattended-assigns-me.md"]
---

# A prose guard must bind a cell, not a word

Guarding a command or skill file with `grep -q '<phrase>'` over the flattened file proves only that the words exist somewhere — it passed four separate regressions a reviewer planted in `full-review-loop`: a bound removed from one step (the phrase survived in another), an interactive wait spliced into a step, the whole gate table deleted, and two table answers swapped. Anchor each assertion to the artifact and re-check by mutation.

## Anchor to the carrier

Extract the numbered step (`awk` from `^N\. \*\*` to `^N+1\. \*\*` or the next `## `) or the `## Section` body, and assert inside that slice. A phrase parked in step 1 cannot satisfy a rule that belongs to step 5.

## A table needs two cells

Split the row on `|` and assert the gate cell and the answer cell separately. With one grep per row, a keyword that also appears in the gate cell — `show the plan` in a fixup row — let the answer cell be replaced by the interactive wait it exists to remove. Checking both cells also catches a cell swapped between two rows.

## Presence is not behaviour

A cell can name the right subject and still reinstate the pause: "apply it once the user says yes" carries every positive keyword. Run a wait vocabulary as a **negative** over every step and answer cell — `wait|approv|\bask(s|ed|ing)?\b|until they answer|sign(s|ed|ing)?[ -]?off|\byes\b|check in|confirm with|agrees?` — and keep it in one constant shared by both sweeps, or the table test and the step test end up forbidding and advertising the same wording.

## Keep a correct reword passing

Assert alternatives (`not here|stops at the URL`), not one sentence: a guard that fails on a semantically identical reword trains the next editor to weaken it. Prove every guard by mutation on a copy — delete it, invert it, weaken it, and confirm the named test fails; then reword it correctly and confirm the test passes.
