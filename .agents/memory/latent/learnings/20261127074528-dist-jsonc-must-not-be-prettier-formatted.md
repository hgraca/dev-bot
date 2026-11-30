---
date: 2026-11-27
keywords: ["devbot", "prettier", "jsonc", "global-config"]
aliases: ["dist jsonc formatting", "devbot.global.dist.jsonc"]
---

# Never run prettier over `.devbot.global.dist.jsonc`

## The trap

`npx prettier --write .devbot.global.dist.jsonc` rewrites the file in prettier's JSONC style —
trailing commas after every property (`"workflow": "worktrees", // comment`, `"vite": false,`) —
because the shipped file is deliberately written without them. Nothing flags it at edit time: the
repo's `prettier json` check does **not** include that file, so `make lint` stays green.

## What breaks

Two test families read the dist config and broke with `{"blocked":false}` / missing-guard output:
`src/agentic/guards/tests/guards_tests.bats` ("shipped global guards block a direct qmd
invocation") and the init scaffold test. The trailing commas are valid JSONC for
`read_jsonc.py`, but whatever those suites feed the config to is stricter, and the failure reads
like a guards bug rather than a formatting change.

## What to do

Edit the dist config by hand (one line, matching the surrounding style) and never include it in a
`prettier --write` batch. If a batch is unavoidable, `git checkout -- .devbot.global.dist.jsonc`
afterwards and re-apply the intended line — the file's one-line diff is the signal that the
formatting churn was reverted.
