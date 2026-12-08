---
date: 2026-10-01
keywords: ["dns", "directadmin", "named-checkzone", "bind", "nameserver"]
trigger-on: ["directadmin-dns-zone-edit", "nameserver-delegation-change"]
---

## DirectAdmin rejects an NS record whose value lacks a trailing dot

Adding a nameserver record in DirectAdmin's DNS editor fails to save with `Unable to save dns zone: named-checkzone returned: ... NS '<name>' has no address records (A or AAAA)` when the NS value is entered without a trailing dot. BIND loads the zone with the origin appended, so `stan.ns.cloudflare.com` is read as `stan.ns.cloudflare.com.<zone>` — an in-zone name with no A/AAAA, which is exactly what named-checkzone rejects. Write the value fully qualified (`stan.ns.cloudflare.com.`) and it validates. The record is purely cosmetic for delegation anyway: NS records inside a hosted zone do not change which nameservers the world uses — that is set at the registrar — so editing them is optional once the registrar already delegates elsewhere.
