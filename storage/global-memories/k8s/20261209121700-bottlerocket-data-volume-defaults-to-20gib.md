---
date: 2026-12-09
keywords: ["k8s", "bottlerocket", "ebs", "launch-template", "block-device-mapping"]
aliases: ["xvdb", "20Gi", "node data volume", "diskSize"]
trigger-on: ["bottlerocket-node-volume", "eks-node-disk-size"]
---

## A Bottlerocket EKS node's data volume is 20 GiB unless the launch template maps it

The AWS Bottlerocket AMI defines both `/dev/xvda` (2 GiB root) and `/dev/xvdb` (20 GiB data), so a launch template with no `BlockDeviceMappings` inherits a 20 GiB `/var` — small enough to exhaust on a node carrying a few dozen pods and their images, which then evicts under DiskPressure. A launch template block device entry overrides or merges with the AMI's mapping per device name and needs no snapshot id, so growing it is one entry — `{"DeviceName":"/dev/xvdb","Ebs":{"VolumeSize":50,"VolumeType":"gp3","DeleteOnTermination":true}}` — plus `create-launch-template-version --source-version <current>`, which inherits every other parameter. Setting the type explicitly matters: the AMI's volume is gp3 and an inherited default could land on gp2. Only nodes launched after the change get the larger volume, so the node group must roll; confirm by reading the instance's `/dev/xvdb` size from `describe-volumes`, not the template.
