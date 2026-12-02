---
date: 2026-12-02
keywords: ["git", "autosquash", "fixup", "rebase"]
aliases: ["fixup conflict", "autosquash fails"]
trigger-on: ["git-autosquash-fixup"]
---

## `--autosquash` conflicts when the fixup touches a file that later commits changed

A `fixup!` commit's diff is computed against the tip, so folding it into an _earlier_ target in the same range fails whenever a later commit in that range also edited the same file: the earlier commit never contained the lines the fixup expects to patch. The rebase stops with a conflict in a file state that never existed, and hand-resolving it means inventing an intermediate version.

Two clean outs. Retarget the fixup at the last commit that touched the file (applies cleanly, at the cost of folding the change into that commit's concern), or abort the rebase and fold the corrections into one ordinary review commit instead of fixups. Splitting the fixup by hunk is the only way to keep the original target, and rarely worth it.
