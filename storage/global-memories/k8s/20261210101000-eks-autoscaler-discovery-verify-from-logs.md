---
date: 2026-12-10
keywords: ["k8s", "cluster-autoscaler", "eks", "discovery"]
aliases: ["empty nodegroup tags autoscaler", "asg tags discovery"]
trigger-on: ["eks-cluster-autoscaler-discovery"]
---

## EKS cluster-autoscaler discovery depends on ASG tags, not the managed-nodegroup tag map

An EKS managed node group's `tags` map can be empty while cluster-autoscaler still discovers its Auto Scaling group: the `--node-group-auto-discovery=asg:tag=…` flags match tags on the ASG resource, which can carry the `k8s.io/cluster-autoscaler/enabled` and `k8s.io/cluster-autoscaler/<cluster>` tags independently of the node group's own `tags`. Do not conclude "autoscaler cannot see this node group" from an empty `DescribeNodegroup.tags`; confirm from the autoscaler's own logs instead — a line like `Updated ASG cache for <asg>. min/max/current is …` proves discovery, while `no node groups` / `0 ASGs` proves the opposite. Reconcile the two tag locations when bringing the node group under IaC so the tags live on one consistent object.
