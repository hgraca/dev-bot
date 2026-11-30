---
date: 2026-11-26
keywords: ["gh", "pull-request", "checks", "merge-gate"]
---

# `gh pr checks --json` has no `required` field — use the `--required` flag

`gh pr checks <pr> --json name,bucket,required` fails with `Unknown JSON field: "required"`. The available fields are `bucket`, `completedAt`, `description`, `event`, `link`, `name`, `startedAt`, `state`, `workflow`. The required set is selected by the flag instead: `gh pr checks <pr> --repo <owner>/<repo> --required --json name,bucket` returns only the required checks, which is what a merge gate wants. Without the flag the plain call lists optional checks too, so a red optional job reads as a blocking failure — query `--required` separately before concluding a pull request cannot merge. A required job can also fail only because a design-red guard still runs: this repo's `test` gate job needs `no-fixup`, so `test` stays red until the branch's fixups are squashed and published, even though every test slice passed.
