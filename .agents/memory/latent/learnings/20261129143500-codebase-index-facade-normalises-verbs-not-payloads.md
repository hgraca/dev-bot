---
date: 2026-11-29
keywords: ["codebase-index", "facade", "payload", "engines", "audit"]
aliases: ["facade payload schema", "unsupported envelope", "read-codebase-symbol qualified name"]
see: ["ADRs/20261129113000-codebase-index-facade-owns-the-engine-slot.md"]
---

# The codebase-index facade normalises the vocabulary, not the payload

`src/agentic/codebase-index/tools/codebase-index.py` is a vocabulary layer: every verb maps to the selected engine and `_emit(completed.stdout)` returns that engine's output **verbatim**. So two verbs answering "the same question" return two different shapes, and anything written against one engine's fields false-FAILs - or silently under-checks - the other.

## What each engine actually answers

| verb                     | `codebase-memory` (default)                                | `opencodebase-index`                                                                                          |
| ------------------------ | ---------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| `report-codebase-status` | JSON `status: "ready"`, `nodes`, `edges`, `root_path`      | `cbi status --json`: `indexed`, `indexedChunkCount`, `vectorCount`, `indexPath` — no `status`, no `root_path` |
| `read-codebase-symbol`   | JSON `file_path`, `source`, `callers`, `callees`           | `cbi definition`: a `[1] <type> "name" in <path>:<start>-<end>` header plus a code fence                      |
| engine failure           | `ERROR: gateway unreachable` (HTTP MCP at 127.0.0.1:18504) | `ERROR: the codebase engine failed: …` — there is no gateway                                                  |

`indexPath` is the **store's** location, not the indexed root, and under a global-scope index it sits outside the project legitimately — so a path check on the status answer flags a healthy machine. Provenance belongs to the answers that carry per-result paths (search, definition), not to the status payload.

## The default engine resolves qualified names only

`read-codebase-symbol UNSUPPORTED_REASON` exits 1 with `symbol not found. Use search_graph(name_pattern="...") first to discover the exact qualified_name`. A bare symbol name is a false FAIL: feed it the `qn` the search printed (`<project-slug>.agentic.datasources.render_tools_yaml._engine_for` in this checkout). `search-codebase` on this engine answers BM25 (`search_mode: bm25`) with repo-relative `file` paths under `root_path`, not absolute ones.

## Consequence for tests and audits

Any assertion on a facade verb must state the **property** (a count above zero, a file under the project, a source body) and, when it must be concrete, name both schemas. Asserting `status: "ready"` or a `source` key is a `codebase-memory` assertion wearing an engine-agnostic label — the BLOCKER that `@reviewer` caught in GET-E/dev-bot#246.
