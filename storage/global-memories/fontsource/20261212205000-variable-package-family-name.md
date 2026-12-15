---
date: 2026-12-12
keywords: ["fontsource", "inter", "variable-font", "font-family", "css"]
trigger-on: ["fontsource-variable", "css-font-family"]
---

## @fontsource-variable packages expose "<Name> Variable", not "<Name>"

A `@fontsource-variable/<name>` package registers its `@font-face` as the family `<Name> Variable` (for example `Inter Variable`), whereas the non-variable `@fontsource/<name>` uses the plain `<Name>` (`Inter`). A CSS token or rule that names the plain family (`font-family: Inter, ...`) therefore never matches the variable face, and the text silently falls back to the next entry in the stack — usually `system-ui` — with no error and no warning, just the wrong typeface. When a variable font is loaded, list its `<Name> Variable` family first (`'Inter Variable', Inter, system-ui, ...`), keeping the plain name after it as a fallback for machines that have it installed.
