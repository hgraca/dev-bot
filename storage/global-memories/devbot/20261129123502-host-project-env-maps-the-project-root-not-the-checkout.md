---
date: 2026-11-29
keywords: ["devbot", "CODEBASE_MEMORY_HOST_PROJECT", "worktree", "container"]
trigger-on: ["codebase-memory-container-path"]
---

## `CODEBASE_MEMORY_HOST_PROJECT` maps the project root, not any checkout

The variable carries the host path of the **project root**, so translating a path by substituting it wholesale targets the main checkout for anything nested — a linked worktree under `.agents/worktrees/<slug>` would be primed and queried against the main index. Mirror `index-project.sh`: find the local project root (nearest ancestor with `.devbot.project.jsonc`) and append the requested path's relative suffix to the host root. The two checkouts then keep separate indexes, which is the whole point.
