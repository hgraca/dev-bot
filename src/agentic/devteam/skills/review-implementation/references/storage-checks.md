---
name: review-storage-checks
description: "Review checks: schema, serialized shapes, records, caches and queries."
---

# Storage Checks

Read when the diff changes what is persisted or how it is read back.

Numbered 1..29 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **Migration correctness** — `down()` must restore the **exact prior schema** (including nullability/index changes); run precondition checks **before destructive operations** (MySQL DDL commits per statement); document intentional asymmetry.

- **A configuration migration moves the value; it does not delete the key.** The retired setting's value is copied onto the replacement in **both** boolean directions: `false` is an explicit choice wherever a wider scope can be inherited — a global default a project overrode — so dropping it silently flips that scope's behaviour. Move the value only where the config names the replacement nowhere; an explicit new key is the operator's own choice and is never overwritten.
- **The down half runs the previous release's code, so it must restore the retired key from the new one.** The old code reads the old spelling, and a skipped down half drops exactly what the up half moved; a down that writes a fixed default instead of the migrated value is the same defect one level down. Check both directions over every file the migration touches, project and per-consumer configs included, and require a test that starts from an overridden value.
- **A rename moves every artefact the old name owns, not only the part the task names** — enumerate the whole old location: state files beside its subdirectories, the lock, the log, the scheduled entry. Merge collisions deterministically and warn for each; a file left behind is a record the next run rereads or a question nobody answers.
- **The down half reverses the runtime artefacts as well as the configuration key** — scheduled entry, state directory and lock — because the previous release reads the old locations; left under the new name the schedule runs a missing command and the state is invisible. Hold the worker's mutex across the move, refusing while it is held, and roll the directory back when the schedule write fails.

2. **A persisted record is consulted as a value, not as its own metadata** — when the change reads a sidecar or record file another step wrote (a stored path, id, version or flag): verify the reader validates **what it read**. An execute-bit test aimed at the record file inspects the container, not the value it holds — a record written as a scalar path with ordinary permissions fails that test permanently and rejects the correct value, so read the contents and validate the resolved value instead. Metadata checks that constrain the record itself, such as size bounds or freshness, are legitimate; they still never stand in for validating the stored value. Check the other direction too: a producer writing an unstructured scalar while the consumer parses a structured document, or one that omits the trailing newline the consumer requires, is the same defect seen from the write side. WARNING; BLOCKER when the miss silently routes the caller to a fallback that changes behaviour — a reinstall, a re-resolve, or a degraded mode that hides the correct value.

3. **A skip decision is a record of completed work, and only a success may write it** — when the change lets a later run skip work because an earlier run "already did it" (a start/up probe, a done marker, a cache of a side effect, a resume checkpoint):

- Clear the record **before** the attempt begins, not only on a failure the code anticipates: an abort in the middle — a failed step, a trap, a crash — otherwise leaves the previous success standing, and the next run skips the work this one did not finish.
- Treat a tolerated failure as a failure for the record. A delegated script that logs a warning and exits 0 did not complete its work, so the marker must not be written on its behalf.
- Require the record to encode the **state** it vouches for, not just the fact that a run happened: the services or artifacts it claims are running, and any configuration-derived input the work's effect depends on. When one is gone or has changed, the marker is stale and the work must run again — the build-artifact invalidation rule (`packaging-checks.md`) applied to a decision record instead of a build artifact.
- Read the skip branch's scope against the full work it bypasses, including work delegated to another script: a condition that only observes one part of it (the compose services, the last marker) permits the skip while the rest never runs.
- Apply the same rule to a **per-subject** record — a set or map of already-handled ids, keys or messages, not a run-level marker. A subject judged to need no action may be recorded at once; one whose action **failed** must stay out of the set, or a single transient failure silences that subject permanently while the handler catches the error and every later pass returns early at the dedupe test. Require a test in which the effect throws once and succeeds on the next pass, asserting it ran again.
- WARNING; BLOCKER when a stale record lets a required service, migration or reconciliation step be skipped.

4. **A serialized key is added, renamed or dropped only with a compatibility path** — when the change alters the shape a caller parses: a JSON/CSV column, a response field, an event payload, a CLI `--json` key:

- Keep the old key, alias it, or version the shape. Removing a field a caller reads is a breaking change even when the replacement is better named, and even when nothing in this repository parses it — consumers outside the diff are exactly the ones that cannot be found by grepping for usage.
- The value's **vocabulary** counts as part of the key: a field kept under the same name but whose values change spelling (`checks_failed` → `check-failed`, an enum renamed, a status code remapped) breaks every comparison the caller wrote, and passes any check that only asserts the key still exists.
- Check the migration's whole surface: a test asserting the new key alone does not notice the removal, so require one that pins the old contract until the alias is retired.
- An **added** field is not additive to a value already in flight. A deserialiser that assigns only the keys present in the payload leaves a **typed property with no default uninitialised**, so `if ($value->newField === null)` throws for exactly the payloads the change was meant to keep working. Which declaration survives matters, and it is not the obvious one: a **promoted constructor parameter keeps no default on the property** — PHP stores it on the parameter and does not apply it on deserialise, so `__construct(public string $note = '')` is uninitialised for an older payload — while a plain property initializer (`public ?string $note = null`) is applied and carries compatibility on its own. Require the read to tolerate absence (`isset`, null-coalescing) and a test built from a payload serialized **before** the field existed: constructing the value normally fills the default and proves nothing.
- WARNING; BLOCKER when the field drives a caller's control flow or a gate.

5. **A narrowing filter accounts for the rows it excludes** — when the change selects rows to process (a query, a stream filter, an `array_filter`) and the result drives a verdict, an aggregate or a completeness claim:

- Enumerate every condition the filter applies and ask what happens to a row that fails it: a NULL in a filtered column, a missing foreign key, a value outside the accepted set. The filter drops them silently, and everything downstream reports on the survivors as though they were the whole population.
- Decide and record one outcome per excluded class: fail loudly as a data fault, store a status that explains the exclusion, or justify why the row is out of scope. "It cannot happen" belongs in that list only when a constraint enforces it.
- Prefer refusing to compute over a clean-looking result: an aggregate that silently ignores a row is worse than one that fails, because the ignored row leaves no trace.
- WARNING; BLOCKER when the aggregate or verdict is user-facing evidence.

6. **A discriminator applied to one derivation is applied to every derivation of the same set** — when the change excludes something from a collection (a `select`, a `WHERE`, a filter in a loop):

- Find every other place the same collection is derived: a second query, a cached copy, an earlier or later stage of the same script. Excluding it once leaves the others serving it, and the excluded thing reappears downstream of the fix.
- Match on the **structure** of the thing excluded, not on its name. A machine or synthetic account routinely satisfies a pattern written for people; only a field that says what the entry _is_ identifies it. A name-based predicate is a guess that passes review.
- Assert the exclusion where the set is **consumed**, not only where it is first built: that is the site that would still see the excluded entry.

7. **A derived set is not totalled when it is known incomplete** — when a response combines
   stored rows with data re-derived at read time:

- If the derivation can be short (a rejected row, an asynchronous refresh that has not run), the
  reported totals must not be computed from it. Count only what the response actually serves, and
  say the answer is behind rather than publishing a number the data cannot justify.
- A summary that mixes "rows I have" with "groups I just derived" needs a stated rule for the
  mismatch window — the state a consumer sees seconds after an edit, which is exactly when they
  look.
- WARNING; BLOCKER when the number is presented as authoritative or drives a decision.

8. **A deliberate absence is not a difference** — when a flag such as stale/changed/outdated is
   computed by comparing two sets:

- Exclude the categories that never produce the compared artefact by design. A group that stores
  no row on purpose (out of scope, not applicable) must not read as "behind"; including it makes
  the flag permanently true and it stops carrying information.
- The mirror case is the same check: an artefact whose category disappeared is stale, so compare
  only within the categories the derivation actually owns.
- WARNING; BLOCKER when the flag becomes a constant for the population it exists to serve.

9. **A record that describes an action is sampled before it and keyed by identity** — when the change writes state describing what it just did (a fingerprint, a checksum, a "built at" marker, a resume point):

- Sample the described state **before** the action runs. A fingerprint taken after a build records the tree as it is once the build is done, so a change that landed mid-build is recorded as covered by an index that never saw it.
- Key by identity, never by a name: two entries can share a display name and differ in destination. If the map's key is a name where the identity is a pair, one entry overwrites the other or a lookup matches the wrong target.
- Verify the write is per item the action actually touched — a whole-set record advanced by a scoped action vouches for what was not done.
- WARNING; BLOCKER when a stale record is then read as "current" and suppresses the rebuild that would have fixed it.

10. **A record assembled from several rows takes every part from the same row** — when a change reads a value from one row and a label, limit, unit or metadata from another (the newest row, the first match, a look-ahead, a fallback):

- Verify each part of the assembled result comes from the row that supplied the value it describes. A fallback that fills a missing field from a different row pairs one row's measurement with another's scale, and the result is a plausible number under the wrong context.
- Check the fallback's precondition: it must fire only for the row the value came from, not for every row the scan passes over.
- Require a test in which the rows disagree — two rows carrying different labels — or the pairing is untested.
- WARNING; BLOCKER when the mismatched part changes a percentage, a threshold or a decision.

11. **A reported count covers exactly the set its name claims** — when a change adds or moves a counter, a total or an "N of M" figure:

- Find where the increment sits relative to every guard that skips a row. A count placed after a filter reports the subset that survived it while the field's name promises the whole set.
- Check the increment against the documented meaning, not the shape of the loop: a field counting "recorded costs contradicted" is wrong when rows without tool calls never reached the counter.
- Add a fixture whose only qualifying row is the one the guard skips.
- WARNING; BLOCKER when a reader would act on the number.

12. **A reader widened to previously-skipped rows tolerates what they hold** — when a change moves a parse, a conversion or a read ahead of a guard that used to skip rows:

- Enumerate the values the widened path now touches in stored or imported data, not the values the producer writes today. A row that was never parsed can hold anything, and one unparseable value aborts the whole command.
- Verify each conversion degrades to a documented fallback instead of raising, and that a malformed value cannot masquerade as a real one.
- Require a test with a non-numeric value in the field the change newly reads.
- WARNING; BLOCKER when one bad row makes the command unavailable.

13. **A falsy value in a data table is data, not absence** — when a lookup filters, defaults or falls back across a table of values (rates, limits, weights, multipliers):

- Verify a published zero survives the lookup. Dropping it as "no value" and substituting a neighbouring rate silently replaces a deliberate zero with a number, and the substitution is invisible in the output.
- Check that "no entry at all" and "an entry valued at zero" stay distinguishable, each with its own outcome.
- Require a fixture carrying a zero beside a non-zero value.
- WARNING; BLOCKER when the substituted value changes a cost, a score or a limit.

14. **A stored result's freshness is judged against the expected set, not only the rows that exist** — when a change stores verdicts, snapshots or reports and later marks them stale:

- Compare the expected keys — every input the producer would judge now, filtered to the scope the producer uses — with the stored keys, in both directions and per row.
- Treat a missing or nullable timestamp as changed, never as fresh: a row with no timestamp is the one a purely time-based comparison silently skips.
- Apply the producer's scope to the comparison, so an out-of-scope input that changed does not mark an unchanged report stale.
- Check the inverse case too: a stored row whose input disappeared is stale even when its own amounts still match.
- BLOCKER when a new input is silently omitted while the report says fresh.

15. **Two datasets are joined on the key both carry, not the key one of them prints** — when a change compares an identifier from a listing, command or API with a mapping keyed elsewhere (an id against a name, a path against a label, a key against a display name):

- Check the kind on both sides. A listing's short form — `-q`, a bare id column — yields identifiers while the other side is keyed by names, so every comparison misses, silently, because a non-match is a legitimate answer everywhere.
- Ask what a miss means at the call site: a guard that never fires and a cleanup that never cleans both read as success.
- Require a case where the two forms differ, and assert the join matches.
- WARNING; BLOCKER when the miss silently disables a check or leaves a resource behind.

16. **A logical record written across more than one store defines its half-state and a retry that converges** — when the change maintains one record in two or more files, rows or stores (a summary row beside a detail row, a database row beside a sidecar file, an index beside the document it indexes):

- Enumerate every write in the sequence and the state each failure leaves. A record spanning two stores can always fail between them, so decide which half is harmless alone, publish the more critical half last, and run every validation that can fail **before** the first write rather than inside the second one.
- Write each side in full to a temporary location and publish them back-to-back where the platform allows, and state the residual window in the change instead of claiming an atomicity the platform does not give. Two renames cannot be made one.
- Check the lock's span, not just its presence: pinning the read that decides what is already recorded **outside** the lock that guards the append lets two runs both observe the same unit as unrecorded and write it twice.
- Require the retry to converge. Re-running the same unit is a no-op against what is already recorded, a repair when only the other half is missing, or a reported conflict when the new value contradicts the old — never a duplicate and never a permanent refusal that strands a half-written record.
- WARNING; BLOCKER when a failure leaves a state no retry can repair, or records the same unit twice.

17. **A query over a shared store names the rows it wants, and its order is total when a caller pairs positionally** — when the change reads a table, index or log that other writers also populate:

- Ask what else lives in it. A shared table holds rows from another version, another tenant, a migration or a backfill, and a predicate that names only the parent — the foreign key, the directory, the owner — returns them too. Find the discriminator the canonical reader of that store already applies and use the same one, rather than inventing a second reading of the same table.
- Check the filter against the store's real population, not the fixture's: a schema that also carries migrated legacy rows turns "every child of this parent" into "some of them are not delegations at all", and the wrong row silently displaces a correct one.
- When the caller pairs the result with its own input — zip, index, positional grade — the ordering is part of the contract. Require a **total** order: the sort key plus a unique tiebreaker such as the row id, because two rows can share a timestamp and an engine may return either first.
- Check the identity the caller records against collisions. A timestamp truncated to a second is not an id; two runs in the same second share it, and the second reads as already-handled.
- WARNING; BLOCKER when a foreign row or an unstable order shifts the pairing, changes the answer, or records a value against the wrong row.

18. **A record written into a repository and read back to drive deletions is untrusted input** — when the change maintains a list of paths, ids or resources in a tracked file and a later run acts on it destructively:

- Treat every entry as attacker-controlled, because the file is committed and any contributor can edit it: reject an absolute path, a `..` component, a bare `.` component, a backslash separator and a non-canonical spelling (`./x`, `a//b`, `a/`), and strip a trailing carriage return so a checkout that writes CRLF still matches.
- Never compare an entry to a required path as text alone: a spelling that normalises to the same file but does not equal the declared one reads as "not needed" and deletes a file the tool just wrote. Normalise before the comparison, or refuse the entry.
- Enforce containment against the filesystem, not the string: resolve the nearest existing parent and refuse a target outside the root, because a symlinked directory inside the tree passes any string check. Refuse a symlinked root and a symlinked record file as well.
- WARNING; BLOCKER when an entry can delete or overwrite outside the tree the record governs.

19. **A record of what a tool wrote gains only successful writes and loses only successful deletions** — when the change keeps an inventory of the files it owns (a manifest, an index, a state file) beside the operations that write and remove them:

- Record an entry **after** the write succeeds, and never before: a copy that failed still produces a manifest claiming a file that is absent, and a directory holding the name makes the copy "succeed" into the wrong place.
- Keep an existing entry when its write fails but a consumer still needs the path, or the next run reads the missing entry as stale and deletes the working copy the failed overwrite left in place.
- Keep an entry whose deletion failed, and say so: a record dropped after a failed unlink strands a file nothing will ever claim again. Do the same for a destination the run deliberately skipped (a symlink, a directory), because "not written" and "not wanted" are different states.
- WARNING; BLOCKER when a failure makes the record describe a tree that does not exist, in either direction.

20. **A stored value whose shape or size changes is widened everywhere it is stored, not only where the diff writes it** — when the change starts producing a value of a different kind or length (a signed URL in place of a plain one, an identifier in place of a slug, a list in place of a scalar):

- Enumerate every column, file or sidecar that holds that same kind of value — search the schema and the models for the value's role, not for the variable name; the one the diff writes is the one you already have open.
- Compare each of them against the new worst case and say which you checked. A column left at the old width truncates silently on a non-strict connection and fails the write on a strict one, and a signed URL routinely runs past a 255-character column.
- Treat the validator as part of the same change: a bound written for the new width is a no-op while a sibling column still refuses the value, so one column widened and another missed reads as fixed and is not.

21. **A record's dependents are removed with it, and never before the removal is known to succeed** — when the change deletes a row, a directory, a bucket, a namespace or any container that other records were created against:

- Enumerate what was created **for** the container and would outlive it: child rows the foreign key does not cascade, keys or credentials granted on it, caches keyed by its id, sidecar objects in another store. For each, say whether the deletion removes it, surfaces it for the owner to remove, or knowingly keeps it — an enumeration that silently omits one is how credentials nobody can see keep working.
- Order the two halves by which failure is recoverable. Deleting the container first and then its dependents is right when the container's removal can be refused (not empty, still in use): the refusal then leaves everything revocable and visible. Revoking the dependents first and then failing to delete the container leaves a resource the caller can no longer see, open, or clean up — the worse state, and the one to require against.
- Check the same ordering against concurrency: a dependent created between the enumeration and the deletion survives it, so either the deletion reads the dependents **after** the container is gone, or it holds the same lock that creating one takes.
- WARNING; BLOCKER when a dependent that still grants access survives its container: a live credential, a readable object, a reachable route.

22. **A persisted allocation or identity is revalidated before use, reclaimed when its owner is gone, and cleared by the teardown that retires it** — when a change stores a reservation (a port, lock slot, id) or an identity record (target URL, project key) beside the resource it describes:

- Treat a stored reservation as a claim to re-check, not a fact: check availability against the authority before persisting a new one, reclaim allocations whose recorded owner no longer exists instead of treating the store as permanently full, and revalidate a persisted value whenever its owner is not running — a port another process took while the service was stopped must be reallocated and the service definition updated to match.
- Check the teardown path against every record that blocks the documented recovery: a message that tells the operator to run teardown and then retry only works if teardown clears the recorded identity or allocation that triggers the refusal, and the retry is tested after it.
- Clear only the record owned by the retired resource, never a sibling's, and keep the clearing on the successful teardown path.
- WARNING; BLOCKER when a stale record makes a start fail, leaks a reservation forever, or makes a documented recovery loop.

23. **A completeness check validates the artifact the consumer will read, not a cheap fingerprint** — when the change adds or keeps a check that decides whether a persisted artifact (an index, a cache, an archive, a lockfile, a serialized document) is current and can skip rebuilding it:

- A header, magic-bytes, extension, non-zero-size or file-exists check is not completeness: a truncated file, a zero-page database, or a valid container missing the expected tables/schema all pass it, the skip path reports current, and the consumer fails on read.
- Validate through the same parser the consumer uses — open the store and run its integrity check plus the required schema/table check, parse the document, test the archive — and require a test that plants a plausible damaged artifact (valid header, empty or corrupt body) and asserts the rebuild is triggered.
- When the engine cannot open a damaged artifact, the rebuild removes or replaces it as part of the check rather than leaving a permanent failure.
- WARNING; BLOCKER when the skip decision reports a broken artifact as current.

24. **A new per-owner record joins the owner's existing erasure path** — when a change adds persisted data owned by a user or tenant that another flow deletes (account removal, tenant teardown, data export):

- Find the flow that already erases the owner's data and require the new record to be erased there too — its rows and any objects in another store — before the removal is marked complete; a new store nobody's cleanup knows about survives deletion.
- Match by an identifier that is never reused (an immutable subject id), not a mutable or reusable name (a login, an email). Record that identifier in the deletion request or look it up while the owner still exists, and refuse the erasure when it cannot be established rather than guessing.
- Coordinate writes racing the purge with a shared marker the writers check atomically (the write itself refuses once the marker exists), and delete remote objects before the rows that name them so a retry still finds their keys.
- WARNING; BLOCKER when the owner's personal data stays readable after the account is gone.

25. **A join over series rows keys on the measurement as well as the series identity when the identity omits it** — when a change joins extracted or derived time-series rows on a shared identity column (a fingerprint, a label-set hash, a tag key):

- Verify from the store's own definition whether that identity includes the measurement name. Where it hashes labels alone, rows for different metrics that share labels join each other and double both sides; add the metric or measurement name to the join predicate even when the current data happens to look distinct.
- Construct the case with two metrics carrying the same labels and assert each keeps its own value through the join.
- WARNING; BLOCKER when the joined values feed a ratio or subtraction across two metrics.

26. **A combined read draws every side from the same distribution or visibility scope** — when a query or report joins detail rows with metadata or a second dataset about the same records:

- Match the scope on both sides: a local (per-node, per-shard, replica-local) table read beside a distributed or aggregate one sees only the rows that node holds, so the join silently drops or undercounts what the others carry — while a single-node development setup returns the right answer, which is why a test against it never sees the defect.
- Apply the same reasoning to read replicas, per-tenant partitions and cached metadata copies: the two sides must resolve to the same population, or the query must say why the smaller one is the intended scope.
- WARNING; BLOCKER when the aggregated result is user-facing evidence.

27. **A state added to a persisted record is classified by every decision that reads the old states** — when the change adds a value to a record's status or state set (a protected state beside pending and deleted, a new failure outcome, a new lifecycle step):

- Enumerate every predicate, transition, sweep and gate that reads the record's status — not only the writer that introduces the value. A predicate written as `status === 'pending'` or `status !== 'deleted'` silently excludes the new value from an operation that must treat it like an existing state, or includes it where it must be refused; the reader looks correct because the new value did not exist when it was written.
- Decide for each reader what the new state means (active, terminal, blocked, hidden) and make that decision explicit — one shared classifier such as `isActive`, `isTerminal` or `blocksMutation` serves every reader better than each restating a set. A sweep that removes terminal records and a reader that refuses mutations must reach opposite answers for the same state, and both must name it.
- Check the transitions into and out of the new state: a state that gates retention or cleanup may only be set once the action it reports has succeeded.
- Test each new state against each reader and the sweep, including one that must not act on it.
- WARNING; BLOCKER when a reader authorizes removal or mutation, or a sweep retains or deletes personal data, on the wrong classification.

28. **A row reused by an upsert is restamped for every field its expiry reads** — when the change writes a record that a sweep expires by a timestamp, counter or version (a guard row, a lease, a dedupe entry, a protection marker):

- Read what the write does when the row already exists: `ON CONFLICT DO NOTHING`, a flag-only update or a read-then-insert leaves the original timestamp in place, so a row re-claimed by a new operation is as old as the first writer and the sweep removes it while the new operation still references it.
- Refresh every field the expiry predicate reads on each write that claims the row — or have the sweep decide from the references that keep it alive rather than from age — and keep the opposite case working: a row nothing references is still expired.
- Test the reuse path: an old row re-claimed by a new operation survives the next sweep while its reference is live.
- WARNING; BLOCKER when the sweep deletes a record protecting live data or state.

29. **A join or membership test against a distributed table uses the store's global form** — when a query joins two distributed tables or filters a distributed table by a set drawn from another:

- Check how the store executes the join: a plain join of two distributed tables is pushed down per shard (or rejected as a double-distributed join), so rows whose join key lives on another shard never meet and the result silently undercounts — while a single-shard or single-node setup returns the right answer, which is why testing there never sees it. Use the store's cross-shard form (`GLOBAL IN (SELECT ...)`, a `GLOBAL` join) and match the pattern the store's existing queries already use rather than relying on key co-location.
- A shard added later turns a co-located join into a wrong answer with no change to the query, so verify against the store's real topology rather than the test fixtures alone.
- Filter the lookup subquery by the same leading discriminators as the main query (partition, tenant or environment column), so the distributed lookup is pruned instead of scanned in full.
- WARNING; BLOCKER when the silently missed rows change a count, a list or a decision.
