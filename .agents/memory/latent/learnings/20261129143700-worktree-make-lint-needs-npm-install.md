---
date: 2026-11-29
keywords: ["devbot", "worktree", "make lint", "npm install", "typecheck"]
aliases: ["typescript not installed", "make lint in worktree", "node_modules missing"]
see: ["learnings/20261111173202-devbot-worktree-tests-need-ci-seeding.md"]
---

# `make lint` fails in a fresh dev-bot worktree until `npm install` runs there

`make lint` starts with a `typecheck` target that shells out to `tsc`, so a worktree with no `node_modules` stops dead:

```
━━━ Typechecking... ━━━
ERROR: typescript not installed — run npm install
make: *** [Makefile:257: typecheck] Error 1
```

It is not specific to worktrees — this checkout's **main** copy has no `node_modules` either, which is why `worktree.sh create` prints `WARN: create: no node_modules/ in the main checkout — skipping` instead of hard-linking one. Nothing is wrong with the linkage.

## Fix

Run `npm install --no-audit --no-fund` in the worktree once (~30 s, 293 packages), then `make lint` is clean. `node_modules/` is gitignored, so the install never reaches a commit. Note the install scripts warning about `msgpackr-extract` — it does not affect lint, test or the hook tooling.

Prettier resolves without it (it is installed globally here), so `npx --no-install prettier --check` passes on a worktree that cannot typecheck. Do not read that as "lint is fine": `make lint` is the gate, and it includes `tsc`.
