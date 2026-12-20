---
date: 2026-12-18
keywords: ["devbot", "worktree", "polyrepo", "project-flag"]
---

## `worktree.sh --project` wants the owning checkout's path, not its registered name

In a polyrepo session, passing the registered project name to
`worktree.sh create <branch> --project <name>` fails with
`FATAL: create: --project '<name>' is not a directory`. Unlike the `devbot-tools` path flags that
accept a registered name, the `worktree.sh` `--project` argument is validated as a directory, so
resolve the owning checkout first and pass its path:
`project=(--project "$(devbot tool where <file> | jq -r .path)")` — the same form the
`git-worktrees` skill uses. The worktree then lands under that owner's `<devbot_dir>/worktrees/`.
