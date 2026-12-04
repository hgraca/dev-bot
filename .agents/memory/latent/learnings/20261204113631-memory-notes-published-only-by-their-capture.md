---
date: 2026-12-04
keywords: ["memory-residue", "commit-memories", "unpublished-notes", "wrap-up"]
aliases: ["orphan memory notes", "leftover vault edits"]
---

# A memory note is published only by the capture that wrote it — everything else accumulates

`devbot:commit-memories` takes "the files the capture created or modified, never the whole vault",
deliberately: a shared checkout must not have another session's work swept into a memory commit. The
consequence is that a note written by a session that never finished its wrap-up stays dirty in the
checkout forever — no later capture selects it, and nothing reports it. Seven notes from the 3 Dec
boot refactor sat unpublished for a day this way, invisible to `git status` reading eyes that expect a
clean default branch.

`memory-residue` (ARC-1166) closes it: every wrap-up sweeps each owner repository and classifies each
dirty vault path as `orphan` (no ref holds the content), `pending` (an open memories pull request
holds it) or `landed` (the default branch has it). Orphans join the capture's publish set under the
same `commit_memory` and `ignore` gates; the rest are reported.

The design rule the tool settled on, after eight review rounds: **`orphan` is emitted only when every
signal was read** — base ref, PR listing, memories branches, index, each object. An unreadable input
yields `unknown`, which the publisher never touches. A classifier whose "publish this" answer is
derived from a failed read will republish work that already exists.
