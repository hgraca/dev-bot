---
date: 2026-12-21
keywords: ["memory-index", "storage", "md-search", "mdctx", "worktree"]
see: ["ADRs/20260919120352-branch-aware-memory-index.md"]
supersedes: ["ADRs/20260919120352-branch-aware-memory-index.md"]
---

## Project memory indexes live in dev-bot storage

A project's memory index moved out of its checkout into `${DEV_BOT_ROOT}/storage/.md-search/projects/<project>.db` (mdctx: `storage/.mdctx/projects/<project>.json`), with the branch record beside it (`<project>.record.json`); the shared global index (`storage/.md-search/index.db`) and custom collections (`collections/<path-hash>.*`) keep their layout. `<project>` is the registered project's basename, suffixed with a path digest when two registered projects share the basename or for a linked worktree (its `.git` is a file), so different vaults never share one index or record. `resolve_project` and `memory_collections` (`project_index_path`, `_project_basename`) own the derivation; `search-memories`, `reindex-passive-memories.sh` (including its resolver-less fallback), the md-search/mdctx `init.sh` scripts and the qmd record reader use it. `init` sweeps a legacy in-checkout `.md-search`/`.mdctx` — only the generated index file, the directory only when that empties it — plus its `.git/info/exclude` section, and a child's reindex log and prune marker are written under the governing project's `<devbot_dir>/logs`. The branch record stays shared per index, so the last checkout to build owns the root `_previous_project_collection_path` vouches for.
