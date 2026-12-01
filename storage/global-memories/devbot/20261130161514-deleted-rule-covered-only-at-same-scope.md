---
date: 2026-11-30
keywords: ["devbot", "consolidation", "instructions", "scope", "reviewer"]
---

## A deleted rule is not covered until its new owner carries it at the same scope

Consolidating two instruction files means deleting a rule from one because the other owns it — and
"the phrase is present over there" is the wrong check. The owner may carry it only under a narrower
trigger: `review-implementation` held the assumed-third-party-security-defaults check only inside its
`#### PHP` section, and the bounded/behaviour-equivalent rule only under an item triggered by
"when the change retries, replays or re-issues a call". Deleting the stack-neutral MUST from
`reviewer.md` therefore passed a literal presence check while silently narrowing the check to PHP
changesets and to retries. Verify coverage at the same scope — every stack, every claim the deleted
rule named — and widen the owner's trigger (or keep the rule) before the deletion stands. A second
check follows from it: a test for the moved rule must extract the owner's block and assert where it
stops, because a whole-file grep stays green when the clause moves elsewhere in the file.
