---
date: 2026-12-07
keywords: ["helm", "chart-major", "moved-values", "helm-template"]
aliases: ["values migration", "chart 1.0.0 breaking", "moved config key"]
---

## A chart major can refuse to render until you move every moved value key

SigNoz chart 1.0.0 renamed values (`clickhouse.zookeeper.*` → top-level `zookeeper.*`) and the chart renders with a validation template that **fails the render** with `N values must change before the chart can be installed`, naming each stale key. That makes `helm template -f <values> …` a cheap, complete pre-flight for a chart-major bump: run it before touching the cluster and move keys until the render is clean. Two classes of key slip through silently and must be checked by hand against `charts/<name>/UPGRADING.md`: keys under a dependency subchart (renamed there, not validated by the parent) and `global.*` overrides on subcharts. Corollary: a chart major may also *change defaults* (Keeper replacing ZooKeeper) without failing the render, so read the upgrade notes for both.
