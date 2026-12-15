---
date: 2026-12-12
keywords: ["k8s", "kubeconfig", "k3d", "reinit"]
aliases:
  [
    "x509 certificate signed by unknown authority after recreate",
    "rendered kubeconfig stale",
    "devbot reinit",
  ]
---

## A rendered kubeconfig goes stale when the cluster is recreated

A tool that renders its own kubeconfig from a project's static catalogue entry copies
that file once; after the cluster is recreated — a new CA and a new API port — the
rendered copy still names the old context. Every read through it then fails
`tls: failed to verify certificate: x509: certificate signed by unknown authority`
(or `connection refused` on the old port), while the project's own entry points keep
working because they pass the project's kubeconfig themselves. That split — make
targets fine, a client tool broken — is the tell that the rendered copy is stale, not
the cluster.

Refresh the source the render reads from **first** (`k3d kubeconfig get <cluster> >
<project>/.kube/config`), then re-render (`devbot reinit <project>`). Re-rendering
alone repeats the error: it copies the same stale source. If the tool still fails,
its client is caching the old context — restart anything holding it open.
