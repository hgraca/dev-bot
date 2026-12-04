---
date: 2026-12-04
keywords: ["commit-memories", "tracked-note", "git-status", "clean-checkout"]
aliases: ["dirty main after wrap-up", "published note still modified"]
---

# Clearing a published note must put the checkout back where HEAD is

`devbot:commit-memories` publishes a capture's notes through a temporary branch, then clears the
checkout's copies so the vault does not read as work still pending. New notes were deleted; tracked
notes were deliberately **left modified until the pull request merged**, which is why a checkout kept
showing seven edited notes for a day with nothing ever clearing them — and one absent-minded
`git add -A` would have republished them.

The rule is now one invariant: **the checkout ends exactly where `HEAD` is** — a tracked note goes back
to its committed copy (`git checkout HEAD -- <path>`), a new note is removed, and a published deletion
restores the file locally until the merge. It is destruction, so every precondition is proven on the
artefact itself: the working copy equals what was published, the executable bit matches, no symlink
sits at the path, and any staged entry (mode included) equals the published one. A failed lock, a
failed restore or a failed unstage keeps the copy and the worktree and is reported — the branch holds
what was published, so nothing is lost by refusing.

The residue sweep reports such a path `pending` while its pull request is open, which is exactly why the
sweep alone could never clear it: `pending` is correct, and the clearing belongs to the publish step.
