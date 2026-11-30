---
date: 2026-11-29
keywords: ["devbot", "ownership", "mcp", "record", "reset"]
aliases:
  [
    "managed-mcps record",
    "do not infer ownership from a URL",
    "stale claim deletes project entry",
  ]
see:
  [
    "learnings/20261116081018-ownership-keyed-to-content-not-name.md",
    "learnings/20261016234501-module-up-sh-failure-is-swallowed.md",
  ]
---

# An entry in a file the project also owns needs a written record, not a fingerprint

`20261116081018-ownership-keyed-to-content-not-name` established that ownership of a whole generated file must carry the content it owns — dev-bot's `.opencode/runtime/.owned.<harness>` pairs each group with a `cksum`. Applying the same answer to the MCP keys dev-bot writes into `opencode.jsonc` fails, and the failure is the mirror image: the fingerprint is derived from the module's _current_ declaration, so a release that changes a module's URL stops matching its own stale entry. The entry then stays registered with its module disabled, and the notice blames the project for dev-bot's key. Re-deriving ownership by equality is not safer than a name — it just fails later.

The rule for a key or line inside a file the project also owns: record the _fact of writing_ (`.opencode/.devbot-managed-mcps`, one `<kind>:<name>` per line, appended by every insert path — canonical manifest, dynamic emitter, plugin upsert, and the seed template) and never re-derive it. Three consequences that are easy to get half-right:

- **Record after the write succeeds.** `merge_mcp_jsonc.py` and `v2 upsert-plugin` exit 0 when they skipped an entry that was already there, so branching on the exit status alone claims an entry dev-bot never wrote. Check membership first, or branch on the tool's own `INSERTED`/`SKIP_EXISTS` answer.
- **Settle the claim when the artefact goes.** A record that outlives its entry will delete a project entry created later under the same name. When a sweep finds the entry confirmed absent, drop the line; when it cannot rewrite the record, fail the run rather than report success.
- **A record with no lines proves nothing.** An install that predates the record cannot tell dev-bot's entries from the project's, so leave every entry alone with a notice — residue is recoverable, a wrong deletion is not.

The same shape governs the retired-key sweep: "we used to write a key called `qmd`" is a name, not evidence, and a project may run its own `qmd`. Gate it on the record like everything else, and report an unrecorded one as residue for the user to remove.
