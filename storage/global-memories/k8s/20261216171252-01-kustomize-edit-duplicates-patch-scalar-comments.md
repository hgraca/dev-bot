---
date: 2026-12-16
keywords: ["k8s", "kustomize", "comments", "patches", "edit"]
aliases: ["kustomize edit duplicates comments", "duplicated comment lines kustomization", "comment inside patch block scalar"]
trigger-on: ["kustomize-edit", "kustomization-patch-comments"]
---

## kustomize edit hoists and duplicates comments inside inline patch block scalars

A `#` comment line written inside an inline `- patch: |-` block scalar in kustomization.yaml is part of the patch string, not a YAML comment. Each `kustomize edit ...` invocation (`set image`, `add patch`, `remove patch`) round-trips the file, hoists that comment out of the scalar to document level and re-emits it, so every edit adds another copy. Observed where the deploy workflow runs 17 edit commands per deploy: the block grew 17 copies per deploy commit (1039 copies, 4419 lines for a 267-line kustomization) while staying valid and rendering byte-identically. Fix: keep the comment as a YAML comment above the `patches:` list (document-level comments survive editing once), delete the accumulated copies, verify `kustomize build` output is unchanged, and simulate the edit sequence to confirm the comment stays single.
