---
date: 2026-12-09
keywords: ["helm", "chart-values", "resources", "render-assertion"]
aliases: ["resources at top level ignored", "values key silently ignored"]
trigger-on: ["helm-values-resources", "chart-resource-requests"]
---

## A chart's values key can be silently ignored — verify by reading the rendered container

Charts do not share a schema for container resources, and an unknown or misplaced key produces no warning: `helm template` succeeds and the container renders with no resources at all.

Real case: with a popular reloader chart, a top-level `resources:` key rendered `resources: null`, while `reloader.deployment.resources` produced the requests. The values file looked correct and the chart rendered cleanly — the mistake surfaced only by reading the field back.

Rule: after adding any resource value, render with the project's own values file and assert on the output, e.g.

```sh
helm template <release> <chart> --repo <repo> --version <ver> -n <ns> -f values.yaml \
  | yq -r 'select(.kind=="Deployment") | .spec.template.spec.containers[0].resources'
```

A render assertion also catches the other silent failure: a values file that is not actually referenced by the Application (wrong path, or a chart whose app.yaml points elsewhere).
