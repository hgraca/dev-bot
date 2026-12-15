---
date: 2026-12-14
keywords: ["bun", "typescript", "typecheck", "tsconfig", "devbot"]
---

# bun test strips types — a signature mismatch ships green

`bun test` transpiles without type-checking, and `src/agentic` had no type check in `make lint` (only a herdr hook dir was in `tsconfig.typecheck.json`). A module split passed 350+ tests while `attachSession` kept a five-parameter signature and both callers passed six (the second argument became the literal "ticket", matching no park) and `jirabot.sh` still exec'd a renamed `autobot.ts`. Running strict tsc over the module trees exposed 41 errors (22 pre-existing), three real runtime bugs. The fix: global compiler options in `tsconfig.typecheck.json` with `allowImportingTsExtensions` and `include` covering `src/agentic/jirabot/tools/jirabot`, `src/agentic/slackbot/tools/slackbot` and `src/_shared/autobot`; `make lint` → `make typecheck` now runs it. Ad-hoc check: `bun x tsc --noEmit --strict --skipLibCheck --target es2022 --module esnext --moduleResolution bundler --allowImportingTsExtensions --types node,bun-types <files>`.
