---
date: 2026-12-12
keywords: ["git", "git-common-dir", "worktree", "rev-parse"]
aliases: ["main checkout path", "linked worktree root"]
trigger-on: ["git-worktree-root", "git-common-dir-relative"]
---

## `git rev-parse --git-common-dir` answers relative to `-C`

From a subdirectory the command prints a path relative to that directory
(`../../.git`), and it does the same under `-C <dir>`; the result is **not**
relative to the caller's cwd. Appending `/..` to reach the main working tree is
therefore only correct when the `cd` goes to the same directory the `-C` named:

```bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMMON_DIR="$(git -C "${SCRIPT_DIR}/../.." rev-parse --git-common-dir)"
ROOT="$(cd "${SCRIPT_DIR}/../.." && cd "${COMMON_DIR}/.." && pwd)"
```

In a linked worktree the same command returns the **main** checkout's `.git`
absolute path, which is what a shared `hostPath`, kubeconfig or `.env` needs;
`--show-toplevel` would answer with the worktree instead.
