---
date: 2026-12-03
keywords: ["make test", "codebase-memory", "mcp gateway", "flaky"]
---

# `make test` red only on codebase-memory is the local gateway starving

`src/_shared/tests/mcp_gateway_tests.bats` and `codebase-memory_tests.bats` talk
to the running `dev-bot-codebase-memory-mcp` container. Under the suite's
parallel jobs (8, and still at 4 on a loaded box) the gateway answers
`initialize` and then returns no tools — `codebase-memory: tools/list returned
no tools` — while the same file passes standalone (15/15) and the failure
reproduces on `main` with the branch's files untouched. The container reports
`running healthy` throughout; the other datasource gateways answer fine.

Recovery: `docker restart dev-bot-codebase-memory-mcp`, wait for its healthcheck
to read `healthy`, then run the file alone to confirm. Do not stop the container
to make the test skip — that games the check.

## Why CI stays green while the local suite is red

The test skips when no gateway container is running, and CI has none. So a red
local `make test` whose only failures are this file — with `make lint` green,
every changed-scope file green, and CI green — is the dev stack, not the branch.
Say so explicitly rather than squashing on an unexplained red.
