---
date: 2026-12-24
keywords: ["docker", "bind-mount", "compose", "worktree"]
---

## A missing bind-mount source becomes a root-owned directory

When a compose service bind-mounts a gitignored file that does not exist in a fresh checkout or
worktree (an `*.ini` override next to its `.dist`), `docker compose up` does not fail on the missing
path: the daemon creates a directory there, owned by root, and the container then aborts with "not a
directory". Removing that directory needs write access to its parent, not ownership of it. Check for
file mounts whose source is untracked before the first `up` in a checkout, and create them from their
`.dist` copies first.
