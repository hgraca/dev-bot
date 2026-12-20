---
date: 2026-12-18
keywords: ["md-search", "rerank", "model predownload", "memory_search_provider"]
see: ["ADRs/20261218003202-md-search-memory-search-engine-default.md"]
---

## md-search reranking and model predownload

`search-memories` sends `--rerank` on every md-search query. Because md-search
returns reranked rows while leaving `score` as the embedding cosine similarity,
`_search_scoped_indexes` preserves the engine's result order for md-search
instead of re-sorting by score; `-k` is a widened candidate pool (4× the
requested limit, minimum 20, capped at 200 unless the limit itself exceeds 200)
and `-l` is the requested limit so the reranker has candidates to promote. The
module requires md-search >= 0.4.0 for `--rerank`: install and init provision
Bun and upgrade an older CLI, and prefer the freshly installed Bun copy over a
stale binary earlier on PATH. `md-search/install.sh` and init both warm the
embedding and reranker models by indexing and reranking two tiny temporary notes
through md-search itself (verifying `count >= 2`, parsed with `sed` so the
module keeps its Bun-only runtime requirement), so model download, hash
verification, configured-model handling and cache locking stay owned by
md-search rather than dev-bot hardcoding cache paths.
