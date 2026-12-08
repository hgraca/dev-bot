---
date: 2026-11-03
keywords: ["git", "squash-merge", "commit-author", "github"]
aliases: ["wrong commit email", "squash merge authorship", "commit author is my personal email"]
---

## Squash-merging a PR re-authors the commit as the PR author's GitHub account identity

A GitHub squash merge does not copy the branch commit's author. It creates a new commit authored by the **PR author's GitHub account** — display name plus the account's primary email — while the committer becomes `GitHub <noreply@github.com>`. So a correct local `user.email` does not stop a personal address landing on the default branch: every squash-merged PR arrives authored as whatever the account's primary email was at merge time.

Symptom that misleads: `git log` on the branch shows the right identity, but the same work on `main` shows the personal one. Confirm with `git show --no-patch --format='%an <%ae> / %cn <%ce>' <sha>` on the squashed commit versus the branch commit underneath it.

Fix forward, not by history rewrite: Settings → Emails → make the work address primary. Two adjacent fields do **not** follow it and must be set separately under Settings → Public profile: the public email (sits on the old value) and the display name.

Inspect without the `user` token scope: `gh api user` returns the public email and name, but `gh api user/emails` returns 404 `Not Found` until `gh auth refresh -h github.com -s user` is run. Past commits still credit to the profile as long as the old address stays a verified secondary — no rewrite needed.
