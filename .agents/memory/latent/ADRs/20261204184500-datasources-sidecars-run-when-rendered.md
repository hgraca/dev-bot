---
date: 2026-12-04
keywords: ["datasources", "sidecar", "opensearch", "s3", "session", "lifecycle"]
see:
  [
    "ADRs/20260930122947-datasources-consumer-gated-sidecars.md",
    "ADRs/20260926120100-datasources-sidecar-source-class.md",
  ]
supersedes: ["ADRs/20260930122947-datasources-consumer-gated-sidecars.md"]
---

## `datasources` sidecars run whenever they are rendered

ADR `20260930122947` added a second gate to the sidecar lifecycle: a sidecar was **rendered** from the static configured-project set, but **ran** only while a live `devbot` session served a project that opted into it. The run gate's input is the session registry, and the registry is written by `bin/devbot` alone (`_devbot_session_register`, immediately before `up`). A harness started any other way — a bare `opencode --session …`, a hand-run launcher, a session whose registry file was pruned — never registers, so it is invisible to the gate.

That is not a corner case. On the maintainer's machine four `opencode` sessions were open in `00-polyrepo`, the only project opting into `opensearch-prod` and `s3-prod`. None of them had a registry file, so the next boot from any project computed an empty demand and `docker stop`ped both sidecars while they were in use — with the clean SIGTERM the stop rule produces, so nothing looked broken. A datasource silently disappearing under an open session is worse than the idle memory the gate was introduced to save: the failure is invisible until a tool call fails, and the fix is a boot from a session that happens to be registered.

The run gate is therefore removed. **A sidecar runs for as long as the stack does, whenever it is rendered.** The render gate (A) is unchanged and is now the only gate: a sidecar appears in `storage/datasources/docker-compose.yml` only when a project in `.devbot.global.jsonc::projects` — or the project being wired — opts into it, and the render stays session-independent so `init.sh`'s port allocation cannot drift from the manifest URL.

What this deletes: `_wanted_sidecars` and `_reconcile_sidecars` in `datasources/functions.sh`, the demand snapshot and registry lock in `up-shared.sh::_converge_sidecars`, the demand filter in `reload.sh`, and `reconcile.sh` in full (the session registry's generic `reconcile.sh` runner stays, it now finds nothing for this module). The session registry itself stays: `bin/down.sh` still counts live sessions for the last-one-out teardown, and `reload.sh::_served_projects` still reads it to keep every live session's manifests in sync.

Consequences accepted. The idle footprint ADR `20260930122947` traded away comes back — `opensearch-prod` and `s3-prod` are resident at roughly 360 MiB together whenever the stack is up, whether or not a session wants them. In exchange a sidecar no longer appears and disappears as sessions come and go, and a project that boots later finds its sources already serving instead of waiting for its own boot to start them. Every fresh render — a boot's or a reload's — stops a sidecar it no longer lists, so the running set matches the rendered compose; a render that FAILS is not an authority, and leaves the running sidecars alone. The shared `uv` cache introduced with the run gate stays: it is what keeps those containers cheap to create.

One limit this decision does not remove: the **last registered session's exit** still tears the whole stack down (`_devbot_session_release` → `bin/down.sh`), and a harness started outside `bin/devbot` holds no registry file, so it cannot hold that teardown back. The same is true of every gateway the toolkit runs, not only the sidecars — the registry is the only liveness signal the teardown has. Making that decision truthful needs either a registry that sees raw launches or no last-exit teardown at all; both are changes to the session lifecycle, not to the sidecar rule.
