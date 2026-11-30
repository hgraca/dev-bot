---
date: 2026-11-22
keywords: ["kctl-get", "cluster-access", "authorisation", "mcp-only", "kubectl"]
---

## `kctl-get` is an authorised exception to the MCP-only cluster rule

The k8s module requires cluster access through the `kctl-<key>` MCP servers and forbids an agent running the cluster client itself, including `devbot kctl run|exec`. On 2026-11-22 the project owner explicitly authorised `kctl-get` as an exception, because the mined session history showed the long cluster path retyped for every query (27.7 runs per session in the sessions it fired in). The tool never invokes the client directly: it delegates to `kctl`, so the generated kubeconfig and its context rules still apply, and the authorisation is recorded in the tool's own header so a future reader does not silently reverse it. Any further tool that wraps `kctl` needs the same explicit authorisation — the module rule stands for everything else.
