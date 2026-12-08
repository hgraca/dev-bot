---
date: 2026-10-01
keywords: ["dns", "cloudflare", "tls", "universal-ssl", "waf"]
trigger-on: ["cloudflare-zone-activation", "dns-nameserver-migration"]
---

## Right after Cloudflare activation the edge has no certificate yet, and bot protection 403s non-browser clients

Two things surprise you immediately after a zone moves to Cloudflare. First, Universal SSL is issued only once the zone is active, so for the first minutes the edge answers TLS handshakes with `handshake failure` and no peer certificate at all — HTTPS looks broken even though the domain already resolves to Cloudflare IPs. It clears on its own (usually well under an hour); watch SSL/TLS → Edge Certificates for progress instead of "fixing" anything. Second, Cloudflare's browser-integrity/bot checks return `403` to requests carrying a non-browser `User-Agent` (reproduced: `Python-urllib` → 403, a browser UA → 302 for the same URL). Anything automated — uptime monitors, scripts, webhook receivers — needs a normal `User-Agent` or a WAF skip rule. Because the domain now terminates at Cloudflare, check the _origin_ certificate by connecting to the server IP with `-servername <domain>`.
