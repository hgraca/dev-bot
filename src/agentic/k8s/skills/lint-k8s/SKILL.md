---
name: devbot:lint-k8s
description: "Use when reviewing, auditing, or validating Kubernetes, Kustomize, or Helm manifests. Triggers on 'lint k8s', 'validate manifest', 'check helm chart'."
---

# lint-k8s

Audit K8s, Kustomize, or Helm manifests using `lint-k8s` tool (wraps kubeconform + kube-linter).

## When to Use

Activate this skill whenever you are:

- Auditing or reviewing Kubernetes manifests (Deployments, Services, ConfigMaps, etc.)
- Validating Helm chart templates or values files
- Checking Kustomize overlays and bases
- Reviewing PRs that touch YAML/YML files under `k8s/`, `charts/`, `helm/`, `infra/`, or similar paths
- Asked to "validate", "audit", "lint", or "check" K8s configurations

In a polyrepo project, `path` and any `--changed`/`--base` diff belong to the **owning
project** of the manifests (`devbot tool project-for-path <path>`), never the polyrepo root —
the change set of a container repository is not the change set of a service.

## Tool: `devbot:lint-k8s`

You have a built-in custom tool `devbot:lint-k8s`. It runs both kubeconform and kube-linter and returns a combined JSON report.

### How to invoke it

Use the tool call mechanism — call `devbot:lint-k8s` with these arguments:

| Arg       | Required | Description                                                  |
| --------- | -------- | ------------------------------------------------------------ |
| `path`    | Yes      | File or directory path containing YAML/YML manifests         |
| `schema`  | No       | kubeconform schema location (default: auto-detect)           |
| `format`  | No       | `"text"` (default), `"json"` or `"markdown"`                 |
| `changed` | No       | Lint only manifests changed against `base` (default: `HEAD`) |
| `base`    | No       | Git ref for `changed` (default: `HEAD`)                      |

**Tool call pattern**:

```
lint-k8s(path: "<file-or-dir>")
lint-k8s(path: "<file-or-dir>", schema: "kubernetes")
lint-k8s(path: "<file-or-dir>", format: "markdown")
```

### What it checks

| Tool            | What                                                                                        | Severity                         |
| --------------- | ------------------------------------------------------------------------------------------- | -------------------------------- |
| **kubeconform** | Schema validation — invalid fields, wrong types, missing required keys                      | Error (schema invalid = broken)  |
| **kube-linter** | Best practices — security contexts, resource limits, privileged containers, deprecated APIs | Warning/Error (depends on check) |

### Reading the result

With `--json` the tool returns a JSON object:

```json
{
  "path": "/abs/path/to/manifests",
  "files": 3,
  "changed": false,
  "kubeconform": { "valid": true, "summary": "all valid" },
  "kubelinter": { "report": {/* full kube-linter JSON report */} }
}
```

`kubeconform.valid` is the schema verdict (`summary` names issues). The kube-linter report carries
its own `Reports` array and summary; `kubelinter.error` is set when kube-linter failed to run —
that is a failed audit, not a clean one. `--json` exits 0 once a report is produced so it stays
parseable; preflight failures (missing binaries, bad target, no manifests, bad args) exit
non-zero with no JSON. Text and markdown modes exit 1 when kubeconform rejects a manifest or
kube-linter fails — policy findings never fail the run.

Kinds with no bundled schema (CRDs such as ArgoCD Applications or ExternalSecrets) are reported as
skipped, not failed. Passing an explicit `schema` turns that leniency off: a manifest that cannot
resolve against the named schema stays an error.

**kubeconform failures** (`kubeconform.valid: false`) = hard errors. Manifest rejected by API server. Fix immediately.

**kube-linter violations** (entries in `kubelinter.report.Reports`) = best-practice recommendations. Review each:

- Security-related (privileged, hostNetwork, capabilities) — fix always
- Resource-related (missing limits/requests) — fix unless intended
- Style-related (latest tag, deprecated API) — fix in most cases

## Workflow

1. **Identify** all YAML/YML/JSON manifest files under the target path. Directory sweeps gather only files that look like Kubernetes manifests (contain an `apiVersion` and a `kind` key) — non-manifest YAML/JSON (config files, editor/tool caches such as `.opencode/index/` or `graphify-out`) is skipped, so a sweep never drowns real findings in "missing 'kind' key" noise. Pass an explicit file path to lint a file that the sweep would skip.
2. **Invoke** `lint-k8s` with `args=["<target-path>", "--json"]`. On a review, add
   `["--changed", "--base", "<merge-base>"]` — the default base is `HEAD`, which skips a clean
   feature branch's committed changes. Use `git merge-base origin/<default> HEAD` (or the base
   branch) as `<merge-base>`. Options go in the `args` array, not named properties.
3. **Parse** the JSON result:
   - Report kubeconform errors with filename + message
   - Report kube-linter violations grouped by severity (from `kubelinter.report`)
4. **Fix** each finding or explain why it is acceptable
5. **Re-run** `devbot:lint-k8s` after fixes — confirm `kubeconform.valid: true` (text mode: exit 0)

## Testing the hook

The `lint-k8s` hook fires when a `.yaml`/`.yml` file containing a Kubernetes manifest (`apiVersion: …` and `kind: …`) is edited. A bundled example manifest lives at `assets/example-deployment.yaml` (next to this SKILL.md). To verify the hook end-to-end:

1. Copy it into the project: `cp assets/example-deployment.yaml ./example-deployment.yaml`
2. Edit it (e.g. bump `replicas` or change the image tag)
3. The hook runs kubeconform + kube-linter automatically and logs to `.agents/logs/lint-k8s.log`

To exercise the tool directly without the hook, call `lint-k8s(path: "./example-deployment.yaml")`.
