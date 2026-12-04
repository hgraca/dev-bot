---
date: 2026-12-03
keywords: ["mdctx", "context-index", "atomic-write", "search-fallback"]
aliases: ["mdctx truncates its index in place", "mdctx search rewrites a broken index"]
trigger-on: ["mdctx-build-output", "index-publish"]
---

## mdctx writes its index in place, and a damaged one is silently replaced with an empty one

`mdctx build <dir> -o <index>` truncates the destination to zero bytes and streams the JSON into it — the inode is unchanged across rebuilds — so a build killed mid-write leaves a truncated index rather than a missing one. Worse, `mdctx search -i <index>` on an index it cannot parse falls back to scanning `dirname(<index>)` (not the corpus the index was built from) and **writes that fallback back over the index**: a 45-byte truncated file became a 96-byte `{"version":1,"root":".","entries":{}}`. Two consequences: a damaged index reads as `No matches` whenever the index sits in its own directory (e.g. `<project>/.mdctx/`, which holds no notes), and any freshness check that only parses the file will vouch for that empty index indefinitely. Publish beside the destination and rename (`mdctx build <dir> -o <index>.tmp && mv`), seed the sibling from the current index to keep the incremental hash reuse (`-o` is the cache — an unseeded rebuild re-reads every file), and validate `version`, `entries` and `root` before treating an index as current: `root` is recorded relative to the index file's directory, so a build must keep the sibling in that directory or the recorded root changes. Never point a build at the live index, and never trust a JSON index just because it parses.
