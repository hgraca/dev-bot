---
date: 2026-12-01
keywords: ["javascript", "inertia", "router", "events", "guard"]
trigger-on: ["inertia-visit-guard", "router-on-before"]
---

## Inertia's `before` event cancels by `preventDefault`, and carries a `URL`

In Inertia 3 (`@inertiajs/core`), a visit guard goes through the router's global events:

```ts
router.on('before', (event) => {
    const { method, url } = event.detail.visit;      // url is a URL
    if (!allowed(method, url.pathname)) {
        event.preventDefault();                       // this is what cancels
    }
});
```

Two details are easy to get wrong. The handler receives a **CustomEvent**
(`inertia:before`, `cancelable: true`), not the visit itself — the visit is on `event.detail.visit`,
and `url` is a `URL` object, so a path comparison needs `url.pathname` (a `match` against
`url.href` silently never matches). And the cancel is `event.preventDefault()`, not a returned
`false`: the dispatcher returns `dispatchEvent(…)`, which is `false` once any listener prevented
default, so returning `false` from the handler does nothing.

`router.on` returns an unsubscribe function — return it from the `useEffect` that registers the
guard, or a remount leaves the old closure answering for the new page.

Reachable event names worth knowing: `before`, `beforeUpdate`, `start`, `success`, `finish`,
`error`, `networkError`, `httpException`, `navigate`, `location`.
