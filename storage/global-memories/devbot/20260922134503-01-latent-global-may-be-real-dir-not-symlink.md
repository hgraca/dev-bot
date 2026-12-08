---
date: 2026-09-22
keywords: ["devbot", "memory", "latent-global", "symlink"]
trigger-on: ["devbot-latent-global-symlink", "global-memory-write"]
---

## `latent/global` can be a real directory instead of the documented symlink to the global store

dev-bot's memory vault documents `.agents/memory/latent/global/` as a symlink to the shipped global knowledge base (`<dev-bot>/storage/global-memories/`), but it can exist as a **real directory**. Symptom: `ls -ld .agents/memory/latent/global` prints `drwx…` and `readlink` returns nothing, and the directory holds far fewer files than `storage/global-memories` (observed 23 vs 661). It stays invisible because `search-memories` still returns global hits — mdctx indexes `storage/global-memories/` directly — while a note written through the documented path lands in the project vault and never reaches the shared store, and the project index silently picks up the stray copies. Before trusting a "global" write, check `readlink` (not just `ls`) and write to `<dev-bot>/storage/global-memories/<tech>/` when the symlink is missing; restore the symlink in the memory scaffolding step and repoint any pre-existing real directory, preserving unique files.
