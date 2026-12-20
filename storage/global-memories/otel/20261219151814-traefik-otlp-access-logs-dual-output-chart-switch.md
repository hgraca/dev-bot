---
date: 2026-12-19
keywords: ["otel", "traefik", "otlp", "access log", "helm chart"]
---

## Exporting Traefik access logs over OTLP

Traefik v3.5+ can ship JSON access logs over OTLP HTTP while keeping stdout for another log consumer:
enable `experimental.otlpLogs: true`, set `accessLog.otlp.http.endpoint`, and set
`accessLog.dualOutput: true` so the stdout log stays on. In the Traefik Helm chart the nested
`accessLog.otlp.http.enabled` key is a chart switch, not a Traefik field — the chart template renders
it as `--accesslog.otlp.http=true` and omits `enabled` from the generated arguments, so its presence
in values is not a config-validation error. With `format: json`, the OTLP LogRecord body is an AnyValue
`string_value` holding the JSON row; the exporter may gzip the POST body. Keep `Accept` and `User-Agent`
in `accessLog.fields.headers.names` when page views must be classified from the export.
