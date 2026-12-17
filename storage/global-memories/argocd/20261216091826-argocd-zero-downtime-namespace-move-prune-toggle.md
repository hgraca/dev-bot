---
date: 2026-12-16
keywords: ["argocd", "namespace-move", "prune", "zero-downtime", "application-set"]
aliases: ["namespace migration without downtime", "Prune Resources off"]
---

## Zero-downtime namespace move by turning pruning off on the Application

When an app's directory moves from one namespace path to another (`<namespaceA>/<app>` → `<namespaceB>/<app>`, basename unchanged), the Application name stays the same and Argo CD updates `source.path` and `destination.namespace` in place. With `automated.prune: true`, that same sync deletes the old namespace's objects while creating the new ones — a stop-then-start cutover with a downtime window (and a hard break for any client still dialling the old namespace-qualified DNS name).

To make it zero-downtime, disable pruning on the live Application before merging: uncheck **Prune Resources** in the UI (`syncPolicy.automated.prune: false`). An ApplicationSet that sets `ignoreApplicationDifferences` on `/spec/syncPolicy/automated` and `/spec/syncPolicy/syncOptions` does not reconcile the toggle back. After the move sync the new namespace's objects are created and the old namespace's objects keep running; the Application reports `OutOfSync` with the old resources as pending-prune (skipped), which is expected.

Then have every consumer switch to the new namespace-qualified Service DNS (or finish its own env/config rollout), verify the new pods are receiving traffic, delete the old namespace's objects by hand (shared-hostname routes first, so the new route wins the hostname conflict once the older route is gone), and re-enable Prune Resources. The Application returns to `Synced` with only the new namespace's resources. A `PruneLast=true` syncOption achieves a similar overlap for the resources inside a single sync, but it still deletes the old objects at the end of that sync and does not keep them alive across an external consumer's rollout.
