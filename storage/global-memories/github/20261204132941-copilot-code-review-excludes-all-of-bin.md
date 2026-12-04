---
date: 2026-12-04
keywords: ["github", "copilot", "code review", "pull request", "bin"]
aliases: ["copilot wasn't able to review any files", "review excluded files", "bin exclusion"]
trigger-on: ["copilot-code-review", "pull-request-review"]
---

## Copilot code review silently skips every file under `**/bin/**`

Copilot's default exclusion list contains the pattern `**/bin/**/*` (only Rust `*.rs` and SAP Hybris files under that path are reviewed). A pull request whose changes all live under `bin/` therefore gets no review at all: every request returns the review body "Copilot wasn't able to review any files in this pull request. Check if the Files changed … are included in default exclusions" — with state `COMMENTED`, which a naive loop reads as "review arrived with findings". Six requests produced the same answer on GET-E/dev-bot PR #282 (`bin/up.sh` + `bin/tests/*.bats`), while sibling PRs touching `src/` were reviewed normally, which is what made it look transient. Do not re-request: read the review body for the exclusion sentence, treat the PR as unreviewable by that bot, and use a human or a second reviewer — a required `no-fixup`-style check cannot cover this, since nothing fails, the review is simply empty.
