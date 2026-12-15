---
date: 2026-12-11
keywords: ["git", "gh", "graphql", "GH_REPO", "polyrepo"]
aliases: ["Could not resolve to a Repository", "gh api graphql fails", "cross-repo PR from one directory"]
---

## `gh api graphql` resolves the repository from the working directory

A GraphQL call whose query names no repository still fails outside a checkout with a remote: `gh api graphql …` answers `Could not resolve to a Repository with the name '<owner>/<cwd-repo>'`, and the failure message names the *directory*, not the request, so it reads like a bad query. It happens when driving several repositories from one coordination directory — a polyrepo root, or a scratch directory — where the same mutation works fine from inside the repository it concerns. `gh api graphql` has no `--repo` flag; export `GH_REPO=<owner>/<name>` for the call (or wrap the loop and set it per repository). The same `GH_REPO` makes `gh pr view <n>` and `gh api repos/...` resolve to the same repository, so set it once at the top of a multi-repository script rather than per command.
