---
date: 2026-11-20
keywords: ["kubectl", "k8s", "catalogue", "migration", "stale-access"]
superseded_by: ["learnings/20261120194500-01-kubectl-catalogue-key-is-the-server-name.md"]
---

# The kubectl catalogue: identity is the key, everything a human reads is the label

> **Superseded by** `learnings/20261120194500-01-kubectl-catalogue-key-is-the-server-name.md` (2026-11-20) — the key is the MCP server name and `name` is the AWS cluster, the inverse of what this note describes.

`kubectl.clusters` became an object keyed by the **AWS EKS cluster name**, with
`name` as the visible label (defaulting to the key). One identifier rule governs
every site, and getting a site wrong is how the wrong cluster gets targeted:

| Site                                                                    | Identifier                                                                   |
| ----------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| `aws eks describe-cluster --name`                                       | key                                                                          |
| exec wrapper `aws eks get-token --cluster-name`                         | **key** — the label here authenticates against a cluster that does not exist |
| runtime manifest group / filename `k8s-<…>`                             | key                                                                          |
| MCP server key `kctl-<…>`, kubeconfig cluster object, `devbot-<…>` user | label                                                                        |
| `devbot kctl exec <cluster>`                                            | either, key wins                                                             |

**Validation must happen before any file is written and must read JSON, not a
field-separated round trip.** A label containing a tab is truncated by
`IFS=$'\t' read` into a value that then passes `NAME_RE`; `test($re)` on a
non-string is a jq type error that, under `set -e`, aborts before the cleanup
runs. Both are refused explicitly now: non-object entries first, then non-string
`name`/`context`, then the name regex, then duplicate labels, duplicate effective
contexts (using the render's own `NAME_RE`-else-label fallback), and a label that
is another entry's key.

**A refusal that leaves the old render live is not a refusal.** Every rejection
path prunes first: the array form, an invalid key or label, a duplicate, a
non-array project selection, and an unparseable project config. The last one
cannot know the project's name — which is half the slug — so it prunes by the
path hash (`_prune_by_hash`), which is derived from the directory alone.

**Staleness is decided from a recorded sidecar, not a heuristic.** `<project>.labels`
holds the labels the module last rendered. Reading cluster objects out of the
kubeconfig instead looks right until a static entry contributes its own objects
(`cluster-k3d-kosmos`), which then mark every static project stale on every
reinit. A render with no sidecar predates it and is invalidated once, before the
AWS gate, so a rename cannot survive an AWS outage.

**The migration** is `migration_up-1.20.0` / `down`, keyed by `name`; the down
half uses the key (the array has no label field) so a downgraded cluster stays
reachable. A failed migration left the recorded version behind while
`devbot update` exited early on "already on the latest version" — `_run_config_migrations`
is now called from that path too, or the retry advice was a no-op.
