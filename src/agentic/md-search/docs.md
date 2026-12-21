---
title: "md-search"
description: "Semantic markdown search over a local SQLite vector index with integrated local embeddings — no Ollama, no GPU, no embedding server."
skills: ["md-search"]
---

Find relevant markdown content by meaning, not just exact keywords — semantic
search over the agent memory vault (and any markdown corpus), backed by a
portable SQLite vector index and an in-process ONNX MiniLM model.

## What it does

- **Semantic indexing**: chunks markdown files and embeds them with the pinned
  local `Xenova/all-MiniLM-L6-v2` q8 model (~24 MB, downloaded once to the
  user cache); no Ollama, LM Studio, Python, or embedding server required
- **Portable SQLite vector index**: one `.db` per corpus, incremental and
  change-detected (added / modified / deleted files are reconciled)
- **Reranking**: `--rerank` reorders results with the local ms-marco MiniLM
  cross-encoder (predownloaded at install)
- **JSON output**: `md-search search -o json` returns source, file, line range
  and similarity score for agents

## How agents use it

The canonical memory-search route is **`search-memories`** — it scopes to the
current project vault + the shared global store + any configured custom
collection, and swaps engines transparently. md-search's native CLI is for
operators and the memory lifecycle scripts.

## Engine

Powered by the `md-search` npm package (requires the Bun runtime). Installed
by the md-search module (`devbot install`), which predownloads the embedding
model and the reranker model, and used by the memory module's lifecycle;
`devbot init`/`reinit` installs the CLI when missing and warms both models
through md-search, so a fresh checkout builds its indexes without a separate
install step. md-search has no MCP server — the memory tooling runs its CLI.

Indexes are written to gitignored locations:

| Corpus                                   | Docs root                                 | Index file                                                      |
| ---------------------------------------- | ----------------------------------------- | --------------------------------------------------------------- |
| Project latent corpus (per project)      | `<project>/.agents/memory/latent`         | `${DEV_BOT_ROOT}/storage/.md-search/projects/<project>.db`      |
| Shared global store (one, under dev-bot) | `${DEV_BOT_ROOT}/storage/global-memories` | `${DEV_BOT_ROOT}/storage/.md-search/index.db`                   |
| Custom collection (per corpus path)      | the configured `path`                     | `${DEV_BOT_ROOT}/storage/.md-search/collections/<path-hash>.db` |

`<project>` is the registered project's directory name — with a path digest
appended when two registered projects share that name, and for a linked
worktree, whose own vault checkout gets its own index. An overridden
`memory_collections.global.path` gets its own index under `collections/`. An
older install's in-checkout `<project>/.md-search` is removed by init.

## Selecting the engine

This module is one of three interchangeable memory-search engines. Which one
is active is set by `memory_search_provider` in `.devbot.global.jsonc` (see
[Configuration](/configuration)):

| Provider    | Engine                                                               |
| ----------- | -------------------------------------------------------------------- |
| `md-search` | Semantic local-embedding search over a SQLite vector index (default) |
| `mdctx`     | Zero-ML keyword BM25 over a flat git-diffable index                  |
| `qmd`       | BM25 keyword search over registered collections (no models)          |

The three are mutually exclusive — flip the key, run `devbot reinit`, and only
the selected engine is wired.

## Known limits

- **Bun runtime required**: the package runs on Bun, not Node.
- **First use downloads the models**: ~24 MB embedding MiniLM and ~23 MiB
  reranker cross-encoder; both are predownloaded at install/init.
- **Model changes need a forced rebuild**: after changing the embedding model,
  run `md-search index <corpus> --force --db-path <index>` for each index.
- **No symlink following**: each real corpus needs its own index (the shared
  store and each project vault are indexed separately).
- **Semantic scores are not keyword BM25 scores**: `search-memories` keeps its
  project-first ranking so a small project vault is never buried by the global
  store.

## Configuration

No project configuration is required for the built-in project and global
indexes. Add a custom corpus under `memory_collections` (project or global
config) and reindex builds its shared index under
`storage/.md-search/collections/`.

## See also

- [mdctx](/modules/agentic/mdctx) — the sibling keyword engine
- [QMD](/modules/agentic/qmd) — the sibling BM25 engine
- [Configuration](/configuration) — `memory_search_provider` and
  `memory_collections`
