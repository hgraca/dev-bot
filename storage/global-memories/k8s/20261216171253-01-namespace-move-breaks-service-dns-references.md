---
date: 2026-12-16
keywords: ["k8s", "namespace", "dns", "service", "env"]
aliases: ["Could not resolve host after namespace move", "short service name cross namespace", "old namespace FQDN in env file"]
trigger-on: ["namespace-move", "k8s-service-dns"]
---

## Moving pods to a new namespace breaks DNS names that assumed the old namespace

A pod resolves a bare Service name (`http://cache`) only inside its own namespace, and a name like `myservice.old-ns.svc.cluster.local` stops resolving once that Service is gone from the old namespace; both patterns hide in env/config files written while the workload lived there. After moving a workload, audit its env files and secrets for short hostnames and old-namespace FQDNs: the short name fails at once in the new namespace, while the old-namespace FQDN keeps resolving against the old Service as long as it exists and breaks the moment it is deleted. A Kubernetes Secret injected with `envFrom` wins over the `.env` file because immutable Dotenv never overwrites existing process env, so verify which source supplies the key before fixing only the file. Failed lookups appear as error spans/logs carrying `cURL error 6: Could not resolve host: <name>` — query those to find every broken reference.
