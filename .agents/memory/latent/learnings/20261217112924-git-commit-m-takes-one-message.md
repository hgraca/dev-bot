---
date: 2026-12-17
keywords: ["devbot", "git-commit", "commit-message"]
---

# `devbot tool git-commit -m` takes one value — a second `-m` replaces the first

`git-commit.py` declares `-m/--message` as a single-value argparse option and passes that one string to `git commit -m`. Passing two `-m` flags (the way `git commit` itself joins them into paragraphs) keeps only the last one, so `git-commit -m "subject" -m "Problems: ..."` commits the body text as the subject and drops the subject line entirely.

Write the subject, blank line, and `Problems:`/`Solutions:` lists as one `--message-file <path>` (or a single `-m` with embedded newlines). Amend a message after the fact with `git commit --amend -F <file>`. The tool's own `--fixup` path is unaffected — git writes that message.
