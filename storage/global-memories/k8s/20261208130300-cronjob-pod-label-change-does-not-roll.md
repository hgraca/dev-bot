---
date: 2026-12-08
keywords: ["k8s", "cronjob", "labels", "rollout"]
aliases: ["cronjob no rollout", "pod template label not applied", "next job picks up label"]
---

## A pod-template label change rolls a Deployment but never a CronJob

Adding a label to `spec.template.metadata.labels` changes the Deployment's ReplicaSet, so its pods are replaced within seconds — but a CronJob has no roll: the change applies only to Jobs it creates afterwards, and the currently running Job keeps the old template forever. After changing a CronJob's pod template, verify against the newest Job's pod (`kubectl get pods -l job-name=<cj>-<minute>` and read the label), not against the CronJob object, and expect the change to be invisible until the next scheduled run — a daily job shows nothing for up to 24 hours, and a Job created before the edit will never carry it. The same asymmetry caught a `service.name` gap that looked like "ArgoCD has not synced" when in fact the Deployment had rolled and only the Job had not.
