---
date: 2026-12-14
keywords: ["mcp", "notion", "notion-fetch", "tables", "mermaid"]
aliases: ["notion fetch shows pipes", "notion markdown tables not converted"]
---

## Notion `notion-fetch` serialises real tables as pipe rows and Mermaid blocks as fences

A page fetched through the Notion MCP tool returns its blocks re-serialised as Markdown: real Notion
tables come back as `| a | b |` pipe rows, real headings as `## `, and Mermaid code blocks as fenced
` ```mermaid ` blocks. That is the transport format, **not** evidence that a write failed to convert.
A page whose stored content genuinely stayed literal text looks otherwise identical on fetch.

Do not "repair" a page because fetch shows pipes or fences — compare its shape against an existing
page known to be well-formed, or check what was written with `notion-create-pages` /
`notion-update-page` instead. Also: `insert_content` anchors must start at a block boundary (a
heading line, a list marker, an opening tag); an anchor taken from the middle of a paragraph is
rejected with a validation error.
