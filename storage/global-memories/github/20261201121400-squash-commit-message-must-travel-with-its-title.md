---
date: 2026-12-01
keywords: ["github", "squash-merge", "repository-settings", "api"]
aliases: ["invalid_squash_commit_setting_combo", "squash_merge_commit_message rejected"]
trigger-on: ["github-repository-merge-settings", "squash-merge-configuration"]
---

## GitHub rejects a repository-settings PATCH that changes only the squash commit message

`PATCH /repos/<owner>/<repo>` with just `squash_merge_commit_message=PR_BODY` answers
`422 Validation Failed` — `invalid_squash_commit_setting_combo`, with the misleading
`field: merge_commit_allowed`. The title and message are validated as a **pair**, so both must be in
the same request body:

```bash
gh api -X PATCH repos/GET-E/dev-bot \
  -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY
```

Sending the pair succeeds even when the title is unchanged. Tooling that sends the whole settings
object at once (as `gh-configure-repo` does) is unaffected; a hand-written fix to a single field is
what trips over it. The valid combinations are `PR_TITLE+PR_BODY`, `PR_TITLE+BLANK`,
`PR_TITLE+COMMIT_MESSAGES` and `COMMIT_OR_PR_TITLE+COMMIT_MESSAGES`.
