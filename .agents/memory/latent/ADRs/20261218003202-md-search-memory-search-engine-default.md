---
date: 2026-12-18
keywords:
  ["md-search", "memory_search_provider", "engine swap", "search-memories", "semantic search"]
see:
  [
    "ADRs/20260907140000-mdctx-memory-search-engine-swap.md",
    "ADRs/20260913072905-qmd-bm25-only-no-model-downloads.md",
  ]
---

## md-search memory-search engine and default provider

dev-bot gained a third memory-search engine, `md-search` (npm package `md-search`,
Bun runtime, local ONNX MiniLM embeddings over a per-corpus SQLite vector index), as
the agentic module `src/agentic/md-search`. `memory_search_provider` now accepts
`md-search | mdctx | qmd` and defaults to `md-search`; the three engine modules are
mutually exclusive (`module_gate.py` and the claude hook append the two non-selected
engines to the disabled set), and existing managed installs keep their pinned value
because config reconciliation never overwrites an existing key. Each corpus owns one
SQLite index (`<project>/.md-search/index.db`, `${DEV_BOT_ROOT}/storage/.md-search/index.db`,
custom collections under `storage/.md-search/collections/<hash>.db`); the agent route
stays `search-memories`, which invokes `md-search search <q> -o json -k N -l N --db-path <db>`
(the CLI has no `--json`, and `-l` may not exceed `-k`). The module is CLI-only (no
MCP server), its `pre.sh` provisions Bun via `_devbot_ensure_bun`, and an index
completeness check in `reindex-passive-memories.sh` validates with SQLite `quick_check`
plus the md-search schema tables; a damaged index is removed before rebuilding.
`DEVBOT_MEMORY_SEARCH_PROVIDER` is honoured with the same precedence by the bash
lifecycle, `memory_collections.py` and `search-memories.py`.
