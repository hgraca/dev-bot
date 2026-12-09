---
date: 2026-12-09
keywords: ["k8s", "eks", "launch-template", "nodegroup"]
aliases: ["eks-a4c8f5b0", "update-nodegroup-version", "derived launch template", "launch template drift"]
trigger-on: ["eks-managed-nodegroup", "nodegroup-launch-template-update"]
---

## An EKS managed node group runs EKS's own copy of the launch template, not the one you passed

When a managed node group is created with a custom launch template, EKS derives its own `eks-<uuid>` template from it and points the auto scaling group at that copy. The instances therefore carry `aws:ec2launchtemplate:id/version` tags naming the derived id and a version far past what the user template holds — one bump per node group update — while `describe-nodegroup` keeps reporting the original name and version, so the two answers disagree and the derived one is what actually launches instances. `update-nodegroup-version` accepts only the launch template id or name used at creation, so passing the derived id fails and a disk or AMI change has to be a new version of the *user* template. That call has no `--update-config` (update config is a separate API, set on the node group), and it rejects `--release-version` whenever the launch template itself carries an `ImageId`: give one or the other, never both. A user template that holds almost nothing (just a tag) is not a mistake — EKS fills in AMI, security groups and instance profile from the node group config, which is why rolling onto a new version of it cannot silently change them.
