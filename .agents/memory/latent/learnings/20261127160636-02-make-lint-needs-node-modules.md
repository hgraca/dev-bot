---
date: 2026-11-27
keywords: ["devbot", "make", "typecheck", "node_modules", "lint"]
aliases: ["typescript not installed", "make lint fails", "npm install required"]
---

# `make lint` and `make typecheck` need a local `node_modules`

## The trap

`make lint` depends on `typecheck`, whose first act is to require `node_modules/.bin/tsc` and fail
with `ERROR: typescript not installed — run npm install` otherwise. A checkout with no
`node_modules` therefore cannot lint at all — the failure comes from the typecheck prelude, before
shellcheck, prettier or `py_compile` run, and it happens identically on a clean `main`, so it reads
as a broken change when it is only an environment gap.

The target typechecks the **opencode-v2 TUI plugin** against pinned host types — an area most changes
do not touch — so `tsc` being globally installed is not enough; the Makefile insists on the local
binary.

## What to do

- Do not `npm install` in a shared checkout to get a lint pass without saying so: it writes
  `node_modules` into the main checkout and the worktree hard-links it.
- For a change that touches no TypeScript the typecheck would cover, run the equivalent checks
  directly with the globally installed binaries (`shellcheck -x --severity=warning`,
  `prettier --check` with the hook's flags, `python3 -m py_compile`), and say in the hand-back that
  `make lint` could not run and why.
- For a change in TS, `bun test <file>` still runs (bun needs no `node_modules` for these tests), so
  the behaviour is verifiable even when the lint target is not.
- CI installs dependencies, so the gap is local-only — a green CI lint job does not mean the local
  target works.
