---
date: 2026-12-24
keywords: ["devbot", "work-item-archive", "work-item-promote", "work-item"]
trigger-on: ["work-item-archive", "work-item-lifecycle"]
---

## Archiving a work item still in `work/todo/` requires promoting it first

`devbot tool work-item-archive --root <root> --outcome abandoned` refuses a root that is still in
`work/todo/` ("is not in active/ — promote it before archiving") and exits 1. When an item is
abandoned before any work started (obsoleted by a later change), the sequence is
`work-item-promote --root <root>` and then `work-item-archive --root <root> --outcome abandoned`.
The reconcile guidance that never-started items stay in `todo/` covers untouched items; an item the
session deliberately abandons is promoted and archived.
