---
date: 2026-12-04
keywords: ["bats", "compose", "mock", "test fidelity", "up.sh"]
aliases: ["fixture more permissive than the artifact", "probe test proves nothing"]
---

# A compose mock that skips mandatory interpolation cannot catch the abort it exists to model

`bin/tests/up_is_up_tests.bats` mocks `docker` so `compose config --services` answers from `MOCK_DECLARED`. When the playwright compose file was selected, real compose aborted on the mandatory `PLAYWRIGHT_ROOT` before answering anything — but the mock answered happily, so the two tests asserting "the root is resolved when the stack keeps the module" could pass while the root was never exported. Two rules fell out of PR #282:

## Enforce the mandatory variable in every mocked subcommand

Compose interpolates `${PLAYWRIGHT_ROOT:?}`-style variables for _all_ subcommands, not just `config`. The guard must sit above the outer `case` on `$*` in the mock, so `ps --status running --services` aborts too; placing it inside the `config` branch models a fixture more permissive than the artifact, and a resolve that only reaches the `config` path passes here and fails for real.

## Assert the artifact reached the system, not just that the call succeeded

A probe test whose subject is "the stack selects the playwright compose" was a bare `assert_success`. Breaking selection (`_compose_opts` skipping `playwright/docker-compose.yml`) left all 39 probe tests green, because with the file absent the mock's abort never fires. After `assert_success`, read `${DOCKER_ARGS_FILE}` and assert the file name — the mock records every call for exactly this purpose (`up_is_up_tests.bats:159-165`). Without that line the test proves the root is exported when the file is present, and nothing about whether it is present.
