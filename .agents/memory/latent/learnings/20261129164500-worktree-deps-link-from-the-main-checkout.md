---
date: 2026-11-29
keywords: ["devbot", "worktree", "node_modules", "make lint", "typecheck"]
aliases: ["typescript not installed", "create links node_modules", "fresh worktree lint"]
see: ["learnings/20261129143700-worktree-make-lint-needs-npm-install.md", "learnings/20261111173202-devbot-worktree-tests-need-ci-seeding.md"]
---

# One dependency install in the main checkout links into every new worktree

`worktree.sh create` hard-links the default dependency dirs (`vendor`, `node_modules`) from the main
checkout with `cp -al`, so a worktree shares the main checkout's inodes. When the main checkout has no
`node_modules`, there is nothing to link and the worktree cannot run `make lint`:

```
━━━ Typechecking... ━━━
ERROR: typescript not installed — run npm install
```

## Install once, in the main checkout

`npm install --no-audit --no-fund` in the main checkout (what CI's `lint` job does before
`make lint`) fixes it for that checkout **and** for every worktree created afterwards — verified: a
fresh worktree then runs `tsc`, shellcheck, prettier and py_compile clean with no install of its own.
Installing per worktree also works but has to be repeated on each one, so it is the wrong default.

A worktree created **before** the install does not acquire the link: `create` refuses an existing path
or branch, so that one needs its own install (or `remove` + `git branch -D` + `create`).

## Do not move lint to the main checkout instead

`make -C <main> lint` does not lint a worktree's files: the targets use relative `src/`/`bin/` paths,
and `typecheck` resolves `node_modules/.bin/tsc` plus `tsconfig.typecheck.json` from its own
directory. Running the linters by absolute path covers shellcheck/prettier/py_compile but never
typecheck.

Since ARC-1125 (GET-E/dev-bot#250) `create` says which remedy applies: it advises installing **in this
worktree, or in the main checkout for every later one** only when the checkout declares that dir's
manifest (`package.json` → `node_modules`, `composer.json` → `vendor`), and otherwise reports the dir
as unused and points at `--no-link`.
