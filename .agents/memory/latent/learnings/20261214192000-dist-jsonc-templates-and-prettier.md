---
date: 2026-12-14
keywords: ["prettier", "jsonc", "dist-template", "init.sh", "devbot"]
---

# Prettier JSONC writes break the dist templates and init

`prettier --write` on a `.jsonc` file uses the JSONC parser and **adds trailing commas**; the repo's `make lint` checks `.json`/`.jsonc` with `--parser json --print-width 80`, where trailing commas are illegal, and `src/tools/devbot-cli/init.sh` strips comments with a hand-rolled loop that cannot skip a trailing comma — so `json.loads` fails at line 15 and every CI test slice dies at project init. Re-running prettier as `.jsonc` re-adds them. Keep `.devbot.*.dist.jsonc` free of trailing commas and verify with the exact lint command: `prettier --parser json --print-width 80 --ignore-path /dev/null --check .devbot.global.dist.jsonc`.

Separately: `make lint` does not format TypeScript, so `prettier --write "src/**/*.ts"` reformats dozens of unrelated files with the default 80-col style (47 in one run here) — never run a glob write over TS unless that is the change.
