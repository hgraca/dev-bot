---
date: 2026-12-24
keywords: ["javascript", "ts-morph", "typescript-paths", "move"]
aliases: ["SourceFile.move alias rewrite", "PathsModuleSpecifierUpdater"]
---

## ts-morph's SourceFile.move() rewrites tsconfig paths aliases, not baseUrl-only ones

ts-morph 29's `_updateReferencesForBatchMoveInternal` runs a `PathsModuleSpecifierUpdater` for
non-relative specifiers when `compilerOptions.paths` is set, so an import like `@/a` is rewritten to
the moved location even where the docs suggest move() only handles relative specifiers; a
`baseUrl`-only specifier (e.g. `import { x } from "src/a"`) is still left unchanged and must be
reported instead. A rewritten import literal's node can be replaced or forgotten, so capture each
specifier's text and file before the move and treat a forgotten node (or changed text after) as
rewritten rather than reading the node afterwards.
