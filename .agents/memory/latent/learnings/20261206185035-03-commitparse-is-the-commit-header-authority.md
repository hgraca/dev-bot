---
date: 2026-12-06
keywords: ["commitparse", "conventional-commits", "ticket-token", "forensics", "git"]
aliases: ["commit header shape", "TP-123 header", "ticket token in header"]
---

# `forensics/lib/commitparse.py` is the project's commit-header authority

## What it accepts

`src/agentic/forensics/lib/commitparse.py` parses commit subjects with one regex —
`^([a-z]+)(?:\(([^)]*)\))?(?:\s+([A-Z][A-Z0-9]*-\d+))?(!)?:\s*(.+)$` — so the accepted header is
`<type>(<scope>) <TICKET>!: <subject>`, every part after the type optional except the colon. Three
consequences any other header consumer must copy:

- the ticket token (`TP-7041`, `PROJ-1`) sits between the scope and the colon, ahead of the breaking
  mark, so a matcher expecting the colon right after the scope reads a breaking change as a patch;
- the type is **lowercase only** (`[a-z]+` checked against `TYPES`), so `Fix:` and `WIP:` are
  non-conventional, not fix and not feature;
- a ticket-shaped token can be a standard name, and `_TICKET_DENY` (`SHA`, `ISO`, `CVE`, `RFC`,
  `HTTP`, …) exists so `fix: use SHA-256` does not report a ticket.

## Why it matters

The release version resolver (`src/agentic/git/tools/git.sh`, `_CONV_BREAKING` / `_CONV_FEAT`) reads
the same header shape: it shipped without the optional ticket token and Copilot caught the
under-bump on PR #305. Read this parser before writing any matcher over `git log --format=%s`.
