---
date: 2026-12-14
keywords: ["forensics", "team-report", "github-org", "gitops", "repo-landscape"]
aliases: ["<ORG> github repos", "portfolio repo list"]
---

# <ORG> GitHub org landscape for the forensics team report

## What the org looks like (2026-12-14)

- 89 repositories; 79 are non-archived and non-fork — the set the command offers before exclusions.
- **Topics are null org-wide**, so a topic-based classifier cannot be used; classify by name hints and
  file contents.
- Auto-deploying GitOps repos: `k8s-<ORG>`, `k8s-<ORG>-dev`. `observability` is Helm/k3d dashboards and
  stays in scope per the PDR — it is infrastructure, not a push-to-deploy repo.
- `terraform` and `aws-terraform` exist org-side (not in the local workspace); archived
  `infrastructure` is excluded by the archived filter already.
- Libraries: `php-overlay`, `message-bus`, `dev-tools`.

## Name skew to expect

`exchange-rate` locally versus `exchange-rates` on GitHub — match repos to tracked projects by
normalising, and never assume the local directory name equals the remote one.
