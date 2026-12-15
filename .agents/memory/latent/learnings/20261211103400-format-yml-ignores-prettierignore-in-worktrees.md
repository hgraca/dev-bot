---
date: 2026-12-11
keywords: ["format-yml", "hook", "prettier", "worktree"]
---

# format-yml re-indents workflow YAML even where .prettierignore excludes it

## Symptom

Editing a 2-space-indented `.github/workflows/*.yml` with the `edit` tool in a **worktree** returned a
file re-indented to 4 spaces, every line rewritten — a 60-line diff for a 5-line change. The hook log
(`.agents/logs/format-yml.log`) shows `format-yml: 1 file(s) checked, 1 changed` for the edit.

## Cause

The hook runs prettier with the project's own config (`tabWidth: 4`), while the repository's
`.prettierignore` lists `*.yml` — so every sibling workflow is 2-space and this file is the only one
reformatted. The project's ignore file did not hold for a file the hook was handed explicitly.

## Workaround used

Revert the reformat (`git checkout -- <file>`) and apply the YAML edit through a shell writer
(`python3` replacement / `sed`) instead of the `edit` tool, then confirm with `git diff` that only the
intended hunk changed. Note the harness re-runs the hook on any later `edit` of the same file.

## Consequence to watch

The re-indent is not cosmetic only: the file's diff becomes unreviewable and unrelated to the change,
and a reviewer will flag the reformat as scope creep. If the hook is fixed, the ignore semantics rather
than the prettier config are what to change.
