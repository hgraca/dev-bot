---
date: 2026-11-30
keywords: ["shell", "bash", "set -u", "arrays", "pipefail"]
trigger-on: ["bash-empty-array-expansion", "set-u-array"]
---

## bash before 4.4 aborts on `"${arr[@]}"` when the array is empty under `set -u`

Under `set -u`, expanding an empty array with `"${arr[@]}"` is an unbound-variable error on bash 3.2,
4.0, 4.2 and 4.3 — the script exits, and under `set -e` the failure lands wherever it happens to be
reached. Measured on docker `bash:3.2`, `4.0` and `4.3`: `arr[@]: unbound variable`; bash 4.4 and
later return normally. `${#arr[@]}` is safe everywhere (0), so the count is the portable guard.

The failure mode is nasty when the expansion is a function *call argument*: the abort happens before
the function's own "nothing to do" early return, so a helper that handles empty input perfectly still
never runs. In a multi-step command it also leaves partial state — a worktree registered but never
finished, and a retry that refuses because the path now exists.

Guard the call site, not just the callee:

```sh
[[ "${#arr[@]}" -gt 0 ]] || return 0
some_helper "${arr[@]}"
```

The `"${arr[@]+"${arr[@]}"}"` form is equivalent where the repo already uses it; either way, a bare
`"${arr[@]}"` on a possibly-empty array is the shape to grep for when a script runs below bash 4.4
(dev-bot's own floor is 5.2, so only scripts outside it are exposed).
