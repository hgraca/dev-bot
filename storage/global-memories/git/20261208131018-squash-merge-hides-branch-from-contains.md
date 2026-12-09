---
date: 2026-12-08
keywords: ["git", "squash-merge", "branch-contains", "origin-main"]
aliases: ["did this branch get merged", "is this code on main"]
---

## After a squash merge, `git branch --contains` won't list main — grep the ref

A feature branch merged by **squash** is not an ancestor of the default branch: its commits are
rewritten into one new commit, so `git branch -r --contains origin/<feature-branch>` returns only the
branch itself even though its code is on main. Never read that empty result as "not merged".

A local checkout can also be behind `origin/main`, so grepping the working tree for a symbol is a
false negative too. Verify the content, not the ancestry:

```
git fetch origin
git grep -n "<symbol>" origin/main -- <path>
```

Hit 2026-12-08 in hotels-api: a merged constant was reported absent because the working tree was three
commits behind and `--contains` listed only the feature branch.
