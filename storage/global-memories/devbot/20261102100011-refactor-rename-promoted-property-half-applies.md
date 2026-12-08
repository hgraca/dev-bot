---
date: 2026-11-02
keywords: ["devbot", "refactor", "rename", "promoted property", "rector"]
aliases: ["devbot tool refactor", "rename property", "promoted constructor property"]
trigger-on: ["devbot-refactor-rename", "php-promoted-property-rename"]
---

## `devbot tool refactor rename --kind property` half-applies on a promoted property

Renaming a promoted constructor property (`public bool $isOnboarded` in a `readonly` DTO) rewrites the property _reads_ but not the declaration. The tool reported "Would rename isOnboarded -> hasPortalAccess in 1 file(s)" and listed the DTO's own declaration under "String references (reported, not rewritten)", then applied only the read site — leaving `$this->resource->hasPortalAccess` pointing at a property that was never renamed, so the code no longer compiles.

The cause is that a promoted property _is_ the constructor parameter, so the rename also has to touch its named-argument call sites (`hasPortalAccess: …`). The tool deliberately treats named arguments and array keys as strings it will not rewrite, which makes a promoted property effectively un-renameable by it.

Practical rule: dry-run first and read the "String references" list. If the symbol's declaration appears there, or the call sites are named arguments, do the rename mechanically yourself (the token is camelCase and distinctive) and verify with PHPStan plus the affected tests. For plain properties, methods and classes it behaves correctly.
