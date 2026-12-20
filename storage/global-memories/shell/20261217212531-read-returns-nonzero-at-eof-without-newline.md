---
date: 2026-12-17
keywords: ["shell", "bash", "read", "newline", "eof"]
aliases:
  [
    "IFS= read -r line < file",
    "read returns 1 at EOF",
    "file without trailing newline",
  ]
trigger-on: ["shell-read-first-line", "bash-read-loop"]
---

## `read` returns 1 at EOF without a trailing newline, even though it filled the variable

`IFS= read -r line <"$file"` assigns the file's last line to `line` but exits **1** when that
last line has no trailing newline, because `read` hit EOF before the newline. A guard written
`IFS= read -r line <"$file" || continue` therefore **skips every file with no final newline**
— silently dropping the very files the loop exists to inspect. Inside a `while read` loop,
`while IFS= read -r line <"$file"; do ...; done` drops the last line of every file without
one, the classic trailing-newline trap.

Treat only a genuinely empty read as empty: capture the status instead of branching on it —
`line=""; IFS= read -r line <"$file" || true; [ -n "$line" ] && ...`, or read with
`line="$(head -n 1 "$file")"` (one fork per file) — and test the value, not `read`'s exit
status, whenever EOF-without-newline must count as a valid last line.
