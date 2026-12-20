---
date: 2026-12-18
keywords: ["amplify", "deploy", "cloudfront", "static-spa"]
---

## Verifying an AWS Amplify static-site deploy

Amplify Hosting rebuilds a connected branch on every push and publishes silently — no GitHub check-run names the deploy, so confirmation comes from the live host: `last-modified` advances on publish while the ETag and hashed bundle names stay identical when the rebuild is content-identical. Wildcard custom domains resolve for any label but unmatched hostnames return a 404 `route not found`; the real app hosts are specific customer subdomains. A staging host may be connected to a non-default branch while production builds only from the default branch, so a merge to a feature/develop branch can publish staging only. If build records must be read through an AWS MCP connection, the read-only identity needs `amplify:ListApps`, `amplify:GetApp`, `amplify:ListBranches`, `amplify:GetBranch`, `amplify:ListJobs` and `amplify:GetJob` — a read-only account policy without amplify actions returns AccessDeniedException on ListApps.
