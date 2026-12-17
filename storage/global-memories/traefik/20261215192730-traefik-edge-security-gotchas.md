---
date: 2026-12-15
keywords: ["traefik", "middleware", "plugins", "ipdenylist"]
aliases: ["traefik deny list", "traefik cross-namespace middleware", "traefik plugin catalog"]
---

## Traefik v3 edge-security gotchas: no ipDenyList, cross-namespace CRDs, plugin catalog

Traefik v3.7's Middleware CRD exposes `ipAllowList`/`ipWhiteList` but **no `ipDenyList`** — a deny list needs a plugin (e.g. `github.com/kvncrw/denyip`, whose config key is lowercase `ipDenyList`). Entrypoint middleware references to CRDs in another namespace (`--entryPoints.websecure.http.middlewares=<ns>-<name>@kubernetescrd`) are only guaranteed when the provider sets `providers.kubernetesCRD.allowCrossNamespace: true` (the chart default is false; some versions resolve the entrypoint reference anyway, so set it explicitly and assert it). Plugins declared under `experimental.plugins` are fetched at pod start from the catalog; the download URL is `https://plugins.traefik.io/public/download/<module>/<version>` **without** a `.zip` suffix (a `.zip` returns 500), a plugin can be downloadable there while absent from the catalog listing, and the listing API is `https://plugins.traefik.io/api/services/plugins` (returns all entries with summaries and readmes, needs a browser UA/referer). The chart value for entrypoint middlewares is `ports.websecure.http.middlewares: ["<ns>-<name>@kubernetescrd", ...]`; header middlewares must stay off the entrypoint because they would override a backend's stronger per-host headers.
