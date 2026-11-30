---
date: 2026-11-29
keywords: ["memory-vault", "prettier", "lint", "commit-memory", "format-hook"]
aliases: ["publishing ignored notes breaks CI", "backlog lint failure"]
see: ["learnings/20261127083518-wrapped-front-matter-list-parses-empty.md"]
---

# A published backlog of previously-ignored notes fails the lint gate

Notes written while `commit_memory` was false were never formatted: the format hook covers files the harness edits, and these were git-ignored, so nothing ever ran prettier over them. Publishing 66 of them in one commit brought them into `make lint`'s scope for the first time, and prettier flagged 16 — enough to fail the required `lint` job on a change that touched no code.

## Run the gate over the batch before committing

Format the batch with the project's own flags and version before the commit that makes it tracked, not after CI rejects it.

- **Match CI's formatter version exactly.** Check the workflow's pin (3.9.4 here) against `prettier --version`; a different major reformats differently and reintroduces the failure.
- **Assert the front matter is byte-identical after `--write`.** Prettier wrapping a `keywords:` list makes it parse empty in the memory engine (see the linked note), so diff the front-matter block before and after rather than trusting the formatter with it.
- **Expect emphasis normalisation** — `*x*` becomes `_x_` — and nothing else; a large structural diff means the batch was never valid Markdown to begin with.

## Generalise

Any publish step that makes git-ignored files tracked (a vault backlog, a generated tree, vendored docs) inherits every gate that only runs on tracked files. Run those gates locally first, or the commit that publishes is the first build that has ever seen the files.
