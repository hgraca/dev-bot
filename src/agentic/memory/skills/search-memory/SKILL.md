---
name: devbot:search-memory
description: "Use when you need to recall past decisions, learnings, or solutions before solving a problem."
---

# Search Memory

Use when you need to search memory about passed learnings, decisions, technology, and the codebase relationships, patterns and architecture.

When you need information, use right tool for question type:

| Question type                                  | Tool                                                           |
| ---------------------------------------------- | -------------------------------------------------------------- |
| Reusable lessons (tech-specific)               | Use `search-memories` tool                                     |
| Project-specific lessons                       | Use `search-memories` tool                                     |
| Product decisions + stakeholder answers (PDRs) | Use `search-memories` tool                                     |
| Architectural/technical decisions (ADRs)       | Use `search-memories` tool                                     |
| Memory recall ("did we ever...?")              | Use `search-memories` tool                                     |
| Architecture, relationships, god nodes         | Use `devbot:graphify` skill                                    |
| Code by meaning ("find auth logic")            | Use `search-codebase` (`devbot:codebase-index`, ask naturally) |

`search-memories` covers every recall question — it searches the project memory
tree (`latent/`, `work/`, `thinking/` and `active/`), the shared global store,
and any custom collection configured under `memory_collections`, using the
configured engine (`memory_search_provider`: md-search, mdctx or qmd; default
md-search). md-search is semantic (local embeddings), while mdctx and qmd are
keyword-only (BM25). The ACTIVE engine's skill (`devbot:md-search`,
`devbot:mdctx` or `devbot:qmd`) is linked for engine-specific index
maintenance, not for memory search.

If `search-memories` returns no matches, read the note it appends: `index may be stale
(<reason>)` means the index could not be refreshed, while a bare "no matches" means
the index was current. Do **not** loop reindex → search → reindex. Check
`reindex-memories status`; if a reindex is `in_progress`, wait and re-search once.
Repeated `reindex-memories` calls coalesce into a single job — they don't make
results appear faster. When the index is stale and the question is whether a
note exists, grep `<devbot-dir>/memory` directly: that is the authoritative fallback.

A `WARN: HEAD moved ...` line means the checkout changed during the search. Re-check
the branch (`git status -sb`) before any commit; the memory index refresh must never
decide which branch your work lands on.
