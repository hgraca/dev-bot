---
date: 2026-11-20
keywords: ["devbot", "pin", "versions.env", "storage", "atomic"]
aliases: ["pinned fetch transaction", "artifact names its own ref", "stale startup pin"]
see: ["learnings/20261119161125-module-skills-provisioning-is-machine-wide.md"]
---

# A pinned fetch must make the artifact name its own ref

The AWS module's agent rules (`src/agentic/aws/`) are the first devbot case where a
_downloaded file_ is pinned instead of a package version. The rules that held there
apply to any storage-backed pin:

## The artifact carries its provenance

The stored file's first line is `<!-- aws-agent-rules ref: <sha> -->`, written in the
same rename as the body (`_aws_rules_download`). Without it a reader can only ask "is
the file non-empty?", so a pre-pin artifact is trusted forever, and a refresh killed
between its two renames leaves rules at one commit beside a pin naming another. With
it, `_aws_rules_stored_ref` compares marker to pin and every consumer can self-heal —
`init`/`install` re-fetch on a mismatch, `_aws_rules_snapshot` refuses to serve one.

## Fetch first, move the pin second, both under one lock

`_aws_rules_refresh` fetches at the candidate, backs up the current artifact, renames
the new one in, and only then rewrites `versions.env`; a failed pin write restores the
backup. The opposite order is what ships a pin ahead of the content it names. The lock
must span the whole transaction (`storage/aws/rules/.rules.lock`), not just the
renames, or two updates interleave fetch A / pin B / pin A.

## Re-read the pin under the lock

`AWS_RULES_REF` is sourced when `functions.sh` loads, and `devbot update` rewrites the
pin from another process. Any decision made from the sourced value can fetch the old
ref back over the new one. `_aws_rules_pin` re-sources the file _inside_ the lock, and
every decision (`--if-missing`, the snapshot's check) uses that value — the lock is
what makes the re-read correct rather than another race.

## Consequences for the earlier "init only wires" rule

`sentry`/`signoz` init fetch skills when the directory is missing; the aws module now
also fetches when the artifact does not name the pin. `init` self-healing is the
established pattern for storage-backed modules — see the `see` link.
