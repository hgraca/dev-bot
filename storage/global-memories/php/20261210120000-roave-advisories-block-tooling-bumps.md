---
date: 2026-12-10
keywords: ["php", "composer", "roave", "security-advisories"]
trigger-on: ["composer-dev-tools-bump"]
---

## roave/security-advisories re-resolves on any bump and can block it on old framework packages

A package that requires `roave/security-advisories: dev-master` re-reads that branch at its current commit whenever the package is updated, so a bump that has nothing to do with frameworks fails with "roave/security-advisories conflicts with <laravel/nova|symfony/...>": the advisory set now forbids what the consumer has locked. Adding packages one at a time only walks the chain (framework → nova → fortify → passkeys → webauthn). Two honest exits: refresh the framework in the same change, or pin the advisory package to the commit the lock already holds (`dev-master#<sha>`) as a documented stopgap — which freezes CVE enforcement, so it needs a follow-up, never a permanent state.
