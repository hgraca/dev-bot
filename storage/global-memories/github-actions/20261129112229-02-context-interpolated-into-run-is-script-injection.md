---
date: 2026-11-29
keywords: ["github-actions", "script-injection", "expression-interpolation", "env"]
trigger-on: ["github-actions-script-injection", "run-block-interpolation", "event-context-in-run"]
---

## `${{ }}` inside `run:` is string interpolation into a shell — pass the value through `env:` instead

GitHub substitutes `${{ … }}` into the script **before** bash ever parses it, so any context value placed in a `run:` block is shell source, not data. Branch names legally contain `;`, `$`, backticks and `$IFS` — `git branch 'main;id'` succeeds — so `run: git fetch origin ${{ github.event.pull_request.base.ref }}` becomes `git fetch origin main;id`, and `base="${{ … }}"` breaks its own quoting and executes the remainder. Practical impact is bounded while only repo writers can create such a branch (they could merge anyway), but it is free to remove: put the expression in an `env:` entry — at the step or the whole job — and read the shell variable with quotes, `env: BASE: ${{ github.event.pull_request.base.ref || github.event.repository.default_branch }}` then `git fetch origin "${BASE}"`. This is GitHub's documented "script injections" mitigation; the same interpolation into `with:` inputs of an action is a different path and not automatically unsafe.
