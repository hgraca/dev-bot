---
date: 2026-12-09
keywords: ["opencode", "worktree_create", "polyrepo", "git-worktree"]
aliases: ["worktree created in wrong repo", "session root worktree", "polyrepo worktree"]
trigger-on: ["polyrepo-worktree", "harness-worktree-create"]
---

## The harness worktree tool branches the session repo, not the child you mean

In a multi-repo ("polyrepo") session the working directory is a container repo, and the harness `worktree_create` tool cuts the worktree from that container repo — so a worktree intended for one child checkout lands on the container's branch and contains none of the child's files. For a child repo, create it with git itself: `git -C <child> fetch origin` then `git -C <child> worktree add <path> -b <branch> origin/main`, and confirm with `git -C <path> rev-parse --show-toplevel` that it is the repo you meant before editing. Remove a mis-cut one with the tool's `worktree_remove` (force only once you are sure it holds nothing of yours).
