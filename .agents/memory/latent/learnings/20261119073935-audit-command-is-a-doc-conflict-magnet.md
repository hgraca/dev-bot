---
date: 2026-11-19
keywords: ["devbot", "audit", "commands", "merge-conflicts", "review-loop"]
aliases: ["audit.md conflict magnet", "doc PR rebase churn", "force-push handoff"]
---

# The audit command is a doc-conflict magnet; resolve by keeping the superset

`src/tools/devbot-cli/commands/audit.md` §0c (the agent-identity bullets) and §6 (the command bullets) are where most dev-bot instruction PRs land, so parallel work collides there repeatedly. Measured 2026-11-18/19: three PRs merged in sequence — #127 (flat agent farm), #130 (command-id spelling) and #131 (the audit checks) — and each new base re-conflicted the same two regions of that one file.

## What it costs

Every rebase produces a new head, and the guards module blocks the agent's force-push, so each landing costs one human round trip (`git push --force-with-lease=<branch>:<old-sha> origin <new-sha>:<branch>`). #131 needed two such hand-offs, one per merge that landed before it.

## How to resolve

- Keep the **superset**: the newer text already carries both id spellings and both farm layouts, so taking "ours" wholesale loses nothing — check the other PR's hunk is genuinely subsumed before dropping it.
- Never let the rebase quietly reintroduce a reverted line (e.g. #130's branch predated #127 and its diff read as _reverting_ the flat-farm reference).
- Prove the rebase changed no reviewed content: `git diff <reviewed-head> HEAD -- <file>` must be empty. When it is, no fresh Copilot round is needed — CI reruns on push and the prior review still describes the file exactly.
- When several doc PRs target the same instruction file, expect one rebase per merge and batch pushes rather than pre-emptively rebasing on each one.
