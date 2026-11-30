---
date: 2026-11-28
keywords: ["dns", "cname", "spf", "mx", "email", "resend"]
trigger-on: ["email-dns-review", "spf-mx-lookup"]
---

## A sending domain managed by CNAME has no A record at its target — and that is not "stale"

Services like Resend's Forge manage a customer's sending records centrally: they put a CNAME at `send.<customer-domain>` and the customer's SPF/MX live at that target's name, not the customer's.

Auditing with `dig` misleads badly here. The target often has **no A record** (it only carries MX and TXT), so `dig +short A` returns nothing and the target looks dead. The infrastructure apex often publishes a hard-fail `v=spf1 -all`, which looks like a domain that sends nothing. Both readings suggest "delete the stale CNAME" — and deleting it silently un-verifies the domain and stops all mail.

Before recommending a deletion: check the provider dashboard for the domain's status (Verified / Forge Ready) and confirm the CNAME is what the provider issued. SPF is looked up on the **envelope** domain, so a CNAME at `send.` resolving to a record at the target is correct and working; a missing apex SPF is usually irrelevant for the same reason.
