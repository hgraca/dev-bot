---
date: 2026-11-30
keywords: ["prettier", "docs-md", "front-matter", "make-lint"]
---

# Format markdown with `make lint`'s prettier flags, never a bare `prettier --write`

`make lint` runs prettier with the repo's own flags —
`--parser markdown --print-width 999 --embedded-language-formatting off --ignore-path /dev/null`.
A bare `prettier --write <file>` uses the **defaults** (print-width 80), so it reformats
markdown differently from the check that gates the repo: on `src/agentic/git/docs.md` it wrapped the
inline `skills:` / `tools:` capability arrays onto indented lines, `gather-module-docs.py` parsed
both keys as empty, and `every module declares each capability its own files carry` failed — with the
site silently losing the module's capability strip in the meantime.

The trap is that `--write` "succeeds" and `git diff` looks like formatting, so the damage reads as a
cosmetic reformat of a file you were editing for another reason.

Apply the repo's flags, or simply run `make lint` and let it report: with `--print-width 999` the
inline arrays stay inline and no `# prettier-ignore` is needed. If the arrays ever do have to
wrap, the fix is that comment (see the `prettier` global note), never a hand-reflow.
