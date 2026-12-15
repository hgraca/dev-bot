---
date: 2026-12-09
keywords: ["k8s", "yq", "yaml", "block-scalar", "manifest-edit"]
aliases: ["yq rewrites my manifest", "yq strips BOM", "yq mangles shell script in yaml"]
---

## yq round-trip silently corrupts manifests: block scalars and BOMs

Editing Kubernetes manifests with `yq -i` re-emits the whole document through yq's own YAML emitter. Two things are lost without any error:

- **Block scalars** (`|`, `>`) get re-indented, so an embedded script or config inside a ConfigMap/annotation changes content. Observed: a probe command defined as a `|-` block came back with different line breaks.
- **A UTF-8 BOM** on the first line is stripped, producing a spurious one-line diff in every file that had one (35 files in one repository).

`git diff -w` does not reveal the block-scalar damage because the lines genuinely differ.

Prefer **textual insertion**: find the anchor line and insert the new block with the surrounding indentation, leaving every other byte untouched. When a structured edit is unavoidable, apply it and then assert the file still renders to the same objects (`kustomize build` before/after), and check `git diff --numstat` for deletions — a pure addition should show 0 deletions.
