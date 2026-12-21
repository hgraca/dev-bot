---
name: devbot:md-search
description: "Use when you need to understand or maintain the md-search memory-search index. Triggers on 'md-search', 'memory index', 'semantic memory search'."
---

# md-search — Semantic Markdown Search (engine reference)

md-search is one of the three memory-search engines dev-bot can use, and the
default: it is active unless `memory_search_provider` in `.devbot.global.jsonc`
names `"mdctx"` or `"qmd"`. It builds a portable SQLite vector index with an
integrated local ONNX MiniLM model (no Ollama, no GPU, no embedding server).

> **Agents do not invoke md-search directly for memory recall.** Memory search
> goes through the **`search-memories`** tool (see `devbot:search-memory`) — it
> scopes to the current project vault, the shared global store, and any
> configured custom collection, and routes to the engine selected by
> `memory_search_provider`. This skill is a reference for the engine, not an
> invocation guide.

## What the memory module runs

| Step                  | Command                                                                   | When                         |
| --------------------- | ------------------------------------------------------------------------- | ---------------------------- |
| Build / refresh index | `md-search index <corpus> --db-path <index>`                              | init, update, memory reindex |
| Search                | `md-search search "<query>" -o json -k <n> -l <n> --rerank --db-path <i>` | `search-memories`            |

`search-memories` passes a widened `-k` candidate pool (4× the requested limit,
minimum 20, capped at 200 but never below the requested limit) and sets `-l` to
the requested limit, so `--rerank` can promote candidates; md-search rejects
`-l` greater than `-k`. `--rerank` reorders the hits with the local MiniLM
cross-encoder.

There is **no `md-search init`** in dev-bot's lifecycle — it writes a project
config file into the checkout, and dev-bot owns registration itself. `devbot
init`/`reinit` installs/upgrades the CLI when needed and warms the embedding and
reranker models through md-search before building any index — cached models
short-circuit their verification, missing ones are downloaded (~47 MiB total).

## Index homes

Each corpus gets its own SQLite index (md-search does not follow symlinks):

| Corpus                                   | Docs root                                 | Index file                                                      |
| ---------------------------------------- | ----------------------------------------- | --------------------------------------------------------------- |
| Project latent corpus (per project)      | `<project>/<devbot-dir>/memory/latent`    | `${DEV_BOT_ROOT}/storage/.md-search/projects/<project>.db`      |
| Shared global store (one, under dev-bot) | `${DEV_BOT_ROOT}/storage/global-memories` | `${DEV_BOT_ROOT}/storage/.md-search/index.db`                   |
| Custom collection (per corpus path)      | the configured `path`                     | `${DEV_BOT_ROOT}/storage/.md-search/collections/<path-hash>.db` |

`<project>` is the registered project's directory name; a linked worktree and
a duplicate registered basename each get a path-digest suffix.

An overridden `memory_collections.global.path` gets its own index under
`collections/`. All index homes are gitignored.

## Model and runtime

- **Runtime**: Bun. The package runs its native ONNX runtime in-process.
- **Models**: the pinned ~24 MB MiniLM q8 embedding model and the ~23 MiB
  ms-marco MiniLM reranker are cached under `$XDG_CACHE_HOME/md-search/models`
  (or `~/.cache/md-search/models`). `install.sh` predownloads both; init warms
  them too so searches work offline.
- **No configuration required**: the integrated local model is the default.
  `~/.config/md-search/config.yaml` may override it for a user. After a model
  change, md-search refuses the old vector space; rebuild each index with
  `md-search index <corpus> --force --db-path <index>` (or delete the db) before
  reindexing.
- **Semantic results**: scores are similarity values (higher is better), so a
  `semantic` flag on a `memory_collections` entry is inherently satisfied under
  this engine.
- **Human / script CLI**: run `md-search` directly for diagnostics
  (`md-search status --db-path <index>`).
