---
date: 2026-12-09
keywords:
  ["domain-purity", "language-overlay", "explicit-architecture", "entity"]
aliases: ["zero framework deps", "entity reaches the database"]
see: ["ADRs/20261209073800-query-placement-is-a-shared-kernel-contract.md"]
---

## `Domain/` bars framework services, not the language overlay

`explicit-architecture` calls `Domain/<EntityName>/` pure business logic with zero framework
dependencies, while the query tree lets a single-use query be built directly on a domain entity that
reaches the database. Both hold because the dependency rules treat the framework's persistence
overlay — the ORM base model an entity extends — as language runtime rather than as a framework
dependency; what `Domain/` excludes is framework _services_: the container, an HTTP client, a queue.
An entity may therefore own its row operations and query them directly, and a reviewer must not read
the purity line as a ban on that. The clarification is written into `explicit-architecture` under
"Domain and the language overlay", next to the directory structure, because that is where the
contradiction was being read.
