---
date: 2026-12-09
keywords:
  ["query-placement", "shared-kernel", "explicit-architecture", "query-object"]
aliases: ["decision tree", "where a query belongs", "annotated SQL breach"]
see:
  [
    "ADRs/20261209073802-domain-bars-framework-services-not-the-language-overlay.md",
  ]
---

## Query placement is a shared-kernel contract that the data owner keeps

The "where does this query belong" tree lives in `devbot:explicit-architecture`
(`annexes/queries.md`), not in the PHP annex, because the tree's vocabulary — component, owning
component, tool, consumer — is defined by that skill and its rules are language-neutral; the PHP path
keeps only a pointer in `php-rules.md`. A query object that another component dispatches is a
shared-kernel **contract**: importing it is the sanctioned exception to components not depending on
each other, and the implementation never crosses — the query and its handler stay in the component
that owns the data (the one whose entities it reads, and the only one allowed to change them), never
in the component that dispatches it. The contract is the query, the DTOs and value objects it takes,
the DTOs its handler returns and the exceptions it throws; the handler, entities, repositories and
schema stay behind. The Shared Kernel is a classification, not a folder, so nothing is "moved to the
shared kernel" — each artifact stays where its owner keeps it. The rule is checked: the developer
states the branch and the owning component in its handoff, the architect and developer load
`explicit-architecture` for placement checks, and the reviewer treats a dispatched query placed in the
dispatching component — or a consumer reaching another component's entities, repositories or tables
instead of dispatching the query — as a finding.
