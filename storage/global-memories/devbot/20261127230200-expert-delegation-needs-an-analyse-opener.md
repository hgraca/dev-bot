---
date: 2026-11-27
keywords: ["devbot", "expert-subagent", "delegation", "prompt-format"]
aliases: ["expert rejected my prompt", "prompt_opener_missing", "reviewer subagent missing"]
---

## The `expert` subagent rejects a delegation that does not open with an analytic verb

Delegating to the `expert` subagent with a prompt starting "Review one local commit…" returns at once as `[BLOCKED] prompt_opener_missing`; no analysis happens and the cost is a full round trip. The prompt must open with an imperative — **Analyse**, **Investigate**, **Diagnose** or **Research** — and carry the `## Context`, `## Problem`, `## Constraints` sections the role expects. "Review", "Check" and "Look at" are all refused.

## There may be no `@reviewer` subagent to delegate a review to

The subagent list depends on the harness build: one session offered only `designer`, `expert`, `explore`, `general`, `scout`, `security`, so the assignment-completion review had no reviewer to go to. `expert` is the usable substitute — read-only by contract, and it accepts a review brief under the opener rule above. Check the list before promising the human a `@reviewer` pass, and say which agent actually ran it.
