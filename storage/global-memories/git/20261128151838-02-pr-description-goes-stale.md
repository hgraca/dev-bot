---
date: 2026-11-28
keywords: ["git", "copilot", "pull-request-description", "review-loop"]
aliases: ["stale PR body", "the reviewer reads the description"]
---

## The pull request description is reviewed like code, so it goes stale

Copilot raised a finding against the pull request _description_, not the diff: the
body still called a gap "follow-up work" while the branch's final commits had
closed it. The reviewer reads title and body beside the patch, so a description
written before the last commits is a defect with the same weight as a stale
comment.

Rewrite the body after the final commit, not at creation: re-read it against the
diff before re-requesting the review, keep it to the Problems/Solutions lists, and
delete a deferred item's paragraph in the same push that implements it. When the
code is already right and only the text lagged, the resolution is "fixed in the
description" — a reply that names what changed, not a code fixup.
