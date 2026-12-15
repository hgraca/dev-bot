---
date: 2026-12-13
keywords: ["astro", "script", "is:inline", "type-module", "execution-order"]
aliases: ["Astro reordered my script", "shim runs after the third-party bundle", "script order test passes but page breaks"]
trigger-on: ["astro-script-ordering", "astro-is-inline"]
---

## Astro hoists a processed `<script>` into a deferred module — `is:inline` is what keeps order

A `<script>` in an `.astro` page or component is processed by default: Astro bundles it and renders
`<script type="module" src="/_astro/…">`, which the browser defers. A script tag with a remote `src`
can be rewritten the same way, into a module whose only content is `import "<the url>"`. So two
scripts written one after another do not necessarily execute in that order — anything that must run
before another script (a session shim, a config global, an `is:mobile` flag) needs `is:inline`, which
leaves the tag byte-for-byte as written and keeps it parser-blocking, exactly like plain HTML.
`is:inline` cannot carry a build-time import; use a processed script for imports and `define:vars`
(which itself implies inline) only for values. The trap is at test time: an assertion that the shim's
source line precedes the bundle's line proves nothing about execution order — assert the `is:inline`
attribute, or assert against the built page, because a regression there leaves the source test green
and the page broken.
