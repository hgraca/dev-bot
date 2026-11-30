---
date: 2026-11-29
keywords: ["shell", "pipefail", "set-e", "bash"]
---

## A `while` loop whose body ends in `[ -n … ] && cmd` fails the script when the list is empty

Under `set -euo pipefail`, a group whose last command is a loop whose body ends in a test-and-run
returns 1 as soon as the list has one empty element — and `pipefail` turns that into the whole
pipeline's status, so the script exits with no message at all. `while read x; do [ -n "$x" ] && printf
...; done <<<"$list"` with `list=""` runs once, the test fails, the group exits 1, and the caller dies
mid-way with its earlier output as the only evidence. The failure appears only in the state that is
easiest to miss (nothing to iterate), so it ships: a reconciler that worked while it had work stops
dead the moment its input is empty.

Write the body as `[ -n "$x" ] || continue` followed by the command, and end the group with `true`, so
an empty list is exit 0. Where the list comes from a loop over a computed value, prefer
`printf '%s\n' "$list" | helper` and let the helper decide — then test the helper with an empty input,
which is the case that fails.
