---
date: 2026-12-09
keywords: ["signoz", "system.filesystem.usage", "hostmetrics", "state", "metrics"]
aliases: ["filesystem usage sum", "used free reserved", "identical metric values"]
trigger-on: ["filesystem-metric-query", "disk-usage-dashboard"]
---

## system.filesystem.usage sums used, free and reserved unless you filter on state

The hostmetrics `system.filesystem.usage` gauge carries a `state` attribute with the values `used`, `free` and, on some filesystems, `reserved`, so an unfiltered query returns the filesystem *total* rather than the usage: on a 20 GiB volume an unfiltered read is about 21.4 GB while `state='used'` is about 17 GB. Comparing the unfiltered value against a used-bytes figure from another source therefore manufactures a discrepancy of tens of percent that does not exist, and the "smaller" number looks like broken instrumentation. Read a percentage as `used / (used + free)` with both states filtered, and note the same total also appears under every mountpoint bound to that device (`/var`, `/mnt`, `/opt`, `/local` on one volume, for instance), so a per-mountpoint group-by multiplies the series without adding information. The kubelet's own `k8s.node.filesystem.usage` is a different measurement of the same disk and agrees with the filtered value.
