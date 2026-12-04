---
date: 2026-12-03
keywords: ["shell", "symlink", "sed", "regression-test"]
aliases: ["write-through test", "mutation check", "test passes against the old code"]
---

## A write-through symlink test must write before it breaks the link

`sed -i` does not edit through a symlink — it replaces the link with a regular file. So a regression test for "a copied `.env` must not receive the main checkout's appends" that runs `sed -i` first detaches the link, and the `>>` after it lands locally: the test then passes against both the fixed and the broken implementation. Order the writes so the append comes first (that is the operation a link corrupts), assert the source file is unchanged, and only then apply `sed -i`. The general rule behind it: a test written for behaviour that does not exist yet must be run against the pre-fix code, and if it passes there it is testing the fixture rather than the fix. That check is cheap — copy the module into a scratch tree with `git show <base>:<script>` in place of the changed file and run the same test file against it.
