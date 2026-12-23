---
date: 2026-12-23
keywords: ["k8s", "clickhouse-operator", "altinity", "statefulset", "reconcile"]
trigger-on: ["clickhouseinstallation-reconcile", "altinity-operator-stuck"]
---

## Altinity operator stalls mid-reconcile when the host crashloops after a pod-template change

A ClickHouseInstallation spec change that adds a pod-template field (e.g. `envFrom` for a Secret) together with a config change that makes ClickHouse fail at startup (`config.d/storage.xml` pointing at an object store whose credentials are not yet in the pod) deadlocks the Altinity operator: the reconcile applies the ConfigMaps first (so the crashing config lands immediately), runs `hostSoftwareRestart`, logs `Host software restart ok`, and then goes silent — `status.status: InProgress`, the poller logging `Poll():<ns>/<name>:WAIT` every 5 s, and the StatefulSet never updated. The host can never become ready because the env it needs is in the pending StatefulSet diff, and the operator waits for readiness before applying it. The crash itself shows as `403 AccessDenied` / `S3_ERROR` from `AWSClient` in the ClickHouse log, with an anonymous request. Breaking it: `kubectl rollout restart deployment/<operator>` — the fresh operator process reconciles, writes `envFrom` into the StatefulSet, the pod restarts with the credentials and comes up. Restarting the ClickHouse pod does nothing (the STS still lacks the field), and deleting the CHI's stuck status is not needed. Check the StatefulSet's own `spec.template.spec.containers[*].envFrom` rather than the CR: the CR can carry the new field while the STS does not.
