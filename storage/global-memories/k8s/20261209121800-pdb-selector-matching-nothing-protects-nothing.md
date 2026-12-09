---
date: 2026-12-09
keywords: ["k8s", "pdb", "poddisruptionbudget", "selector", "drain"]
aliases: ["expectedPods 0", "PDB protects nothing", "disruptionsAllowed 0"]
trigger-on: ["poddisruptionbudget-review", "node-drain-safety"]
---

## A PodDisruptionBudget whose selector matches no pod protects nothing, silently

A PDB whose selector no pod carries is created without error and reports `expectedPods: 0`, `currentHealthy: 0`, `disruptionsAllowed: 0`; it never blocks a drain and never protects anything, so a two-replica workload can lose both pods to a single node drain. `disruptionsAllowed: 0` reads as "protected" at a glance, which is what hides it — the tell is `expectedPods` against the workload's replica count, so verify that number rather than the disruption budget. The usual cause is a label that drifted from the workload (a service renamed `x` to `x-api` while its PDB kept `x`), and it can stay broken for months because nothing fails: the only symptom is the occasional correlated eviction that nobody traces back. Assert `expectedPods > 0` for every PDB in CI against the rendered workloads.
