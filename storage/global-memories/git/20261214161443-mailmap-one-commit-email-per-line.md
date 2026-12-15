---
date: 2026-12-14
keywords: ["git", "mailmap", "gitmailmap", "authors"]
aliases: ["mailmap aliases ignored", "multiple emails per mailmap line"]
---

## .mailmap maps one commit e-mail per line; extra aliases are silently ignored

`gitmailmap(5)` allows at most two angle-bracket tokens per line: `Proper Name <commit@email>` or `Proper Name <proper@email> <commit@email>`. Anything after the second e-mail is ignored with no warning, and `git check-mailmap --stdin` still exits 0 while returning the extra addresses unmapped, so packing several aliases onto one line for the same person drops all but the first. Give each alias its own line, keep each commit e-mail unique across lines because a later line overrides an earlier one, and validate with `git check-mailmap --stdin` plus a test that caps each line at two angle-bracket tokens.
