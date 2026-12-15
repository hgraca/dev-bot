---
date: 2026-12-15
keywords: ["argocd", "exec", "rbac", "terminal", "pods/exec"]
aliases: ["terminal container restriction", "exec granularity", "role:admin exec"]
---

## ArgoCD exec RBAC cannot be scoped to a pod or container

The `exec` RBAC resource in Argo CD is application-scoped: the policy object is `<app-project>/<app-name>` (or `<project>/<app-ns>/<app>` with apps-in-any-namespace), and the terminal handler authorizes `exec, create` on the Application before it ever resolves the pod name and container from the request — neither is part of the RBAC check. A web terminal therefore cannot be limited to particular pods or containers inside an Application: `p, role:x, exec, create, proj/app, allow` permits every pod in that app, so a "shell pods only" goal requires moving those pods into their own Argo CD Applications. Two further traps: the built-in `role:admin` policy includes `p, role:admin, exec, create, */*, allow`, so deleting an explicit exec line from `policy.csv` does not revoke terminal access from admin users; and a `deny` rule always wins over any `allow`, so `deny` on `role:admin` blocks exec on all apps with no carve-out — a shell-only layout needs a custom role replicating the built-in admin policies without `exec`, plus a separate exec grant on the shell-only Applications. Kubernetes-side filtering does not substitute: K8s RBAC `resourceNames` has no prefix match for generated Job pod names, and admission controllers do not run for `pods/exec`.
