---
date: 2026-12-14
keywords: ["javascript", "node", "node:test", "testing"]
aliases: ["node --test", "Cannot find module test directory"]
trigger-on: ["node-test-runner-arguments"]
---

## `node --test <directory>` fails on Node 24 — pass the files instead

`node --test test/` works on Node 26 (it discovers tests in the directory) but on Node 24.22.3 the directory is treated as a module path and the run fails with `Error: Cannot find module '/…/test'` — one failing "test" per directory passed. A local checkout on a newer Node therefore hides that the same command fails on the LTS used by GitHub runners. Pass explicit shell-expanded globs instead — `node --test test/*.test.js …` — which every `--test`-capable Node accepts. Also bump `actions/setup-node` to a version whose runtime is not deprecated (v4 still targets Node 20).
