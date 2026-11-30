---
date: 2026-11-22
keywords: ["devbot", "docs-manifest", "capability", "gather-module-docs", "prettier-ignore"]
aliases: ["invisible capability", "wrapped skills list"]
see: ["global/prettier/20261122070300-wrapped-flow-lists-break-frontmatter-parsers.md"]
---

# A wrapped `docs.md` capability list makes its capabilities invisible site-wide

## The trap

`src/agentic/docs/tools/gather-module-docs.py` parses front matter with a line-by-line reader: a flow list must sit on one line as `skills: ["a", "b"]`. It errors loudly on a _block_ sequence (`- item` lines), but a prettier-wrapped flow list (the key alone, then indented `"a",` lines) is neither — it is read as an empty value, so the module page and every aggregate table drop those capabilities with no error at all.

## Why it surfaced now

`self-improvement/docs.md`'s `skills:` list grew past prettier's print width when `find-automation-candidates` was added, so the next format pass wrapped it. The 14 skills disappeared from the generated page while the file still looked correct.

## The fix

`# prettier-ignore` immediately above the key keeps the list inline and is honoured inside YAML front matter; the formatter then leaves the line alone. Any module whose manifest approaches the print width needs the same pin — the failure is silent, and re-running the gatherer is the only way to see it.

## Verification

Run the generator and check the page's `capability_summary` counts against the manifest. A count that is lower than the declared entries means a list was wrapped.
