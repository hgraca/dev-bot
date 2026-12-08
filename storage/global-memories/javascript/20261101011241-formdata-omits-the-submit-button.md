---
date: 2026-11-01
keywords: ["javascript", "FormData", "submit-button", "fetch"]
---

## FormData(form) never includes the submit button

`new FormData(form)` serialises only the form's controls; the submit button that was pressed is not one of them, so a `<button name="status" value="yes">` contributes nothing. Any handler that intercepts `submit` and posts the FormData therefore sends a payload missing exactly the field the button carries — a decision, an action, a destination.

The native path hides this: the browser does include the pressed submitter when it submits the form itself, so the page works until a script takes over.

Pass the submitter explicitly, and keep a default for implicit submission (Enter key), where `event.submitter` is `null`:

```ts
const payload = new FormData(form);
const submitter = event.submitter as HTMLButtonElement | null;
payload.set("status", submitter?.name === "status" ? submitter.value : "yes");
```

`new FormData(form, submitter)` (the two-argument form) does the same but needs a newer lib.dom and still leaves `null` to handle.
