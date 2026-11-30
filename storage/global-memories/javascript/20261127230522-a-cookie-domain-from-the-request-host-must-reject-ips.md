---
date: 2026-11-27
keywords: ["javascript", "cookie", "domain", "browser"]
trigger-on: ["cookie-domain-from-request-host", "set-cookie-domain-attribute"]
aliases: ["cookie silently not set", "InvalidDomain", "session lost after setting Domain"]
---

## A cookie `Domain` derived from the request host must reject IPs and bare hosts, or the whole `Set-Cookie` is discarded

Deriving the `Domain` attribute from `Host` — `host.split('.').slice(-2).join('.')`
— is right for `www.example.com` and wrong for anything that is not a registrable
domain: `127.0.0.2` yields `0.2`, `localhost` yields itself, and an entry with a
trailing dot yields `local.`. RFC 6265 §5.3 step 5 makes the browser reject a
`Domain` that is not a domain-match of the request host, and it discards the
**entire** `Set-Cookie` rather than falling back to a host-only cookie. Nothing
surfaces except a console warning, so the application looks like it "does not
keep the session" while the server logs a perfectly good 200 with the header it
sent. Guard the derivation (`if (!host.includes('.') || /^[\d.]+$/.test(host))
return ''`) and omit the attribute entirely in that case; a host-only cookie is
the correct outcome for an IP or a bare host.
