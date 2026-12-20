---
date: 2026-12-19
keywords: ["k8s", "persistentvolume", "persistentvolumeclaim", "storageclass", "binding"]
---

## Static PVs with the same class, size and access mode bind interchangeably

Two static PersistentVolumes sharing `storageClassName`, capacity and `accessMode` are
indistinguishable to the PV/PVC binder. A claim created by one component (for example when applying
that component alone) can bind the other component's PV, and later the other claim binds the leftover
PV — both pods mount the wrong data. Make the pair deterministic: set `spec.volumeName` on each PVC to
its PV and give the PVs distinct capacities (a smaller PV cannot satisfy a larger claim), or give each
pair its own `storageClassName`/selector. Relying on manifest order or naming is not a binding rule.
