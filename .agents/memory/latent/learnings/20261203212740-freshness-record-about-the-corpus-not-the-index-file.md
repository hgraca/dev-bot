---
date: 2026-12-03
keywords: ["memory-index", "freshness-record", "context-index", "atomic-publish"]
aliases: ["record vouches for a truncated index", "cold index after restart"]
see: ["learnings/20261201170300-memory-freshness-record-must-be-per-collection.md"]
---

# A freshness record about the corpus cannot vouch for the index file

`memory-index-branch.json` compares branch, vault tree sha and per-collection corpus fingerprints. Everything it describes is an **input** to the build; nothing describes the **output** the search actually reads. So damage that does not change the corpus is invisible to `--ensure`, which answers `current`: a harness restart killing the launch prune mid-build left a truncated `.mdctx/context-index.json`, and `mdctx search` then answered `No matches` (its fallback scans the index's own directory) while the record still said current. That was ARC-1161's "cold window" — the record was right about the corpus and wrong about the file.

Two halves fix it, and they are cheap enough not to trade away:

- **Publish atomically.** One `_devbot_mdctx_build` in `src/_shared/functions.sh` builds into `<index>.tmp` beside the destination, seeds it from the current index (mdctx's `-o` file is its incremental cache), drops a planted symlink rather than following it, and renames only on success. Every writer — the engine, `memory/init.sh`, `mdctx/init.sh` — takes the machine-wide index lock and calls it, which is what makes a single shared sibling name safe.
- **Check the artifact.** `_indices_are_complete` refuses `current` unless every row's index parses, has mdctx's shape (`version: 1`, an `entries` map) and a `root` resolving to that row's corpus. Parsability alone is not enough: `mdctx search` rewrites an unreadable index into a valid-but-empty one, and only the root check rejects that. One `json.load` per row, ~10–15 ms for this vault's 290 KB + 972 KB — cheaper than the corpus fingerprint walk it sits beside.

Guard for the future: when a record is the only freshness gate, it must cover every artifact the consumer reads, not just the inputs the producer consumed. A record that describes the corpus is half a record.
