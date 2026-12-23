# Kubernetes access — the project's entry points, or the MCP

**Never type `kubectl` (or `k`) in a shell.** Read the cluster through the
`kctl-<key>` MCP servers, and change it through the project's own commands — its
`make` targets and the scripts committed to the repository — which run kubectl
against the project's own kubeconfig themselves.

What is forbidden is the **direct** call, because it picks a cluster by accident:

- `kubectl`, and the `VAR=… kubectl` prefix;
- `kubectl` inside a runner (`bash -c`, `xargs`, `ssh host …`, `docker exec …`);
- `k` — the same client, so just as prohibited;
- `devbot kctl run` and `devbot kctl exec` — they run kubectl and are the human's
  CLI, not an agent escape hatch;
- `~/.kube/config` — its contexts are SSO exec contexts that expire, and they are
  not this project's cluster.

What is allowed, and expected, is the project's own entry point: its `make`
targets, and the scripts the repository ships. They pass the project's kubeconfig
explicitly, or run inside a pod, so they reach the right cluster by construction —
and they are reviewed, tested code. A target is a decision the project made once;
a hand-typed kubectl is the same decision made again, by hand, without it.

The shipped guard rules still block the direct forms as a backstop. They are a
backstop, not the rule: a hook sees a shell command, not what a Makefile recipe
does — which is exactly why the entry points are the allowed path.

The reason is not stylistic. Each project gets its own generated kubeconfig
(`~/.kube/devbot/<project_name>-<8-hex>.yaml`) holding only the clusters it
selected, reached with the devbot AWS profile. Hand-running `kubectl` bypasses
that boundary, and an answer read from the wrong cluster gets reported as the
right one.

## Use the MCP servers instead

Each cluster the project selected appears as its own MCP server, named after the
catalogue key — `kctl-<key>`.

| Server       | One tool  | Target                      |
| ------------ | --------- | --------------------------- |
| `kctl-<key>` | `kubectl` | that cluster's context only |

The tool takes kubectl's own argv:

```jsonc
// kctl-<ORG>-dev → kubectl
{ "args": ["get", "pods", "-n", "core"] }
{ "args": ["logs", "-n", "core", "deploy/transfers", "--tail=100"] }
{ "args": ["get", "applications", "-n", "argocd"] }
{ "args": ["apply", "-f", "-"], "stdin": "…manifest yaml…" }
```

Rules for calling it:

- **One element per argument.** `["get","pods","-n","core"]`, not
  `["get pods -n core"]` — no shell parses it, so quoting is never stripped.
- **No leading `kubectl`.** The server already runs it; a leading `kubectl` or
  `k` is refused.
- **No `--context`, `--kubeconfig`, `--server`, `--cluster`, `--user`,
  `--token`, `--as`, `--as-group`, `--as-uid`, `--username`, `--password`,
  `--proxy-url`, `--tls-server-name`, `--client-*`,
  `--certificate-authority`, `--insecure-skip-tls-verify`.** The server owns
  the target and refuses them.
- **No `kubectl config` write subcommands** (`set*`, `unset`, `use-context`,
  `delete-*`, `rename-context`), and **no `config --raw`**: the first rewrites
  the generated kubeconfig (retargeting every later call for this cluster), the
  second prints its credentials into your context. `config view` and
  `get-contexts` still work, redacted.
- **Use the server named for the cluster you mean.** Reaching staging through
  `kctl-<ORG>` is not possible — that is the point, not a limitation to work
  around.

What comes back — **one text string, never a `{ stdout, stderr }` object**:

- **A command that finished**: stdout, then a block prefixed `[stderr]` (the
  `kctl.sh` context banner lands there), then `[exit N]` when the exit code is
  non-zero.
- **A timeout kill**: the kill sentence, then whichever of the two streams had
  content — unlabelled, and not both.
- **Rejected arguments**: the validation message alone.
- `isError` is set by all three: a non-zero exit (which appends `[exit N]`), a
  timeout kill, and a rejected argument.
- Each stream is capped — 100 000 characters of stdout, 20 000 of stderr — and
  a cut stream ends with `… output truncated at N characters`.

Reading `.stdout` off that result yields `undefined`, which reads as silence
rather than as failure. Parse the string.

If no `kctl-<key>` server is available, report it and ask the human to run
`devbot reinit <project>`. For a _change_, the project's own commands still work —
they carry their own kubeconfig — but never fall back to typing `kubectl` to read
something.

The `devbot kctl` command exists for the **human** and for maintenance.
`env` and `contexts` only print the kubeconfig and the cluster list, and an
agent may use them for diagnostics. `run` and `exec` are shell commands that run
kubectl, so they are forbidden here exactly like kubectl itself — and the guard
blocks them.

## What the identity can do

`kubectl auth whoami` (through the MCP) shows the groups the credentials land in:

| Group                   | Grants                                                                                                           |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------- |
| `<ORG>-agents-readonly` | cluster-wide `get/list/watch` — including `pods/log` — with **no** secrets, exec, port-forward or token creation |
| `<ORG>-agents-writer`   | staging only: create/update/patch/delete workloads in the **`default`** namespace                                |

Consequences worth remembering:

- `pods/exec` is denied by design. To inspect a datastore, use the `datasources`
  module or the SigNoz metrics rather than trying to exec into the pod.
- The writer Role is namespaced to `default`. `core`, `kube-system`, `argocd` and
  `otel-collector` are read-only even on staging.
- No secrets are readable — never attempt `get secret`, and never ask for one to
  be added to the role.

## Gotchas

- **After changing `.devbot.project.jsonc` or the global `kubectl` catalogue, run
  `devbot reinit <path>`.** The kubeconfig is rendered, not read live, and the
  MCP servers are published from the rendered set — a stale project lists the
  previous selection until it is reinitialised.
- **The default context is chosen by project name**, so `k8s-<ORG>-dev` opens on
  `<ORG>-staging-rw` and `k8s-<ORG>` on `<ORG>-prod-ro`. Through the MCP this is
  implicit: the server's cluster decides its context.
- **Production is read-only.** There is no writable production context; manifest
  changes go through the GitOps repo (`k8s-<ORG>`) and ArgoCD.
- **Do not apply manifests on staging** unless the task says so — staging is
  ArgoCD-managed from `k8s-<ORG>-dev`, and an imperative apply is reverted on the
  next sync.
