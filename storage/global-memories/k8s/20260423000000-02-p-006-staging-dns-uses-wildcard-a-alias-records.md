---
date: 2026-04-23
keywords: ["k8s"]
---

## P-006: Staging DNS uses wildcard A alias records

- **Pattern**: The `<ORG>.dev` Route53 zone uses wildcard A alias records (`*.<ORG>.dev`, `*.hotels.<ORG>.dev`, `*.portal.<ORG>.dev`, `*.api.<ORG>.dev`) pointing to the ingress LB. To switch traffic, update these 4 wildcards (skip `*.disruption.<ORG>.dev`). Some hostnames (`*.services.<ORG>.dev`, `*.staging.<ORG>.dev`, positioning subdomains) don't have DNS records — accessed via other means.
- **When**: DNS switch tasks (Task 9, Task 18).
