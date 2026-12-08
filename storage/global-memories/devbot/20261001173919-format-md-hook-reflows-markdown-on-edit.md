---
date: 2026-10-01
keywords: ["devbot", "format-hook", "markdown", "prettier", "git"]
trigger-on: ["editing-markdown-files", "commit-protocol-format-checks"]
---

## The format-md hook rewrites the whole file, so a small .md edit can become a mass reflow

The harness's `format-md` hook runs Prettier over an entire `.md` file on edit, not just the changed lines. On a file that was never Prettier-formatted this reflows everything — nested list bodies go from two to four spaces and `*emphasis*` becomes `_emphasis_` — so a two-line content change lands as a ~50-line diff, and reverting then re-applying does not help because the hook fires again. Handle it by separating the concerns: commit the formatting-only change first (either `npx prettier --write <file>` on its own, or let the hook do it with no content edit), then make the content edit on top, which now yields a clean diff. Before assuming the reflow is wanted, check whether the project even formats that path — many repos scope Prettier to a subdirectory (e.g. `prettier --check resources/`), leaving root docs out of CI and out of the intended diff.
