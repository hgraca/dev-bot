---
date: 2026-12-16
keywords: ["devbot", "pentest", "probe", "open-redirect"]
aliases: ["redirect false positive", "redirect check"]
supersedes:
  [
    "devbot/20261125101758-04-probe-sh-redirect-flags-any-cross-origin-redirect.md",
  ]
---

## probe.sh redirect fails only when the destination follows the payload

The external-pentest skill's `scripts/probe.sh redirect <base>` now fails only when the redirect
destination's host is the probe payload host (`attacker.invalid`); a cross-origin redirect that does
not carry the payload is a PASS saying it leaves the base origin for the destination without
following the payload. Same-origin stays PASS. When reading a redirect verdict by hand, confirm the
payload host is present in the `Location` — a legitimate login-portal redirect or a shared-DNS
sibling host is not an open redirect.
