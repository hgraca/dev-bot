---
date: 2026-12-07
keywords: ["signoz", "clickhouse-keeper", "altinity", "chk", "migration"]
aliases: ["scale chk statefulset reverts", "zookeeper to keeper", "keeper quorum two"]
---

## ClickHouse Keeper is operator-managed: suspend the CHK, never scale its StatefulSet; and never run two replicas

The bundled `signoz` chart installs Keeper through the Altinity ClickHouseKeeperInstallation. Its StatefulSet is a rendering of the CR, so `kubectl scale sts … --replicas=0` is drift the operator corrects — during a ZooKeeper→Keeper conversion that means a Keeper Pod can come back mid-conversion and write its own changelog over the converted snapshot. Stop it with `kubectl patch chk <name> --type merge -p '{"spec":{"suspend":true}}'` and confirm the `SUSPEND` column is `true` before scaling. Related sizing fact: Keeper is Raft, so `replicaCount: 2` is worse than 1 — a two-node ensemble needs both nodes for quorum and tolerates zero failures, while one node has no quorum to lose. Use 1 or 3. Each replica also needs its own static PV on a cluster with no dynamic provisioner.
