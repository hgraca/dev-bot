---
date: 2026-12-09
keywords: ["k8s", "eks", "autoscaler", "cloudtrail", "nodegroup"]
aliases: ["who is deleting my nodes", "node churn with scale-down disabled", "TerminateInstanceInAutoScalingGroup"]
trigger-on: ["node-churn-diagnosis", "eks-nodegroup-rollout"]
---

## Nodes disappearing with scale-down disabled: check who terminated them before blaming the autoscaler

Two different actors produce identical-looking ASG activity, both reported as "in response to a user request":

- **cluster-autoscaler** calls `SetDesiredCapacity`; CloudTrail shows it under the autoscaler's IRSA role with `userAgent … cluster-autoscaler/vX.Y.Z`.
- **An EKS managed node group update** calls `TerminateInstanceInAutoScalingGroup` as the IAM user `EKS`, one node at a time, after `UpdateNodegroupVersion` (which is what creates the new launch-template version).

How to tell them apart in one pass: `LookupEvents` for `EventName=SetDesiredCapacity` — an autoscaler that is not scaling produces **zero** events, which is itself the proof its flag is working (cross-check `cluster-autoscaler-status`: a disabled scale-down shows `scaleDown: {lastProbeTime: null, status: NoCandidates}`). Then `LookupEvents` for `UpdateNodegroupVersion` / `TerminateInstanceInAutoScalingGroup`.

Practical consequence: a node-group rolling update drains nodes exactly like a scale-down, so it can produce the same "pod evicted mid-termination, left in Failed" symptom. Do not attribute incident evidence to the autoscaler without the CloudTrail actor.
