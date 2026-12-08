---
date: 2026-11-09
keywords: ["git", "rename", "staging", "ci", "working-tree"]
---

## A scripted rename must be staged; the working-tree suite can mask it

A string-replacement rename across many files (a status enum rename) was applied to the working tree, and the full test suite was run there — it passed. The commit carried only the files explicitly staged; the job, an artisan command, three test files and an older migration were left modified but unstaged. CI then failed on the committed tree with `Undefined constant ...::Accepted`, and the deploy never ran. After any scripted edit, check `git status` for every touched file — or run the suite from a clean checkout / stash the unstaged set — before committing. A green run on a dirty tree proves nothing about the commit.
