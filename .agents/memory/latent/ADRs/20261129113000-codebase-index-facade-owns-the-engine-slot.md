---
title: "The codebase-index facade owns the engine slot"
date: 2026-11-29
status: accepted
supersedes: 20260923121000-codebase-index-shared-slot-name-is-deliberate
tags: [adr, codebase-index, codebase-memory, opencodebase-index, skills]
---

## Context

Two code engines — the Ollama embeddings index and the tree-sitter knowledge
graph — were interchangeable from the start, selected by
`codebase_index_provider`. They were wired as **two peer modules that shared one
skill name**: both `src/agentic/codebase-index/skills/SKILL.md` and
`src/agentic/codebase-memory/skills/SKILL.md` declared `name:
devbot:codebase-index`, so exactly one would answer after the disabled set was
computed. Learning `20260923121000` recorded that duplication as deliberate.

It bought one thing: an instruction saying "use `devbot:codebase-index`" resolved
on either engine. It did not buy a shared **vocabulary** — the skills named
engine-specific MCP tools (`codebase_search`, `codebase_peek`, `call_graph`
against `search_graph`, `trace_path`, `get_code_snippet`), so any instruction
that named a tool was wrong on half the machines (learning `20260925083224`).

## Decision

The `codebase-index` module is a **facade**, and the engines are implementation
details behind it.

- The facade owns the only skill, `devbot:codebase-index`. The engine modules
  ship **no skill**; their operational knowledge lives in their own `docs.md`.
- The facade exposes engine-agnostic verbs — `reindex-codebase`,
  `search-codebase`, `read-codebase-symbol`, `trace-codebase-calls`,
  `report-codebase-status`, `detect-codebase-changes`,
  `summarize-codebase-architecture`, `query-codebase-graph` — each mapping onto
  the selected engine's own surface.
- A verb the selected engine cannot serve returns a structured `unsupported`
  envelope, never an error and never an emulation. The tool exits **0**: the
  MCP runner converts any non-zero exit into a tool error, so a distinct exit
  code would have turned the envelope into the very failure it replaces. The
  payload's `status` is the discriminator, and an instruction written against
  the facade stays valid across a flip.
- Like the `memory` facade, the module declares **no `mcp.json`** — its tools are
  served through `tools-mcp`. The engines keep their own MCP servers, which is
  the transport, not the vocabulary.

The Ollama engine module is renamed `opencodebase-index`, because `codebase-index`
now names the facade.

## Consequences

- One vocabulary to teach an agent, and one place to add a verb.
- The facade is the contract: a new engine implements the verbs or answers
  `unsupported`. Adding a verb is one dispatch branch and one shim.
- **Selection is the only switch.** Neither the shipped dist config nor the
  1.26.0 migration writes an explicit `modules` entry for the engine: the module
  gate treats an explicit value as authoritative, so a written `false` would
  disable a machine that later pins this key. The provider's default already
  leaves the engine off.
- Engine-specific richness (Cypher traversal, architecture summaries, embedding
  similarity) is reachable but no longer part of the taught vocabulary.
- `find-codebase-similar` has no home in the facade: the embeddings engine offers
  it only over MCP and the graph engine has no equivalent, so it is left to the
  escape hatch rather than given a verb that answers `unsupported` on the
  default engine.
- The shared-slot duplication learning is superseded: two skills must not claim
  one name again.
