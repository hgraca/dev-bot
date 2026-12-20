---
date: 2026-12-17
keywords: ["polyrepo", "workspace.type", "resolve_setting", "git-report"]
aliases: ["polyrepo root detection", "inherited workspace type"]
---

## A polyrepo root is the checkout that declares the type locally

A tool that decides "am I running at a polyrepo root" (git-report's Child Repositories summary) must read `workspace.type` from the checkout's **own** `.devbot.project.jsonc` — not the effective value `resolve_project.resolve_setting` returns, which falls back to the global config. A global `workspace.type: "polyrepo"` is inherited by every registered project without a local override, so the effective value marks each child as a polyrepo too; a child session would then render the container and its siblings as its own children. Where the effective type is needed for reporting (project-for-path), keep `resolve_setting`; where the type selects root behaviour, require the local declaration. 2026-12-17, git-report polyrepo child summary (PR #365).
