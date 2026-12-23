---
date: 2026-11-20
keywords: ["kubectl", "k8s", "catalogue", "migration"]
supersedes: ["learnings/20261120171500-02-kubectl-catalogue-identity-and-labels.md"]
---

# The catalogue key names the MCP server; `name` names the AWS cluster

Final shape of `kubectl.clusters`, after the roles were swapped once and settled:

```jsonc
"clusters": {
  "<ORG>":      { "name": "<ORG>" },       // kctl-<ORG>,      AWS <ORG>
  "<ORG>-prd": { "name": "<ORG>-prd" }    // kctl-<ORG>-prd, AWS <ORG>-prd
}
```

- **key** — the `kctl-<key>` MCP server, the kubeconfig cluster object, the
  `devbot-<key>` user, the context fallback, and the entry the project selection
  lists. This is what a human and the project name match on.
- **`name`** — the AWS EKS cluster: the string `aws eks describe-cluster --name`
  and `aws eks get-token --cluster-name` receive. **Required**; nothing is
  inferred from the key.
- `devbot kctl exec <cluster>` takes the key only — the AWS name is refused, so
  one identifier serves agents and humans.
- The render record sidecar is `<project>.rendered` and holds the rendered keys;
  staleness compares the exec args (AWS names) against the catalogue's `name`
  values and the cluster objects against the keys.

**Validation refuses, and prunes before it does**: a non-object entry, a key or
`name` that is not a plain name, a missing or non-string `name`, a non-string
`context`, a duplicate effective context (`context` falling back to the key). A
duplicate `name` is allowed — two entries may point at one cluster with
different contexts.

**The 1.20.0 migration** converts the array (there was never a 1.20 release, so
its logic was rewritten in place rather than versioned again): each entry
`{ "name": "X" }` becomes `{ "X": { "name": "X" } }`, so no `kctl-*` server
renames and no selection changes. The down half rebuilds the array from each
entry's AWS `name` **and** repoints every project's selection from the key to
that name, because a key that differs from the AWS cluster does not exist in the
array form.

**The intermediate object shape is not migratable.** The first cut of 1.20 keyed
by the AWS name with `name` as the label; that shape is structurally identical to
the final one, so no migration can tell them apart. It never shipped — no 1.20
tag exists — and a machine that ran it needs its catalogue re-keyed by hand.
