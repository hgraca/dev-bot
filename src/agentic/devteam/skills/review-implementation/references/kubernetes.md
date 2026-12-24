---
name: review-kubernetes
description: "Review checks: Read when the diff touches a Kubernetes manifest or a container process."
---

# Kubernetes

Read when the diff touches a Kubernetes manifest or a container process.

Numbered 1..21 within this file.

1. **Kubernetes Manifest Consistency** — when changeset includes Kubernetes YAML manifests (any file with `apiVersion` and `kind`):

- When multiple resources share same `apiVersion`/`kind`, verify they have consistent ArgoCD annotations (`sync-wave`, `sync-options`). Inconsistent annotations across resources of same kind is WARNING.
- When resource uses Custom Resource `apiVersion` (not core `v1`, `apps/v1`, `batch/v1`, `networking.k8s.io/v1`, etc.), verify it has `argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true` if CRD installed by another Application in same changeset. Missing this annotation causes ArgoCD dry-run failures on first sync — flag as WARNING.
- When `kustomization.yaml` exists in same directory as new resource file, verify new file listed in `resources:`. Unlisted resource in Kustomize-managed directory will not be synced — flag as BLOCKER.

2. **Relocating a manifest** — when the change moves or renames a manifest, or the directory that holds it:

- Verify every other declaration of the same object is removed in the same change. Two files declaring one object give it two owners: whichever applies last wins, and the other reports drift forever. BLOCKER.
- Verify load-bearing metadata survives the move — `argocd.argoproj.io/*` annotations, tracking labels, and any selector a controller matches on. A relocated object that lost its `sync-wave` is not the same object. WARNING.
- Verify the controller that rendered the old location can no longer prune it. A directory that still renders something compares the rest of its set and deletes what disappeared; only a path that no longer exists stops the comparison. Moving the last file out of a directory and moving one of several are different changes. BLOCKER when the pruned object owns resources of its own.
- Verify the new location matches the glob the generator actually reads — name, depth and the segment that decides the namespace or destination. A directory the generator does not match is applied by nothing.
- Search the moved app for the old namespace written literally — command hints and comments (`-n <old>`), example snippets, env fallback defaults and namespace-qualified service DNS names — and update each. A move leaves stale instructions beside correct manifests. WARNING.
- For a namespace move, check the runtime consumers that reach the app by a namespace-qualified name: other repositories' env defaults, code fallbacks and tests, and any allowlist that names the old namespace. A consumer that still resolves the old namespace fails after its resources are pruned; require the qualified name updated and deployed in the same rollout window. WARNING; BLOCKER when a consumer would resolve the old namespace after its resources are pruned.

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

11. **A chart's pinned image matches the version the chart was written for** — when the diff installs or upgrades a Helm chart and overrides its image tag or digest:

- Read the chart's `appVersion` from the pinned chart package (`Chart.yaml`) and compare it with the overridden image reference. A chart's config schema and rendered startup contract ship with its `appVersion`: an older image can reject new config (`field … not found` at startup) and a newer one can ignore fields the chart renders. Require the override to equal `appVersion` unless a test proves the combination works, and pin the expectation in the chart test so a later chart bump cannot silently drift.
- Verify the rendered Deployment actually runs the chosen image (chart templates may honour a `tag`, an explicit `image` map or neither).
- WARNING; BLOCKER when the overridden image rejects the chart's rendered configuration or silently ignores it.

12. **A default-deny NetworkPolicy admits the health probes its controller runs** — when the change adds or edits a default-deny ingress policy for pods whose chart or manifest declares liveness/readiness/startup probes:

- Locate each probe's port and scheme in the rendered workload (a chart may gate probes on a flag or move them onto a metrics port), then confirm an ingress rule admits the probe source on that port. Kubelet probes come from a node address rather than a pod selector, so a policy that admits only in-cluster peers blocks them in a cluster where the CNI enforces policy against node traffic; admit the node/edge CIDR variables on the probe port.
- Verify a chart flag that enables probes is not left on a port the policy keeps closed, and that turning the flag off does not silently drop the probes.
- WARNING; BLOCKER when the workload can never become Ready (or loses its liveness probe) because the policy denies the probe port.

13. **A default-deny egress rule names its destinations** — when the change adds egress rules to a NetworkPolicy:

- Flag any rule with no `to` selector (and DNS rules with a selector but no port restriction): without `to` it permits every destination the protocol/port allows, so an explicit "only the central API" comment beside a bare `- ports: [443]` is an internet-wide grant. Either constrain the destination, or state the limitation in the rule comment and the module docs (hostname allowlists need L3/L4 knowledge of rotating CDN addresses or an L7 egress proxy).
- Check the `except:` / CIDR variables cover the cluster ranges so the rule cannot open an internal path it meant to keep closed.
- WARNING; BLOCKER when a default-deny policy exists only to narrow egress and the added rule reopens it to all destinations.

14. **A cross-namespace reference is enabled at the controller that resolves it** — when the change has a controller or gateway reference an object in another namespace (an entrypoint middleware in a route's namespace referenced from the controller's namespace, a provider watching CRDs elsewhere):

- Verify the controller's provider flag that allows cross-namespace references is set explicitly (many default to false — e.g. a Gateway/Ingress provider's `allowCrossNamespace`), rather than relying on the API server accepting the object. A reference the controller rejects fails silently as a missing middleware/route.
- Assert the effective runtime configuration in a test — the rendered controller arguments or a live check — because an accepted Custom Resource proves only admission.
- WARNING; BLOCKER when traffic is meant to pass through the cross-namespace object and the controller silently drops it.

15. **A selector names the pods its object governs** — when the change adds or edits a namespaced object that selects pods (a PodDisruptionBudget, Service, ScaledObject/HPA or ServiceMonitor):

- Compare every selector (`matchLabels` and `matchExpressions`) with the workload's pod-template labels. The object can apply cleanly, report Healthy and select zero pods: a PodDisruptionBudget with a stale selector protects nothing, and a Service with one has no endpoints. WARNING; BLOCKER when the workload would have no endpoints.
- Check the moved or copied object too — a selector carried verbatim into a new namespace can stop matching the pods there — and flag a single-replica PodDisruptionBudget that uses `minAvailable` instead of `maxUnavailable: 1`, because the percentage rounds up and blocks every drain. WARNING.

16. **A rebuilt artefact that running pods mount is published versioned and the consumers rolled** — when a host-side, init or sidecar build writes data a live workload reads from a shared volume (a built graph, an index, a cache):

- Follow what an unchanged pod template does on the next apply: `kubectl apply` does not restart pods when nothing in the template changed, so they keep reading the old path (or the files they mapped) while the build replaces it in place. Require a new versioned directory plus an atomic pointer swap (never overwriting a mapped file in place), and an explicit rollout of every consuming Deployment after a successful rebuild.
- Confirm the manifest reads through the pointer so a fresh install and a rebuilt one resolve the same path, and that the success stamp is written only after the artefact is complete and readable by the pod's (often non-root) user — a build running as root can leave files a non-root pod cannot open.
- Require a check that the rollout path runs when the artefact changed and is skipped when it did not.
- WARNING; BLOCKER when running pods serve stale or partially overwritten data.

17. **A policy admitting ingress to a LoadBalancer service names the source the packets really carry** — when the change adds or edits a NetworkPolicy for pods behind a LoadBalancer or NodePort Service:

- Check the source address that arrives after the service dataplane's DNAT/SNAT: with the default `externalTrafficPolicy: Cluster`, kube-proxy or klipper can rewrite the client source to a node or cluster address, so a rule admitting only the external client CIDR drops the traffic it exists to allow. Admit the node and cluster ranges too, or set `externalTrafficPolicy: Local` so the client source is preserved.
- Verify the rule for every protocol the Service publishes, and against the path clients really dial rather than the manifest's assumption about the source address.
- WARNING; BLOCKER when every client request or media flow is refused after an otherwise-correct apply.

18. **An annotation or label check resolves the object's own metadata, not a nested pod template** — when the change adds or edits a check, selector or script that keys on a Kubernetes label or annotation (a hook classification, a required marker, a policy exemption):

- Resolve the field at the path the semantics attach to: the object's own `metadata.annotations` or `metadata.labels`. A pod template carries its own `metadata` block, so a check that searches the rendered text or any depth matches the template's annotation and classifies a plain object as one the rule governs — a Job without the hook annotation passing as a hook Job, a workload without the marker passing as marked. Read the structured field at the exact path, as the controller acting on it does.
- Require a fixture where only the nested pod-template annotation is present and assert it is rejected, beside the object-level case that is accepted — the two together pin the path.
- WARNING; BLOCKER when the check decides a deployment guarantee (a required marker on the workload, a hook classification that gates mutation).

19. **A read-only root filesystem gives every temp path a writable volume with usable ownership** — when a workload sets `readOnlyRootFilesystem` or runs as a non-root user and code, hooks, init containers or exporters write under `/tmp` or another cache/runtime path:

- Enumerate every temp, cache and runtime path the process writes — including ones hidden inside libraries and invoked commands — and mount a writable volume (for example an `emptyDir` with `sizeLimit`) at each. A path baked into the image stays read-only unless a volume is mounted over it.
- Make the volume writable by the runtime user: chown/chmod it from an init container that mounts the same volume, and do not rely on changing permissions in the image layer or on a directory left `root:root`.
- Verify by running the actual command or export inside the pod, or with a manifest test that pins the mount and ownership; a value in a chart is not proof the process can write.
- WARNING; BLOCKER when an export, build, session or cleanup fails at runtime on an unwritable temp path.

20. **A static PV/claim pair is tied to its volume so the binder cannot swap owners** — when a change adds or edits static PersistentVolumes and PersistentVolumeClaims:

- Two PVs sharing `storageClassName`, capacity and `accessMode` are interchangeable to the binder: a claim created by one component (especially when applying that component alone) can bind the other component's PV, and the leftover PV then binds the second claim — both pods mount the wrong data. Pin each claim with `spec.volumeName`, and make the siblings unmatchable (a distinct capacity or `storageClassName`), because an unpinned sibling can otherwise take a shared-size PV first.
- Verify the binding by asserting the claim's `volumeName` against its PV in the manifest test — manifest order and object names are not binding rules.
- WARNING; BLOCKER when two components can bind each other's volumes and mount the wrong data.

21. **A bootstrap path never waits on the state it exists to create** — when the change adds a hook, Job or Service that initialises a workload which reports unready until initialised:

- A gate that wants the resource healthy before the hook runs cannot let a hook make an unready resource healthy: the gate never opens, the hook never starts and the sync waits forever. Require the initialising Job to be an ordinary resource applied in the same wave — the sync waits for the Job to complete, by which time the workload is ready — and flag a post-sync hook whose completion a synced resource's health depends on. A Job whose pod template changes on re-apply needs an apply mode that tolerates the immutable, API-generated selector (force/recreate, never a plain replace of a selector-less manifest). BLOCKER.
- A headless Service publishes only ready pods in DNS, so a bootstrap client dialling it before the workload is ready cannot resolve it. Give the bootstrap its own Service with `publishNotReadyAddresses: true`; never set that flag on the Service the ingress or ordinary consumers use, because addresses published that way read as ready and traffic reaches a pod that is not serving. BLOCKER when the flag is on the shared Service.
- Check the bootstrap pod's NetworkPolicy path: a pod that does not carry the workload's selector labels is not governed by its policies, so the rule admitting the bootstrap source to the workload's admin port must exist explicitly. WARNING.
