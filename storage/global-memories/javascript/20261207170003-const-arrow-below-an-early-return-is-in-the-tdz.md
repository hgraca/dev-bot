---
date: 2026-12-07
keywords: ["javascript", "temporal-dead-zone", "hoisting", "closure"]
aliases: ["TDZ", "Cannot access before initialization", "function declaration vs const arrow"]
trigger-on: ["js-const-arrow-ordering", "javascript-hoisting"]
---

## A `const` arrow below an early return is dead for that path, and only throws later

`const f = () => {…}` is not hoisted like `function f() {…}`. A function that
returns before reaching the declaration leaves `f` in the temporal dead zone
**for the whole invocation**, so a later microtask or timer that reaches it
throws `ReferenceError: Cannot access 'f' before initialization` — far from the
line that returned.

Seen where a setup function returns early on one rendering path, before
`const startVideo = …`: the helper that the failing path reaches from a promise
callback threw every time, so the fallback it guards had never actually run
since it was written.

Either declare it as a `function` (hoisted, initialised on entry) or move the
declaration above the first branch that can return. A test that only exercises
the happy path will not see it; the failure needs the early-return path to fire.
