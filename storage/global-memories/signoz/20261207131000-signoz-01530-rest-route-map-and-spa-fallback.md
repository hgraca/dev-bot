---
date: 2026-12-07
keywords: ["signoz", "rest-api", "alert-rules", "dashboards"]
aliases: ["signoz api routes", "invalid character '<'", "signoz spa fallback"]
---

## SigNoz v0.153.0 REST route map, and why unknown paths return HTML with 200

On SigNoz v0.153.0 (Enterprise) the working routes are `GET /api/v3/rules?limit=N` for the rule list — summaries only, no query body — `GET /api/v2/rules/{id}` for one rule in full (including `condition.compositeQuery`), `PUT /api/v2/rules/{id}` to update, and `GET`/`PUT /api/v2/dashboards/{id}` for dashboards. Authenticate with a `SIGNOZ-API-KEY: <key>` header; `Authorization: Bearer`, `X-SigNoz-API-Key` and a `token=` cookie all return `401 unauthenticated`. Every path the server does not route — including `/api/v1/rules`, the `/api/v2/rules` list, `/api/v1/dashboards/{id}` and `/api/v3/rules/{id}` — is answered by the frontend with **HTTP 200 and `text/html` index.html**, so a JSON client reports `invalid character '<' looking for beginning of value`; that message always means "wrong path for this version", never "the data is broken". Updates take a whitelist, not the object you just fetched: rules accept only `alert, alertType, description, ruleType, condition, labels, annotations, disabled, source, version, evaluation, schemaVersion, notificationSettings` (sending `id` fails with `unknown field "id"`), and dashboards reject `locked` and `source`. Always strip the server-managed fields and retry on each `unknown field "X"` until the PUT returns 200/204.
