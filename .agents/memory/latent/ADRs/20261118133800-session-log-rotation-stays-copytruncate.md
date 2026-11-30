---
date: 2026-11-18
keywords: ["devbot", "logs", "rotation", "copytruncate", "symlink"]
---

# Session-log rotation keeps copytruncate and refuses to truncate a symlink

## Context

`.agents/logs/*.log` are written by processes dev-bot does not own: MCP servers the host launches
with a plain `2>>.agents/logs/<name>.log` redirection. They hold that descriptor for the life of the
long-lived `opencode serve` daemon, so a rotation that renames the file leaves every later write in
`rotated/` and gives the new session an empty log — the defect `6726b8c1` fixed.

## Decision

Rotation stays copytruncate: copy the live file into `rotated/`, then truncate it in place so the
open descriptors keep writing to the live inode.

- The copy is retried until it has caught up with the live size, then confirmed against one more
  size sample after a short pause; a writer that never pauses skips the rotation rather than
  truncating bytes that were never copied.
- A symlink is never rotated: `cp` plus truncate would follow it and empty whatever it points at.

## Consequences

- A write landing inside the final confirmation sample is still lost. That window cannot be closed
  without the writers taking a lock, which they cannot: the redirection is configured, not code.
- Rename-based rotation was rejected (it strands the live log), and splitting the redirect through a
  supervised relay is the only lossless alternative — a wiring change every module's launch command
  would have to adopt.
- A future reviewer reading "copy then truncate is racy" must not "fix" it into a rename.
