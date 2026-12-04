---
date: 2026-12-04
keywords: ["git", "ls-tree", "cat-file", "absent-vs-unreadable"]
aliases: ["path absent in a ref", "probe a path in a revision"]
trigger-on: ["git-ref-path-probe", "git-classification"]
---

## `ls-tree` is the absent-vs-unreadable probe; `cat-file -e <rev>:<path>` is not

`git cat-file -e <rev>:<path>` for a path **absent** from that tree exits **128** (`fatal: path 'x'
does not exist in 'rev'`), not 1 — exit 1 is for a missing object. A caller that reads exit 1 as
"absent" therefore treats every missing path as an error, or, worse, a caller that only checks success
treats a read failure and an absence the same, which flips a deletion into content or the reverse.

`git ls-tree -z <rev> -- <path>` separates the three answers cleanly: empty output means the path is
absent, a record means it is present, and a non-zero exit means the ref itself could not be read.
Verify the object it names with `cat-file -t <sha>` before calling it readable, so a damaged object is
an error rather than content.
