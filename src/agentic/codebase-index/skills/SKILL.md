---
name: devbot:codebase-index
description: "Use when finding code by structure or meaning. Triggers on 'who calls this function', 'how do these parts connect', 'what does this diff affect'."
---

# Codebase Index

Find code by meaning and by structure — without naming an engine.

One vocabulary answers on whichever code engine the project has selected
(`codebase_index_provider` in `.devbot.global.jsonc`). Exactly one engine is
wired at a time, and its identity is an implementation detail: **use these verbs
and never an engine-specific tool name.** An instruction that names one engine's
tools is wrong on half the machines.

## Verbs

| Verb                              | Answers                                                     |
| --------------------------------- | ----------------------------------------------------------- |
| `reindex-codebase`                | Rebuild or refresh this checkout's index, incrementally     |
| `search-codebase <query>`         | Find files, symbols or definitions by describing the intent |
| `read-codebase-symbol <symbol>`   | The authoritative definition body of one symbol             |
| `trace-codebase-calls <symbol>`   | Callers and callees around a symbol, to a depth             |
| `report-codebase-status`          | Index health: coverage, node counts, freshness              |
| `detect-codebase-changes`         | A change mapped to its blast radius                         |
| `summarize-codebase-architecture` | Languages, packages, entry points, hotspots, clusters       |
| `query-codebase-graph <cypher>`   | Read-only multi-hop graph queries                           |

Every verb takes `--project <dir>` (default: the working directory).

## Capability, not failure

The two engines do not carry identical features. A verb the selected engine
cannot serve returns a structured envelope — never an error:

```json
{ "status": "unsupported", "verb": "...", "provider": "...", "reason": "..." }
```

Treat that as an answer: the capability is absent on this machine. Do not
rephrase the question, and do not reach for another engine.

| Verb                              | `codebase-memory` (default) | `opencodebase-index`   |
| --------------------------------- | --------------------------- | ---------------------- |
| `reindex-codebase`                | yes                         | yes                    |
| `search-codebase`                 | yes                         | yes                    |
| `read-codebase-symbol`            | yes                         | yes                    |
| `trace-codebase-calls`            | yes                         | callers / callees only |
| `report-codebase-status`          | yes                         | yes                    |
| `detect-codebase-changes`         | yes                         | working tree only      |
| `summarize-codebase-architecture` | yes                         | unsupported            |
| `query-codebase-graph`            | yes                         | unsupported            |

## Indexing

- **Run `reindex-codebase` at session start** on an unfamiliar or stale
  checkout, and after a large edit. The default engine also re-primes on an
  agent-run `git commit`.
- **A worktree has its own index** — one per checkout path, in the engine's
  store, so two sessions in different worktrees never see each other's graph.
  Creating a worktree primes it in the background; if a query comes back empty,
  run `reindex-codebase` before concluding the code is not there.
- The engine indexes `<checkout>/src` or `<checkout>/app`, whichever exists —
  never a whole repository root, which the default engine refuses as too broad.

## Polyrepo sessions

Index and query the **owning project** of the files in play — never the polyrepo
root, which has no code index of its own:

```bash
devbot tool project-for-path <path>       # resolve the owner
devbot tool search-codebase "retry policy" --project <owner>
```

A cold start primes only the checkout it ran in. Index a child explicitly before
querying it, and attribute results to the project they came from.

## Engine escape hatch

Each engine also exposes its own richer MCP tools (graph queries on the default
engine; embedding-class search on the other). Use them only when a facade verb
has no equivalent for the capability you need — and expect them to disappear
when the engine selection changes.
