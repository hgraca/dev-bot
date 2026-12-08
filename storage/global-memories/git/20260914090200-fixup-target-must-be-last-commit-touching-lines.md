---
date: 2026-09-14
keywords: ["git", "fixup", "blame"]
---

## Before creating a fixup, check for LATER commits touching the same file — not just where it was introduced

`git commit --fixup=<sha>` is only safe when `<sha>` is the LAST commit to touch the exact lines being corrected. It's tempting to target the commit that introduced the file/feature, but if a later commit also edited that same method/region, autosquash replays the fixup right after `<sha>` — BEFORE the later commit — and the later commit's diff then fails to apply (its context lines no longer match, since the fixup already changed them). Hit this three times while addressing PR review comments across an 8-commit feature branch: a mapper fix conflicted because the test file it also touched was actually introduced two commits later; a tenant-scoping fix on a query service conflicted because a later commit had already transformed the same method's return type; a CLI command fix conflicted because a later commit added try/catch logic to the same loop. Fix/prevention: before running `git commit --fixup=<sha>`, run `git log --oneline <sha>..HEAD -- <file>` — if it lists ANY commits, use `git blame <current-HEAD> -- <file>` on the exact lines you're changing to find the true last-touching commit, and target that instead. If the correction spans lines owned by two different commits, split it into two fixups (one per commit) rather than picking either as a "close enough" target.
