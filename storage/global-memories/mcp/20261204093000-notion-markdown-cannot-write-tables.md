---
date: 2026-12-04
keywords: ["mcp", "notion", "markdown", "tables"]
---

## The Notion MCP cannot create native tables from Markdown

Neither a GFM pipe table nor a `<table header-row="true">` block becomes a Notion table through this server: `create-pages`, `replace-content` and `insert-content` all store the syntax as literal text, so the page shows raw `| … |` rows. The server's own fetch renders an existing table as `<table>…`, which makes round-tripping look supported when it is not.

Author native tables in the Notion UI (or embed an HTML artifact). For generated pages, use what does convert: headings, callouts, toggles, bulleted lists, and Mermaid code blocks — Notion renders the last as flowcharts, pies and charts, which is the practical way to put a graph on a page.
