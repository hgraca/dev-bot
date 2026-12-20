---
date: 2026-12-18
keywords: ["init", "self-heal", "memory_search_provider", "md-search", "test hermeticity"]
---

# Init self-heal for memory-search engines: lock, PATH, models, tests

`devbot init`/`reinit` now provisions the selected memory-search engine instead
of warning and skipping: `_devbot_ensure_memory_engine_binary` runs the module's
`install.sh` under a cross-process lock (re-checking after the lock and scanning
`~/.local/bin`, Bun's global bin, npm's configured prefix and `/usr/local/bin`),
and `_devbot_ensure_md_search_model` warms the embedding and reranker models by
having `md-search` index and `--rerank`-search two tiny notes. The warm-up
checks the returned `count` (reranker can be skipped when fewer than two
results) and never hardcodes the model cache layout.

Testing lessons: tests that run `devbot init` with the real md-search default
must stub `md-search` or they install packages/download ~47 MiB on CI (that
alone blew the slice time budget); engine-specific tests must exclude host bin
dirs holding a real binary and pin `HOME`/`BUN_INSTALL`; a fake package manager
must write the binary where the installer contract expects it
(`$BUN_INSTALL/bin`). Keep the fast path before probing `npm config get prefix`
/ `bun pm bin -g` — probing on every init slows the whole suite.
