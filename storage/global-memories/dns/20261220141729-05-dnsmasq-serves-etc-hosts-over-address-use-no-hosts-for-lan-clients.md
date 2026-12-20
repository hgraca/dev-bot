---
date: 2026-12-20
keywords: ["dns", "dnsmasq", "no-hosts", "address", "lan"]
aliases: ["dnsmasq returns 127.0.0.2 to lan client", "address rule beaten by /etc/hosts"]
trigger-on: ["dnsmasq-address-rule", "dnsmasq-lan-client"]
---

## dnsmasq serves `/etc/hosts` ahead of `address=`, so LAN clients get the host's loopback entry

dnsmasq answers names it reads from the host's `/etc/hosts` before its own
`address=/.example/10.0.0.5` rule — a LAN client querying a name listed there as `127.0.0.2`
receives `127.0.0.2` and its browser gets `ERR_CONNECTION_REFUSED`. Add `no-hosts` when the
`address=` rule is meant to be the single answer for the whole domain. Pair it with `no-resolv`
(with no upstream server) so the augmented listener refuses every other name instead of becoming
an open forwarding resolver, and `bind-dynamic` rather than `bind-interfaces` so an address that is
not yet assigned (lease change, VPN down) does not stop the service from starting.
