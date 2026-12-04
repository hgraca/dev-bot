---
date: 2026-12-04
keywords: ["shell", "mktemp", "symlink", "atomic-write", "fchmod"]
aliases: ["reopening mktemp by name", "chmod race after close", "write through the descriptor"]
trigger-on: ["atomic-file-replace", "temp-file-write"]
---

## A `mktemp` file must be written through its descriptor, never reopened by name

`mktemp` creates the file with `O_EXCL` and closes the descriptor it opened. A shell `> "$tmp"` then reopens the **pathname**, so a process watching the directory can swap the file for a symlink in between and capture the write. `chmod "$tmp"` after the descriptor is closed re-arms the same race in the other direction: `chmod` follows symlinks, so a swapped link gets an arbitrary target's mode changed. Bash cannot conveniently keep the fd across a redirect, so move the whole write into a language that can: `fd, tmp = tempfile.mkstemp(dir=…, prefix=…)`, `with os.fdopen(fd, "w"): json.dump(...); os.fchmod(handle.fileno(), 0o644)`, then `os.replace(tmp, target)`. Keeping the mode change on the open descriptor and publishing with `rename(2)` closes both windows at once — and removes the need for an unlink-first step, whose window is itself a race.
