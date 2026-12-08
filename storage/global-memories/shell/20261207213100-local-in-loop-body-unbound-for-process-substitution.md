---
date: 2026-12-07
keywords: ["shell", "process-substitution", "set-u", "local", "bash"]
trigger-on: ["bash-process-substitution-redirect", "set-u-local-in-loop"]
---

## A `local` inside a `while … done < <(…)` body is unbound for the substitution's redirection

`set -u` aborts a loop like

```bash
while read -r x; do
  local tmp
  tmp="$(mktemp)"
  …
done < <(some_cmd 2>"${tmp}")
```

with `tmp: unbound variable` — bash expands the process substitution's redirections **when the
`while` command starts**, before the first iteration runs, so a `local` declared in the body is not
yet in scope. Under `set -e` the same expression kills the whole script. Declare and assign such
temporaries _above_ the `while`. The failure also silently changes behaviour when the expansion lands
inside a command substitution: the variable reads as empty, the redirect goes elsewhere, and the
error surfaces as a missing file rather than an unbound name.
