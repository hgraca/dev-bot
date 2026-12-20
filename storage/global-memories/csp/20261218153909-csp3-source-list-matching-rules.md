---
date: 2026-12-18
keywords: ["csp", "content-security-policy", "scheme-part", "port-part", "host-source"]
aliases: ["CSP matching rules", "CSP source list matching"]
---

## CSP3 source-list matching rules for static checks

Scheme-part matching (CSP3 §6.7.2.9) is asymmetric: exact match; `http` also matches `https`; `ws` matches `ws`, `wss`, `http`, `https`; `wss` matches `wss` and `https`. `https` never matches `wss`. Port-part matching (§6.7.2.11): `*` matches any port; an omitted port matches only the URL's default port for its scheme (the URL standard normalises an explicit default port to null); an explicit port matches the URL's explicit port, or the URL scheme's default port when the URL has none — so a source `http://host:80` does not cover `https://host` (443). Host-source grammar allows a wildcard only as the whole host (`*`) or a leading label (`*.example.com`); interior wildcards (`api.*.example.com`) are invalid and ignored by browsers; single-label hosts (`localhost`) are valid; an omitted scheme resolves to the protected document's scheme, not every scheme. A policy's `*` expression matches any network scheme in Chromium (`csp_source_list.cc` allows http/https/ws/wss even though the spec text says HTTP(S) schemes). Only source-list directives contribute hosts: `report-uri`, `report-to` and `sandbox` are not source lists, directive names are case-insensitive, and `frame-ancestors` constrains inbound framing rather than loads.
