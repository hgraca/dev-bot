---
date: 2026-11-18
keywords: ["devbot", "ci", "lint", "prettier"]
aliases: ["main lint is red", "prettier version mismatch in CI"]
trigger-on: ["devbot-ci", "prettier-format-check"]
---

## devbot's `ci.yml` never runs on pushes to `main`, so `main` can be lint-red

`.github/workflows/ci.yml` triggers on pull requests only; a push to `main` runs just the Pages deployment. A commit merged to `main` can therefore leave `make lint` red with nothing surfacing it, and every branch cut from that commit inherits a failing **required** `lint` check. On 2026-11-18 `f3fa5667` added `.agents/memory/latent/learnings/20261117145144-02-rebase-…md` with `*now*` where prettier wants `_now_`; the next PR could not go green until that untouched file was reformatted. Two practical rules: run `make lint` before opening a PR rather than assuming `main` is clean, and reproduce a formatting failure with **CI's pinned** `prettier@3.9.4` (from `ci.yml`) — a newer local prettier can flag or miss differently, and `npx -y prettier@3.9.4` with the Makefile's exact flags (`--parser markdown --print-width 999 --embedded-language-formatting off`) is the only trustworthy reproduction. Note also that `.agents/memory` is gitignored in devbot while some of its files are tracked, so `git add` on a modified note warns about the ignore rule yet still stages it.
