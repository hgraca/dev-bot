---
date: 2026-12-13
keywords: ["decap-cms", "cms-manual-init", "init-timing", "cdn-bundle"]
aliases: ["Decap initialises before my session token", "CMS_MANUAL_INIT", "editor starts its own OAuth"]
trigger-on: ["decap-cms-cdn-bundle", "cms-manual-init"]
---

## Decap's CDN bundle calls `init()` the moment it parses — hold it with `CMS_MANUAL_INIT`

The `decap-cms.js` CDN bundle ends with `window.CMS_MANUAL_INIT ? …skip… : CMS.init()`, and only
after that assigns `window.CMS`, `window.initCMS`, `window.createClass` and `window.h`. A page that
seeds the editor's session asynchronously — fetching a token and writing it to `localStorage`
before the editor reads it — cannot win that race by putting its own `<script>` first: the fetch
resolves after the bundle has already parsed and initialised, so the editor starts over untouched
state and begins its own auth flow, while the late token write lands on a page that is navigating
away. Set `window.CMS_MANUAL_INIT = true` in an inline script before the bundle tag, and call
`CMS.init()` yourself once the async work settles. Registration hooks (`registerPreviewStyle`,
`registerPreviewTemplate`) must run before that `init()`, and because the bundle runs at parse time
while your own code is usually deferred, DOM order still decides — put the registration before the
init call. Verify the flag exists in the pinned version by grepping the bundle for
`CMS_MANUAL_INIT`; it is the only documented way to own the start.
