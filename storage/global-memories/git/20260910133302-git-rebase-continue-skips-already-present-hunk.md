---
date: 2026-09-10
keywords: ["git", "rebase", "3-way-merge", "edit-stop"]
trigger-on: ["git-rebase-interactive", "git-rebase-edit-stop"]
---

## `git rebase --continue` silently no-ops a hunk whose "added" lines already exist upstream

During an interactive rebase with `edit` stops, if an earlier `edit` stop inserts content into a file (e.g. adding
an import + trait usage + a method), and a **later** commit's own patch also adds that same content (because that
later commit originally introduced it, before the earlier stop pre-empted it), reapplying the later commit does
**not** conflict and does **not** duplicate the lines. Git's three-way patch application recognizes the "add"
hunk's target lines are already present (identical to what the hunk would produce) and treats the hunk as
already-satisfied, silently skipping it — no manual conflict resolution needed, no duplicate output.

This is useful when deliberately moving code (e.g. shared setup logic) from a later commit to an earlier one in
history: after moving it at the earlier `edit` stop, just check out the later stop's file and diff it — if the
moved content doesn't appear twice, git already handled the redundancy correctly and no further edits are needed
before running `git rebase --continue`. Verify by grepping the file for the moved symbol's occurrence count (should
be 1, not 2) rather than assuming a conflict would have been raised if something were wrong.
