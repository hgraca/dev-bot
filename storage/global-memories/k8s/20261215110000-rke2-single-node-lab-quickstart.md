---
date: 2026-12-15
keywords: ["k8s", "rke2", "multipass", "kubectl"]
aliases: ["RKE2 quickstart", "single-node RKE2 lab", "rke2-server install"]
---

## RKE2 single-node lab on a macOS Multipass VM: install, verify, wire kubectl

RKE2 is a Linux node agent, so on macOS boot an Ubuntu arm64 VM first (`multipass launch 24.04 --name lab --cpus 3 --memory 4G --disk 20G`); `brew install --cask multipass` installs a `.pkg` that prompts for a sudo password in a TTY, which an agent shell without a TTY cannot complete — the user runs it. Inside the VM: `curl -sfL https://get.rke2.io -o get-rke2.sh`, skim it, `sudo sh get-rke2.sh`, `sudo systemctl enable rke2-server`, `sudo systemctl start rke2-server`. `systemctl start` prints nothing on success and blocks until ready; the first start sits in `activating (start)` for 1–3 minutes while image tarballs import and etcd bootstraps, so verify with `systemctl status rke2-server` (expect `active (running)`) and watch `journalctl -u rke2-server -f` (`-u` = unit, `-f` = follow). The `helm.cattle.io` events are RKE2's built-in Helm controller installing its bundled addons (Canal CNI, CoreDNS, Traefik, metrics-server, snapshot-controller, Gateway API CRDs) into `kube-system`. To wire kubectl: copy root-owned `/etc/rancher/rke2/rke2.yaml` to `~/.kube/config`, `chown` it, and add `/var/lib/rancher/rke2/bin` to PATH (not on PATH by default); `kubectl get nodes` should show the single node `Ready` with roles `control-plane,etcd`.
