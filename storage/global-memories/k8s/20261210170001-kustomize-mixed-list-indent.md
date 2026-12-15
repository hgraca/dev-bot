---
date: 2026-12-10
keywords: ["k8s", "kustomize", "yaml", "indentation"]
aliases: ["did not find expected key", "ComparisonError", "sync Unknown"]
trigger-on: ["kustomize-resources-list", "argocd-comparison-error"]
---

## A kustomize `resources:` list must be indented one way or the other, never both

Adding entries to a `kustomization.yaml` `resources:` list with a different indent from the existing ones produces a file that is **invalid YAML**, and kustomize reports it obliquely:

```
Error: invalid Kustomization: yaml: line 15: did not find expected key
```

ArgoCD surfaces that as `ComparisonError` on the Application, with sync status **Unknown** — nothing applies at all, including resources that were already working. It reads like a controller problem rather than a typo.

The failure mode is easy to create from a script: the list may be flush left (`- x`) or indented (`  - x`), and a snippet that appends `  - y` to a flush-left list breaks it. Copy the indent of a neighbouring entry, and validate the file before committing — `python3 -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" file.yaml` catches it without kustomize installed.
