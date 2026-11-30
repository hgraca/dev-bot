---
date: 2026-11-19
keywords: ["dev-bot suite", "worktree", "test fixtures", "gitignored"]
---

# dev-bot's suite in a worktree needs the CI fixtures, not just DEV_BOT_ROOT

## What happens

`make test` in a fresh worktree fails ~19 tests for reasons that look like regressions and are
not. Three separate gitignored prerequisites are missing, each failing a different set:

- `.devbot.global.jsonc` — `bin/tests/commands_tests.bats` and
  `src/tools/devbot-cli/tests/devbot_tests.bats` copy it in `setup()`; without it 16 tests error
  with `cp: cannot stat`.
- `.env` — `bin/tests/compose_fragments_tests.bats` runs `docker compose config` against the real
  compose files, and compose aborts with `env file …/.env not found`; 5 tests fail.
- the `.agents` farm — `devbot list tools` scans `.agents/tools`, so with no farm the table comes
  back empty and the assertion fails.

CI does exactly this in its "Prepare test fixtures" step: `cp .devbot.global.dist.jsonc
.devbot.global.jsonc`, `touch .env`, then `bash src/tools/devbot-cli/init.sh "$GITHUB_WORKSPACE"`.
Reproduce it locally in the worktree before reading any failure as a defect. Pair it with
`env -u DEV_BOT_ROOT` (see `learnings/20261024001641-dev-bot-suite-in-a-worktree-needs-dev-bot-root.md`)
or two memory tests fail in the opposite direction.

## Why it is worth knowing

The failures are indistinguishable from real ones at a glance — they name `.devbot.global.jsonc`,
`.env`, or an empty table, never "you forgot to seed fixtures". Two agents' suites running
concurrently make it worse: unrelated timing tests (`up: kills a TERM-ignoring descendant`, the
PHP provisioning test) flake under load and pass in isolation, so the cheap explanation is a
regression. Seed first, then re-run anything suspicious alone before believing it.
