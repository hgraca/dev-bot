---
name: review-kubernetes
description: "Review checks: Read when the diff touches a Kubernetes manifest or a container process."
---

# Kubernetes

Read when the diff touches a Kubernetes manifest or a container process.

Numbered 1..5 within this file.

1. **Kubernetes Manifest Consistency** — when changeset includes Kubernetes YAML manifests (any file with `apiVersion` and `kind`):

- When multiple resources share same `apiVersion`/`kind`, verify they have consistent ArgoCD annotations (`sync-wave`, `sync-options`). Inconsistent annotations across resources of same kind is WARNING.
- When resource uses Custom Resource `apiVersion` (not core `v1`, `apps/v1`, `batch/v1`, `networking.k8s.io/v1`, etc.), verify it has `argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true` if CRD installed by another Application in same changeset. Missing this annotation causes ArgoCD dry-run failures on first sync — flag as WARNING.
- When `kustomization.yaml` exists in same directory as new resource file, verify new file listed in `resources:`. Unlisted resource in Kustomize-managed directory will not be synced — flag as BLOCKER.

2. **Relocating a manifest** — when the change moves or renames a manifest, or the directory that holds it:

- Verify every other declaration of the same object is removed in the same change. Two files declaring one object give it two owners: whichever applies last wins, and the other reports drift forever. BLOCKER.
- Verify load-bearing metadata survives the move — `argocd.argoproj.io/*` annotations, tracking labels, and any selector a controller matches on. A relocated object that lost its `sync-wave` is not the same object. WARNING.
- Verify the controller that rendered the old location can no longer prune it. A directory that still renders something compares the rest of its set and deletes what disappeared; only a path that no longer exists stops the comparison. Moving the last file out of a directory and moving one of several are different changes. BLOCKER when the pruned object owns resources of its own.
- Verify the new location matches the glob the generator actually reads — name, depth and the segment that decides the namespace or destination. A directory the generator does not match is applied by nothing.

3. **The stop signal is the image's, not the convention** — when a change adds or edits a process that must shut down on termination, or the image it runs in:

- Verify the handler covers the signal the runtime actually delivers. A container is stopped with the image's `STOPSIGNAL`, which is not necessarily SIGTERM: `php:*-fpm` images declare SIGQUIT, and a non-interactive shell ignores that signal, so a TERM-only trap never runs and the pod waits out its grace period until SIGKILL. Read the image (`docker image inspect … --format '{{.Config.StopSignal}}'`) before accepting a handler that traps one signal. WARNING; BLOCKER when nothing else stops the process.
- Verify every trap is installed before the state it captures, and that any drain timer is stamped at the signal rather than after the wait returns. A mask snapshot taken before the handlers reports them missing; a clock started after the blocked call reports zero for a real drain.
- Verify the work between signals is bounded. A poll or blocking read that returns only on its own timeout delays the handler by that long, so require short slices or an explicit interrupt, and compare the bound against the grace period. WARNING; BLOCKER when the bound exceeds it.
- Verify the test delivers the real signal — the one the runtime sends — rather than the conventional one.

4. **A shared generator template is blast-radius-wide** — when the change edits an ApplicationSet, Helmfile, or any generator whose template serves many generated units:

- A field that selects the source _type_ applies to every unit, not only the one the change targets: adding a directory-mode block to a template that also generates kustomize units switches them all, dropping their patches and generated names. BLOCKER.
- A template that reads a per-unit key must fail closed for all of them, so verify every input carries it — one missing key stops the whole generator, not the incomplete unit. BLOCKER when the generator is what creates the objects.
- Verify per-unit options the hand-managed predecessors carried are expressed by the template. Adoption rewrites the generated unit's whole spec, so an option the template omits is silently lost on the next reconcile. BLOCKER when the option governs how a destructive apply behaves.

5. **Destructive cluster automation** — when the change adds something that deletes or mutates cluster objects on a schedule or watch (a CronJob that reaps objects, a controller, a cleanup Job):

- Verify every delete is **preconditioned on identity**, not just name: fetch the object's `uid` (or `resourceVersion`) and delete only while it still matches. Controller-owned names are reused — a StatefulSet `…-0` recreated between the read and the delete is a different object — so a name-only delete removes the healthy replacement. BLOCKER.
- Verify the code that runs under a privileged ServiceAccount is **immutable and unreachable by less-privileged principals**. A script loaded from a mutable ConfigMap, or a workload any principal allowed to create pods can point at that ServiceAccount, lets its editor exercise the SA's privileges. Prefer an immutable, content-addressed script and a namespace the lower-privileged principal cannot write. BLOCKER when the SA deletes cluster-wide.
- Verify the granted RBAC is the **minimum scope**. RBAC cannot express a field predicate ("only Failed", "only controller-owned"), so "it only deletes the right ones" is a claim about the **code**, not the role; confirm the code carries that fence and flag a cluster-wide delete without it. WARNING.
- Verify inventory handling is **failure-honest**: a failed list or parse exits non-zero rather than reporting success; a loop over a delimited record uses a non-whitespace delimiter or sentinels so an empty field cannot shift the rest; time parsing tolerates fractional seconds; and a genuinely-zero status is distinguished from a failed read. WARNING.
