---
date: 2026-11-19
keywords: ["devbot", "worktree", "bats", "fixtures", "DEV_BOT_ROOT"]
aliases: ["worktree suite skips", "seed from the dist fixture"]
---

# Resolving worktree-only test failures: skip with a remedy, or seed from the dist

A full `make test` in a linked worktree reported 10 failures that did not exist in CI. Each was a fixture the worktree could not have — but the right fix differs per fixture, and one class was not a missing file at all.

## Per fixture

- **Root `.env`** (compose merges: ollama declares `env_file: ../../../.env`) — a skip is right; the test cannot fabricate the developer's file. Name the remedy in the message: `cp .env.dist .env`. Note `docker compose config --services` does **not** resolve `env_file`, so only the full `config` / `config --format json` calls need it.
- **`.devbot.global.jsonc`** — seed the throwaway from the **tracked** `.devbot.global.dist.jsonc`, the exact file CI copies. A hand-written `{ "harness": "opencode", "projects": [] }` disables 4 modules where the dist disables 20, so the suite then exercises a module set neither CI nor the main checkout runs.
- **`.agents/tools` farm** (`devbot list tools`) — a skip, naming `devbot init`. The farm is install-generated and a worktree has none.
- **`storage/global-memories`** — this one is **tracked**, so every checkout has it; the failure was that `init.sh` derives the store from `DEV_BOT_ROOT`, which a worktree session inherits from the main checkout. Resolve the _expectation_ the same way (`${DEV_BOT_ROOT:-<checkout root>}/storage/global-memories`) instead of pointing at the checkout root.

## Rule

Before skipping a worktree failure, check whether the fixture is tracked (then the failure is a resolution bug, not a missing file) and whether a tracked `.dist` twin already exists (then seed from it). Skip only what genuinely cannot be reproduced, and put the remedy in the skip text.
