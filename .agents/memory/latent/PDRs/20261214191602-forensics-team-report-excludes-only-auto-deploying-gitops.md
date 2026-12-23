---
date: 2026-12-14
keywords: ["forensics", "team-report", "gitops", "repo-scope", "gitops-exclusion"]
aliases: ["exclude gitops repos from portfolio report", "team report repo scope"]
see: ["learnings/20261214191602-<ORG>-github-repo-landscape-for-team-reports.md"]
---

## The forensics team report excludes only auto-deploying GitOps repos, never infra on its own

`devbot:forensics-team-report` takes product and library repositories only: before presenting the
repo table it marks a repository out of scope when its default branch carries configuration that
deploys it automatically on push (an Argo CD `Application`/`ApplicationSet` with `syncPolicy.automated`,
an auto-applying Flux `Kustomization` reconciling the repo, or a workflow that deploys on push to the
default branch). The stakeholder's 2026-12-14 rule is narrower than "no infrastructure repos":
observability and infrastructure repositories (charts, dashboards, tooling) stay in scope, because a
commit there is still human work. The agent excludes such repos without asking and states the
exclusion in the table's status column; the default selection holds in-scope repos only, and an
explicit user request to include one overrides the default.
