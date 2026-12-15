---
date: 2026-12-11
keywords: ["composer", "security-advisories", "resolution", "ci"]
trigger-on: ["composer-install-fails", "composer-update-resolution"]
---

## Composer's advisory policy blocks resolution, and --no-audit does not lift it

Composer 2.11 refuses to resolve a dependency when every version inside the constraint carries a published security advisory: `Your requirements could not be resolved to an installable set of packages` names the packages and the `PKSA-…` ids, and the suggestion at the end points at `policy.advisories`. `--no-audit` does **not** bypass this — it governs the audit report, not the resolver gate — so a run that adds it still fails identically. The flag that lifts the gate for one resolution is `--no-security-blocking` (usable with `--no-audit`). This matters most in a package with no `composer.lock`: every install resolves fresh, so a new advisory batch turns a previously green branch red without any commit, and CI can stay green only while its vendor cache is in step. Committing a lock file removes the exposure — the locked set installs without resolution — but note the lock will pin advisory-affected versions until a clean release exists, so record that trade-off where the lock is committed.
