---
date: 2026-11-04
keywords: ["react", "radix", "vitest", "jsdom", "select", "pointer-events"]
---

## Radix Select triggers are unclickable in jsdom until you disable the pointer-events check

Opening a Radix `Select` from Testing Library fails with:

```
Unable to perform pointer interaction as the element has `pointer-events: none`
```

Radix marks the trigger `pointer-events: none` while it settles, and jsdom never receives the frame
that clears it. Create the user-event instance for that test with the check disabled:

```ts
const user = userEvent.setup({ pointerEventsCheck: 0 });
await user.click(within(dialog).getAllByText("Ceremony & dinner")[0]); // the trigger span
await user.click(await screen.findByRole("option", { name: "Party only" }));
```

Two further details that cost time:

- the visible trigger text appears **twice** in the DOM (trigger + a hidden native `<option>`), so
  `getByText` throws — use `getAllByText(...)[0]`;
- the trigger has no `role="combobox"` lookup that works in every version — clicking its text is the
  stable route, then assert the selected value by text, not `toHaveValue`.

Once opened, Radix renders options in a portal with `role="option"`; `screen.findByRole('option')`
finds them.
