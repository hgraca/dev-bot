---
date: 2026-12-03
keywords: ["devbot", "git-commit", "deletion", "rename"]
aliases: ["rename fell out of the commit", "git add pathspec deleted path"]
trigger-on: ["devbot-git-commit"]
---

## `git-commit` cannot stage a deletion, so a rename silently drops out

`devbot tool git-commit` stages exactly the paths it is given, which is what keeps a foreign index entry out — but `git add` refuses a path that no longer exists, so a commit that includes a deletion fails with `pathspec … did not match any files`. Passing only the surviving paths "succeeds" and leaves the deletion out: on a rename you get the new file committed while the old one stays tracked, and the code at the old path is what the tree still uses. It reads as a clean commit.

Delete first (`git rm`), then either commit with plain `git commit -F <msg> -- <paths>` — a pathspec commit picks up the staged deletion — or amend an existing local commit the same way. Verify with `git show --name-status -M HEAD`: it must print `R` (or `D`) for the pair, not just `A` for the new side.
