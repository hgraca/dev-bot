---
date: 2026-12-11
keywords: ["shell", "bash", "nul", "git-log", "record-separator"]
aliases: ["command substitution strips nul", "read -d ''", "git log -z"]
---

## `$(…)` silently strips NUL bytes, so `git log -z` cannot be captured in a variable

Bash command substitution drops every NUL byte (and warns `ignored null byte in input`), so
`commits="$(git log -z --format=…)"` collapses all records into one. A loop reading that variable with
`read -d ''` then sees a single entry, and a parse that trusts separators inside the payload (unit
separator `\x1f`, record separator `\x1e`) can be steered by a crafted commit subject. Write the log to
a temp file and read it in the main shell: `git log -z … > "$log_file"` then
`while IFS= read -r -d '' entry; do … done < "$log_file"`. That keeps NUL framing (it cannot appear in a
commit message), keeps the exit status checkable, and keeps the loop's array in the same shell.
