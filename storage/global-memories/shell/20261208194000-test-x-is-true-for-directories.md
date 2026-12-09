---
date: 2026-12-08
keywords: ["shell", "test -x", "directory", "binary resolution"]
trigger-on: ["binary-path-resolution", "executable-detection"]
---

## `test -x` is true for a directory

`[[ -x "$path" ]]` answers "is this executable?", and a directory is executable — its execute bit means searchable. So a resolver that accepts a candidate on `-x` alone will pick up a stray directory, return it as the binary, and fail at invocation with `Is a directory` (or `command not found` once the caller `cd`s elsewhere). Always pair the two: `[[ -f "$p" && -x "$p" ]]` — `-f` follows symlinks, so a symlink to a real executable still passes, while a directory or a fifo does not. The bug hides because the happy path (a real file) behaves identically under either test, so it only surfaces on a malformed or half-installed tree, which is exactly when a resolver matters.
