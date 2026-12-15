---
name: review-kubernetes
description: "Review checks: Read when the diff touches a Kubernetes manifest or a container process."
---

# Kubernetes

Read when the diff touches a Kubernetes manifest or a container process.

Numbered 1..10 within this file.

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

6. **A chart values change is proven by rendering, never by reading the values** — when the diff edits a Helm chart's `values.yaml` (or an `app.yaml` that points at a chart):

- Verify the value reaches the object it configures by rendering with **that values file** and reading the field back from the output: `helm template <release> <chart> --repo <url> --version <ver> -n <ns> -f <values.yaml>` then select the workload's container and print its `resources`. A key the chart does not read — a top-level `resources:` where the chart expects it nested under a component key — renders successfully with the field **absent**, and no warning is emitted. BLOCKER when the change claims to set requests, limits, replicas or a probe and the rendered object does not carry it.
- Verify the values file the change edits is the one the workload actually consumes. A chart deployed from a directory whose `app.yaml` names a different values source, or from a second source that overrides it, leaves the edited file inert. Range an object the change did not touch to confirm the render reflects these values at all.

7. **A repetitive or generated manifest edit is asserted against object structure, not against a successful build** — when the diff adds the same block to many manifests, or the additions were produced by a script:

- Verify each addition landed on a **valid parent**. A textual insertion keyed on a line pattern matches every line of that shape — `- name:` is an environment variable, a volume, a volume mount and a container alike — so the block can land where the schema has no field for it. Assert the property on the rendered object: every object carrying the added key must also be the kind that may carry it (a container has an `image`; an env var, volume and mount never do). BLOCKER. `kustomize build` and `helm template` both succeed on unknown fields, so a clean render is not evidence.
- Verify **coverage is an inventory, not a list**: enumerate every unit of the class the change targets from the repository, then report the units the diff left untouched, rather than trusting the diff to be complete. A class with several forms (workload kinds, manifest shapes, multi-document files) is where a partial sweep hides, and a multi-document file is missed entirely by any reader that stops at the first document. BLOCKER when a claimed-complete change leaves a unit unset.

8. **A schedule's time zone is pinned, not assumed** — when the change adds or edits something that fires on a clock (a `CronJob`'s `schedule`, a timer, a cron entry):

- Verify the manifest pins the zone or states which one applies. An unset `timeZone` means the controller's own zone, so the hours the object fires are a property of the cluster rather than of the file: a controller reconfiguration moves every run silently, and no diff records it. Pin the zone (a `CronJob` accepts `timeZone: Etc/UTC`) or name the dependency in the manifest. WARNING.
- Verify every comment, annotation or docstring that renders the schedule in a **second** zone is right in both halves of the year. A UTC schedule described with one winter offset is wrong for the other half wherever daylight saving exists, and the comment outlives the review that could have caught it. Prefer the pinned zone's own times, or name no second zone at all. WARNING.

9. **A snapshot quiesces every writer of its data, not only the application's fence** — when the change adds or edits a backup, snapshot or restore of mutable state held by a workload:

- Enumerate every process that can write the store: the application's web and worker processes, its sidecars, and any out-of-band client holding store credentials (a direct object-store or database client). A fence around the application's own access does not stop the rest, so require every writer to be stopped or fenced before the first snapshot and held that way through the copy; when the store's claims cannot be mounted beside its pod, stop the store itself rather than copying live.
- Treat the handoff of a claim as free-then-take: a helper that mounts a ReadWriteOnce claim waits for every pod holding it to be deleted, including a terminating pod from an interrupted scale-down; a store whose stop or helper deletion cannot be confirmed stays stopped and fenced, never started beside its helper.
- On restore, stop every consumer of the store before replacing its data and start them only after the store and its credentials are restored — a consumer left running reads the half-restored state.
- WARNING; BLOCKER when a writer or consumer can run through the snapshot or restore, or a claim can be mounted while its pod still holds it.

10. **A backup carries the runtime credentials its data needs, and validates archived objects before applying them** — when a backup or restore includes secrets, keys or generated manifests:

- List the credentials the restored data depends on that the system generates at runtime — access keys, service tokens, per-user credential Secrets — and require them to travel with the archive; a fresh cluster cannot recreate credentials whose records live only inside the backed-up metadata.
- Validate every archived object before applying it: it must be the expected kind, carry the expected owning name prefix and belong to the target namespace (with no duplicates), because the restore applies it with the operator's credentials. Reject the whole archive rather than applying a misidentified item.
- Restart consumers that cache the credentials after reapplying them, so no process keeps using the old values.
- WARNING; BLOCKER when a restore leaves restored data unusable, or applies an archived object of unverified identity.
