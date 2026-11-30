---
date: 2026-11-27
keywords: ["devbot", "kctl", "kubectl", "mcp", "kubeconfig"]
trigger-on: ["devbot-kctl-static-cluster", "devbot-kubectl-catalogue"]
aliases: ["kctl server missing", "cluster not in the MCP tool list", "static kubeconfig catalogue entry"]
---

## A `kctl-<key>` server comes from the global `kubectl.clusters` catalogue, and a static entry still needs `name`

A project's `.devbot.project.jsonc` `"kubectl": ["<key>"]` opts into a catalogue
key, but the key has to exist in the **global** config's `kubectl.clusters` or
nothing renders: no `~/.kube/devbot/<project>-<8hex>.yaml`, no
`.agents/mcp-runtime/k8s-<key>.json`, no `kctl-<key>` server. The failure is
silent — the project simply has no cluster access. For a k3d or other
machine-local cluster the entry is static and needs no AWS profile:

```jsonc
"kosmos": {
  "type": "static",
  "name": "kosmos",                                  // required, even though unused
  "kubeconfig": "/abs/path/to/.kube/config",
  "context": "k3d-kosmos"                            // must exist in that file
}
```

`src/agentic/k8s/init.sh` validates the **whole** catalogue from JSON before
rendering, and line ~568 refuses any entry without a string `name` — even a
static one, where the field is never read. The render also reduces the static
file to the named context with `kubectl config view --minify --flatten --raw`,
so a context that is not in the file drops the entry with a warning rather than
failing. The servers are published from the **rendered** set, never the
selection: after editing either config, `devbot reinit <project>` and a harness
config reload are what make the server appear.
