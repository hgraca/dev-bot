---
date: 2026-12-18
keywords: ["memory_search_provider", "tests", "DEV_BOT_ROOT", "worktree", "md-search"]
---

# Engine-specific tests need both a provider pin and a worktree DEV_BOT_ROOT

## Pin the provider

After the default memory-search engine became `md-search`, `src/agentic/mdctx/tests/mdctx_tests.bats`
failed in CI because its index-path assertions resolved `.md-search/index.db` instead of
`.mdctx/context-index.json`. A test that exercises one engine's paths or flags must pin its
engine explicitly: `DEVBOT_MEMORY_SEARCH_PROVIDER=<engine>` for the bash lifecycle and
`SEARCH_MEMORIES_PROVIDER=<engine>` for `search-memories.py` (both are read by the collection
resolver and dispatch). Never rely on the shipped default in an engine-specific test.

## A worktree test can read the main checkout's scripts

Session environments export `DEV_BOT_ROOT` pointing at the main checkout. When a test runs inside a
linked worktree, `functions.sh` resolves helpers (e.g. `src/_shared/memory_collections.py`) through
that `DEV_BOT_ROOT`, so it silently executes the main checkout's older code while the worktree code is
under test — the mdctx test passed locally and only failed in CI. Run worktree tests with
`DEV_BOT_ROOT` set to the worktree (or unset when the tests derive their own root), or verify
`git status` under CI-like env, rather than treating a local green run as proof.
