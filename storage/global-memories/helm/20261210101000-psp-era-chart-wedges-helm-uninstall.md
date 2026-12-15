---
date: 2026-12-10
keywords: ["helm", "uninstall", "podsecuritypolicy", "k8s"]
aliases: ["helm uninstall stuck uninstalling", "failed to delete release"]
trigger-on: ["helm-uninstall-old-chart"]
---

## A chart written for a cluster that still had PodSecurityPolicy wedges `helm uninstall`

A Helm release created years ago by a chart that shipped a `PodSecurityPolicy` cannot be uninstalled on a cluster ≥ 1.25: the PSP API is gone, so `helm uninstall` fails when it tries to delete that recorded resource with "the server doesn't have a resource type podsecuritypolicies", leaving the release stuck in status `uninstalling`. A second `helm uninstall` refuses a release already being deleted. Clear it manually: delete the leftover namespaced and cluster-scoped resources the chart created (Deployment, ServiceAccount, Role/RoleBinding, ConfigMap, ClusterRole/ClusterRoleBinding), then delete the Helm release record itself — the Secret labelled `owner=helm,name=<release>` in the release's namespace — after which `helm list` no longer shows it. Treat the stuck release as a chart/modern-cluster incompatibility, not a cluster fault.
