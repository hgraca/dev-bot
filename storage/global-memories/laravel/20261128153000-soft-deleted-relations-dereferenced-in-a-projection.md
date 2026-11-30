---
date: 2026-11-28
keywords: ["laravel", "softdeletes", "eloquent", "null-safety", "500"]
trigger-on: ["eloquent-relation-projection", "soft-deletes"]
---

## A projection that dereferences a soft-deleted relation answers 500

A controller mapped `$payment->budgetItem->name` and `$payment->budgetItem->category->name` for a list page. `Payment`, `BudgetItem` and `BudgetCategory` all use `SoftDeletes`, so deleting a category (or an item) leaves the *rows* alive while the relation resolves to `null` — and the page 500s for every row, not just the orphan. Live symptom: one deleted category took the whole schedule down.

The trap is that it looks safe: the FK is non-null and `cascadeOnDelete`, which only governs *hard* deletes. Soft deletes never touch it.

Fix: null-safe the whole chain in the projection (`$payment->budgetItem?->category?->name ?? 'Uncategorised'`) and give the orphan a name rather than hiding it — the money is still owed. Reproduce in a test by soft-deleting the parent and asserting the page still answers 200.
