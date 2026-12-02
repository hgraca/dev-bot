---
date: 2026-12-01
keywords: ["memory-index", "freshness-record", "reindex", "ensure"]
aliases:
  [
    "false current index",
    "scoped build stamps whole record",
    "collection_fingerprints",
  ]
---

# A freshness record that describes more than the build did makes `--ensure` lie

`reindex-passive-memories.sh` wrote one record: `branch`, `tree_sha`, `corpus_fingerprint` (the project vault) and `collections_fingerprint` (the _set_ of collections). `search-memories` treats that record as the only freshness gate — a matching record means "current", so no rebuild.

That makes any _scoped_ build wrong in one direction only, and silently: build the global store alone and the record still gets the project vault's fingerprint as it is _now_, so a project vault that changed out-of-band (a `git pull`, a note moved between collections) is vouched for by an index nobody rebuilt. `--ensure` answers `current`; the index is stale until the next full build. The reviewer's reproduction was a pull plus one global write.

The fix is to make the record describe what was built: `collection_fingerprints` maps each row's identity — `(physical, index)`, the pair the row dedupe already uses, never the name alone — to the corpus fingerprint sampled _before_ that row's build. A passive trigger then rebuilds only the collection holding the edited file (the measured cost was 1,599 files per note write), a row it did not touch keeps a fingerprint that still matches, and an `--ensure` that finds a real mismatch rebuilds every row. Two traps to keep: sample the fingerprint **before** the engine runs (a file changing mid-build would otherwise be recorded as covered), and record fingerprints in _every_ engine path — the qmd branch builds the whole set in one `update`, so a run that succeeded has built them all.

**Guard:** any change that scopes a build must be accompanied by a test asserting that the record does _not_ cover the unbuilt row — a build-call assertion alone passes while the record claims the stale index is current.
