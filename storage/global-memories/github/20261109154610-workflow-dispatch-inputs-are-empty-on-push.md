---
date: 2026-11-09
keywords: ["github", "github-actions", "workflow-dispatch", "workflow-trigger"]
aliases: ["inputs.ref empty", "add push trigger to workflow_dispatch"]
trigger-on: ["github-actions-workflow-dispatch", "github-actions-trigger"]
---

## Adding `on: push` to a `workflow_dispatch` workflow: the `inputs` context is empty

A workflow written for manual dispatch reads `${{ inputs.ref }}` and `${{ inputs.migrate }}`. Adding
`on: push` does not populate them — for any event other than `workflow_dispatch` (and
`workflow_call`) the `inputs` context is an empty object, so the values silently resolve to empty
strings. A validation step that checks the ref then fails on `''`, and a migration flag reads as "not
true", which is the wrong default in the dangerous direction.

Resolve both in one step and export them. Do not re-declare them in a later step's `env:` block — that
clobbers the value written to `$GITHUB_ENV`:

```yaml
- name: Resolve the ref and migrate flag
  env:
    INPUT_REF: ${{ inputs.ref }}
    INPUT_MIGRATE: ${{ inputs.migrate }}
    PUSHED_REF: ${{ github.ref_name }}
  run: |
    REF="${INPUT_REF:-$PUSHED_REF}"
    MIGRATE="${INPUT_MIGRATE:-true}"
    printf 'REF=%s\nMIGRATE=%s\n' "$REF" "$MIGRATE" >> "$GITHUB_ENV"
```

`github.ref_name` is the pushed branch on a push event and the branch or tag the run is based on for a
dispatch, so the fallback is only correct because a dispatch always supplies `INPUT_REF`. Boolean
dispatch inputs render as the strings `true`/`false`, so `${INPUT_MIGRATE:-true}` yields a real
default. Verify the trigger on GitHub itself rather than assuming: `gh run list --workflow <file>
--json event,headSha,conclusion` — a run that actually came from a merge shows `event: push` and
`headSha` equal to the merge commit.
