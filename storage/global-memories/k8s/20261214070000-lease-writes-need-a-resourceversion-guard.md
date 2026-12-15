---
date: 2026-12-14
keywords: ["k8s", "lease", "resourceVersion", "json-patch", "microtime"]
aliases: ["lease lock", "leader election lock", "renew a lease from shell"]
trigger-on: ["k8s-lease-lock", "shell-lease-renewal"]
---

## Lease writes need a resourceVersion guard, not a timestamp test

A shell script that serialises work with a `coordination.k8s.io/v1` Lease must guard every write with
`metadata.resourceVersion`. Two traps, both from the same API shape:

- **A JSON Patch `test` on a lease timestamp is rejected.** `spec.renewTime` is a `MicroTime`, and a
  `test` op compares the raw JSON of the field, whose representation is not stable — a patch that
  should match comes back as `The request is invalid: the server rejected our request due to an error
in our request`. The same failure mode hides a second bug: a path written `/spec.renewTime` (a dot
  where the JSON Pointer needs a slash) addresses a member that does not exist, so a whole renew and
  takeover implementation silently never applies. Test `/metadata/resourceVersion` instead: it is a
  plain string, and it changes on every write, so it catches both a takeover and an in-flight renewal.
- **A fresh Lease has no `metadata.annotations` map.** A JSON Patch that adds a key under it fails
  with a missing parent. A merge patch (`--type merge`) creates the map, and a merge patch that also
  carries `metadata.resourceVersion` in the body is still a preconditioned update — it creates the map
  and cannot land on a lease another run has taken over.

Two more, learned the hard way. A renewal loop runs in a subshell, so its updated resourceVersion
never reaches the parent: after the first renewal the parent's release patch tests a stale version,
fails, and the lease stays held until it expires even though the run reported success — hand the
version over (a small file works) and `wait` for the loop to exit before reading it. And a `test` on
`holderIdentity` alone is not ownership: a delayed release can free a lease a later run with the same
holder string now owns, so test the version too.
