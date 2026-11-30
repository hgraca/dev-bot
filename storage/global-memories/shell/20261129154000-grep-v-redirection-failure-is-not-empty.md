---
date: 2026-11-29
keywords: ["shell", "grep", "redirection", "set -e", "sed"]
aliases:
  ["grep -v exit code", "rewrite file in place failure", "tmp file missing"]
trigger-on: ["shell-rewrite-file-in-place"]
---

## Rewriting a file through `grep -v` cannot tell "nothing left" from "could not write"

The idiom `grep -vxF "$entry" "$file" > "$file.tmp" || true` then "empty tmp ⇒ delete the file" has two distinct failures that both surface as exit status 1: `grep -v` exits **1** when it selects nothing (here, every line matched — the intended case), and a shell whose redirection cannot open the target also reports **1**. Treating 1 as "every line matched" deletes the whole file on a permission or no-space error, losing every other entry silently. Exit **2** (a read error) produces the same empty temp file and the same wrong conclusion.

Distinguish them by existence, not by status: after the command, require the temp file to be there _and_ the status to be at most 1 (`[[ -e "$file.tmp" && $rc -le 1 ]]`); on a failure, warn, remove the temp, leave the original untouched and return non-zero. A file that fails to rewrite is a failed operation, never a successful one — and callers must not swallow that status with `|| true` when the file is an ownership record, because the stale claim it leaves is exactly what the record existed to prevent.
