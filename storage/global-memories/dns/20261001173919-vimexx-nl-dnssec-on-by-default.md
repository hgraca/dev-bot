---
date: 2026-10-01
keywords: ["dns", "dnssec", "vimexx", "sidn", "cloudflare"]
trigger-on: ["dns-nameserver-migration", "dnssec-ds-record"]
---

## Vimexx enables DNSSEC by default on .nl and has no self-service off switch

For `.nl` domains registered or transferred to Vimexx, DNSSEC is active by default — a DS record is published at SIDN and the zone is signed, so validating resolvers trust the delegation. This must be handled before any nameserver migration: if the delegation flips to an external provider (e.g. Cloudflare) while the old DS record is still published, validating resolvers return SERVFAIL and the domain effectively goes dark. Vimexx's control panel cannot remove it — `Beheren → Eigen DNSSEC instellen` only _adds_ a key — so removal goes through Vimexx support. Check with `dig +short DS <domain> @1.1.1.1` (empty = off) before switching nameservers. In practice Vimexx cleared the DS while processing the external-nameserver change, but do not rely on that ordering: ask first, then verify.
