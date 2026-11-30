---
date: 2026-11-29
keywords: ["k8s", "networkpolicy", "egress", "apiserver", "ipblock"]
aliases: ["ECONNREFUSED 10.43.0.1:443", "networkpolicy blocks api server", "kubelet 6443 rewrite"]
---

## A pod that calls the Kubernetes API needs the node range, not the service CIDR

An egress NetworkPolicy that allows only the service CIDR on 443 (`10.43.0.0/16` on k3s) and then any address on 6443 does not describe the API server, and the honest attempt — `namespaceSelector` — cannot either, because the apiserver is not a pod. A client inside the cluster dials the `kubernetes` Service (`10.43.0.1:443`); kube-proxy rewrites that to a node address on **6443**, so the policy is evaluated against a destination the manifest never named. The symptom is `connect ECONNREFUSED 10.43.0.1:443` in the client's log, which reads as "the API is down" rather than "a rule refused it". The working shape is two rules: the service range on 443 (where the process dials) plus the **node CIDR** on 6443 — on k3d that is the `198.18.0.0/15` range the node reports as its internal IP, and on the project's staging topology the `172.31.0.0/16` named by other policies. Verify by watching the controller's log go quiet: the failure repeats every tick, so silence is the evidence.
