---
date: 2026-11-29
keywords: ["shell", "grep", "prefix", "awk", "bash"]
aliases:
  [
    "grep -F is substring",
    "anchored prefix match",
    "fast grep matches anywhere",
  ]
trigger-on: ["shell-prefix-match"]
---

## `grep -F` matches anywhere in the line — a prefix test needs `awk index()`

`grep -F -- "$prefix"` is a fixed-string _substring_ search. Writing it as a prefix filter (`... | grep -F -- "datasources-"` to find keys belonging to a family) also matches `mydatasources-mine`, so a sweep built on it deletes unrelated entries. Anchoring with `^` does not help under `-F`, which treats the caret literally.

Use `awk -v p="$prefix" 'index($0, p) == 1'` — `index` returns 1 when the needle starts at position 1, which is exactly a literal prefix test with no regex escaping to get wrong. The same trap bites `grep -F` used to confirm a key is present: a key that is a substring of a longer one reads as present, and the code then removes a name it never matched.
