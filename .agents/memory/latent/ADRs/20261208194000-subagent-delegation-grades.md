---
date: 2026-12-08
keywords: ["grade-tools", "subagent", "delegation", "duration", "tools-grades"]
see: ["ADRs/20260920000940-multi-actor-tool-grading.md"]
---

## Grade a subagent per delegation, in a long-format record beside the tool matrix

The wrap-up now grades the subagents a slice delegated to, not only its tools. The matrix could not
carry it: a wide CSV has one column per subject, and one session delegates to the same agent many
times (`reviewer` has 197 child sessions in this dev-bot install), so a single `agent:reviewer` cell
can hold neither a per-run grade nor a duration. Grades and durations therefore live in a sibling
long-format `agent-delegations.csv` — one row per delegation, keyed by the harness's own id for that
run — written by the same `record-grades.py`, which owns both files' order, quoting and locking.

Three rules make the record trustworthy and each was learned the hard way. **Only the delegator
grades**: the subagent's own report ends with a `worked:` / `friction:` / `needed:` handover, and the
grade is written from that evidence — a self-grade is refused, because the recorder is a CLI a
subagent could invoke itself. **The duration is measured, never judged**: it is read from the
harness's own record (opencode-v2's `session_v2` child rows, claudecode's `Task` tool_use/tool_result
pair), because re-deriving it from a hook duplicates what the harness already stores, and because a
hand-typed number is not evidence. **A delegation is identified by its harness id, not its start
time**: parallel children of one agent can share a second, and a positional pairing then attaches a
grade to the wrong run — `--agent name=grade@delegation-id` is the sound form, with positional
pairing kept only for the common single-run case.

Publishing the two files is not atomic and cannot be: both are written in full to temp files and
renamed back-to-back under the matrix's lock, so a failed write leaves neither half-written, and an
id already recorded with the same grade is treated as an idempotent retry rather than a conflict — a
run that died between the two renames converges on the next attempt instead of refusing forever.
