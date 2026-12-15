---
date: 2026-12-14
keywords: ["devbot", "git-commit", "commit-message"]
aliases: ["git-commit drops the subject", "message-file"]
---

## `devbot tool git-commit` keeps only one `-m`

Passing the subject and the `Problems:`/`Solutions:` body as two `-m` flags silently commits the
body alone: `git log -1` then shows the first body bullet as the subject and the rest as the
message. Nothing errors, so the loss is only visible in the resulting commit. Write the complete
message to a file and pass `--message-file <path>` instead. If the commit is still local,
`git reset --soft HEAD~1` and re-commit through the tool with `--message-file`; never hand-edit the
message with a bare `git commit --amend` when the tool is the project's commit path.
