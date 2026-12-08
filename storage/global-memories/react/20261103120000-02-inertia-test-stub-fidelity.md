---
date: 2026-11-03
keywords: ["react", "inertia", "testing-library", "test-double"]
aliases: ["useForm stub", "fake transport", "stubbed inertia"]
---

## A stubbed transport that never fails hides the bugs it should catch

Mocking `@inertiajs/react` so a page can render in jsdom is the right move, but the first version of that stub only replaced the _shape_: `data`, `setData`, `errors: {}`, and `vi.fn()` for the verbs. It could not fail, so it also could not catch:

- **Stale form state.** A page seeds `useForm({ options })` once on mount; add and delete both resolve with `preserveState`, so the component never remounts and the form keeps the old list. With a stub that ignores props, every test still passed. The fix was a `useEffect` reseeding from the prop, plus a rerender test — and the stub needed nothing to expose it, only the rerender.
- **Error rendering.** `errors` was a constant `{}` and the shared `errors` page prop held nothing, so no page's validation display was ever exercised.

Make the double verdict-capable: an exported `setErrors(...)` that fills both the form errors and the shared `errors` prop, and submit functions that invoke `onStart` / `onSuccess` / `onFinish` from whichever argument carries them. Then a test can assert "the dialog closes after submit" and "the refusal is shown" — the two places a page is most likely to be broken and least likely to be tested.

Related trap: returning a fresh `transformRef` object each render makes `transform()` non-sticky, while the real library keeps it in a `useRef`. Stored state behaves differently in the test than in production.
