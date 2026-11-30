---
date: 2026-11-25
keywords: ["bats", "grep", "prettier", "assertion", "prose"]
aliases: ["grep -c counts lines", "wrapped phrase assertion"]
---

# `grep -c` counts lines, so a formatter can break a phrase assertion

## The trap

`grep -c 'stop before its Finish' "$FILE"` counts matching **lines**, not occurrences. Prettier wraps
markdown prose at the column limit, so two occurrences of a phrase can land as one whole line and one
wrapped pair; the count comes back 1 and the test fails for a formatting reason, not a content one.

## The rule

Flatten before asserting on prose you deliberately repeat:
`tr '\n' ' ' < "$FILE" | tr -s ' ' > "$FLAT"`, then `grep -o '…' "$FLAT" | wc -l` (or bats' `lines`
array after `run grep -o …`) for the occurrence count. Any phrase assertion against a markdown file
belongs on the flattened copy.
