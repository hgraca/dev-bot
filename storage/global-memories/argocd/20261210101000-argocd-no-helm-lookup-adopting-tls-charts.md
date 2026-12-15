---
date: 2026-12-10
keywords: ["argocd", "helm-lookup", "tls-secret", "gitops"]
aliases: ["adopt helm chart in argo", "argo helm lookup unsupported"]
trigger-on: ["argocd-helm-adoption", "helm-chart-tls-secret"]
---

## Argo CD renders Helm with no cluster access, so `lookup` is empty

Argo CD inflates Helm charts with `helm template` and gives the repo-server no cluster credentials, so the Helm `lookup` function returns empty (argoproj/argo-cd#5202, still open). Charts that build a resource from `lookup` behave differently under Argo than under `helm install`: a chart that renders a self-signed webhook TLS Secret via `lookup` (for example a load-balancer controller with `keepTLSSecret: true`) regenerates a fresh certificate on every render, so Argo reports perpetual drift and rotates the cert each sync; a chart that renders an empty placeholder Secret filled at runtime by its own cert-controller has that data blanked. Adopting such a chart as a plain Helm Application is unsafe. Do it only with cert-manager issuing the certificate, or with an overlay that removes the TLS Secret from Argo's management and gives that Secret a single non-Argo owner. Verify by rendering the chart and reading the Secret back, not by trusting the values file.
