---
date: 2026-12-04
keywords: ["git", "merge", "conflict", "rewrite"]
aliases: ["full file overwrite drops upstream commits", "silent revert on a behind branch"]
trigger-on: ["whole-file-rewrite", "write-tool-overwrite"]
---

## Rewriting a file wholesale silently drops commits your branch has not seen

Writing a whole file (a `write` that replaces it, or a full-file patch) records the diff against the version **your branch** holds. If the base branch gained commits touching that file after your worktree was cut, the rewrite reverts them without a conflict: git sees one side changed and takes it. The failure surfaces later as a red test for behaviour you never touched — the tell is a failing test that exercises code you did not write. Before replacing a whole file, check what landed upstream (`git log HEAD..origin/<base> -- <file>` or `git diff HEAD..origin/<base> -- <file>`); if it moved, rebase first and edit the current content instead of overwriting it. Prefer a targeted edit over a whole-file write for exactly this reason, and treat "the worktree was cut a while ago" as a warning that every file you touch may already be stale.
