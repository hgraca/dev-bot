---
date: 2026-10-27
keywords: ["git", "copilot", "pull-request", "review-comments"]
aliases: ["copilot review body", "empty inline comments"]
---

## A Copilot review can name findings that have no inline comment

When a Copilot review says "N issues remain" while `GET /repos/{owner}/{repo}/pulls/{n}/comments` returns `[]` and GraphQL `reviewThreads` is empty, the findings exist only in the review body — and the body can contradict itself, because the verdict line and the issue list are generated separately (observed: "Needs a closer look — two moderate issues" alongside "No open issues 🎉" in the same review). Read the body from `GET .../pulls/{n}/reviews`, not just the comments endpoints, and treat its one-line summary as the finding: "untrusted nested place ids and coordinate normalization" was enough to locate both issues in the diff. Never conclude "no comments therefore the PR is clean" from the comments endpoint alone.
