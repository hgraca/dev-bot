---
date: 2026-11-04
keywords: ["javascript", "react", "portal", "form", "submit", "radix"]
---

## Portalled dialogs still bubble their events through the React tree

A Radix/shadcn `DialogContent` renders into `document.body`, so the DOM looks correct — but React
synthetic events propagate along the **React tree**, portals included. When the dialog is declared
inside a page-level `<form>` (a settings editor with a sticky Save bar), submitting the dialog's own
`<form>` also runs the page form's `onSubmit`. In this project both fired: `POST /dishes` and
`PATCH /menu`, the PATCH navigation cancelled the POST, and the "Add" button silently did nothing.

Two fixes, either is sound:

- `event.stopPropagation()` at the top of the dialog form's submit handler (what shipped here), or
- guard the page handler with `if (event.target !== event.currentTarget) return;`.

Beware the reverse trap too: two synchronous state updates that each derive from the same render-time
array overwrite each other. When applying a batch (e.g. English + Spanish patches in one go), use a
functional setter — `setData((current) => …)` — not `setData('options', data.options.map(...))`.

Test it the way a browser behaves: open the dialog, fill, submit, and assert the single expected
request (`inertia.lastUrl`), not just that the trigger exists.
