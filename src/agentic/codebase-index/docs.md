---
title: "Codebase Index"
description: "One code-search vocabulary over swappable engines — query, trace, and reindex without naming an engine."
skills: ["codebase-index"]
tools: ["reindex-codebase", "search-codebase", "read-codebase-symbol", "trace-codebase-calls", "report-codebase-status", "detect-codebase-changes", "summarize-codebase-architecture", "query-codebase-graph"]
---

Find code by describing what it does, or by asking who calls what — through one
vocabulary that works on whichever engine the project selected.

## What it does

- **One surface, two engines** — the facade answers on the selected engine and
  returns a structured `unsupported` envelope for a capability that engine lacks
- **Search and locate** — find code by meaning, then read the authoritative
  definition of the symbol you found
- **Trace structure** — callers and callees around a symbol, and the blast radius
  of a change
- **Stay indexed** — one `reindex-codebase` verb, whatever engine is behind it

An agent never names an engine. `codebase_index_provider` in
`.devbot.global.jsonc` decides which one is wired, and making the other an
implementation detail is the whole point of this module.

## Verbs

| Verb                              | Answers                                       |
| --------------------------------- | --------------------------------------------- |
| `reindex-codebase`                | Rebuild or refresh this checkout's index      |
| `search-codebase <query>`         | Find files, symbols or definitions by meaning |
| `read-codebase-symbol <symbol>`   | The definition body of one symbol             |
| `trace-codebase-calls <symbol>`   | Callers and callees around a symbol           |
| `report-codebase-status`          | Index health and coverage                     |
| `detect-codebase-changes`         | A change mapped to its blast radius           |
| `summarize-codebase-architecture` | Languages, packages, entry points, hotspots   |
| `query-codebase-graph <cypher>`   | Read-only multi-hop graph queries             |

Every verb takes `--project <dir|name>` — a directory, or a registered project name from `.devbot.global.jsonc` `projects` (matched by last folder name) — defaulting to the working directory.

## Scoping — workspaces and workflows

- **Polyrepo** — index and query the owning project of the files in play
  (`devbot tool project-for-path <path>`), never the polyrepo root.
- **Worktrees (the default workflow)** — one index per checkout path. Two
  sessions in different worktrees cannot see each other's graph, and creating a
  worktree primes it in the background rather than copying the main checkout's
  index.
- **Trunk** — the single checkout is indexed once and refreshed incrementally.

## Selecting the engine

| Provider             | Engine                                                          |
| -------------------- | --------------------------------------------------------------- |
| `codebase-memory`    | Tree-sitter knowledge graph, native binary, no Ollama (default) |
| `opencodebase-index` | Ollama `nomic-embed-text` embeddings                            |

The two are mutually exclusive: whichever is not selected is disabled
automatically, so exactly one is wired. See
[Configuration](/configuration#codebase_index_provider).

## See also

- [Codebase Memory](/modules/agentic/codebase-memory) — the default engine
- [Opencodebase Index](/modules/agentic/opencodebase-index) — the embeddings engine
- [Polyrepo sessions](/polyrepo-sessions) — how modules scope themselves to the owning project
- [Graphify](/modules/agentic/graphify) — structural knowledge graph of the toolkit itself
