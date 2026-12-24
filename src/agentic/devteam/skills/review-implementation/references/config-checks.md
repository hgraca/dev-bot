---
name: review-config-checks
description: "Review checks: settings, defaults, precedence, rollout and reconciliation."
---

# Config Checks

Read when the diff adds or changes configuration, a manifest or a deployment.

Numbered 1..36 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **Security/availability invariants for config-like entities** — an entity must not be routable/usable before it is fully valid; when old credentials are kept during a migration, block routing if the **security context changed**; represent "ready" as persisted derived state, not just an `enabled` flag; clearing valid fields must not take a working system offline.

2. **Configuration & rollout** — only non-default config values should be specified (do not replicate package defaults); env switches/flags must be safe for fresh environments (provisioning must be part of the rollout, or the switch stays off).

3. **Deployment/queue rollout compatibility** — deleting a queued job class breaks payloads already waiting/retrying in the queue (they must unserialize the old FQCN): keep a **compatibility shim** class delegating to the new implementation until the queue retention window elapses (note the removal date in the class), or document an explicit drain/migration rollout.

4. **Bootstrap path for newly-gated admin capabilities** — when a new privilege flag/role (defaulting to false) gates an admin or CRUD capability:

- Verify an operator bootstrap path exists (CLI command, seed/backfill of known accounts, or documented deployment step). A flag that ships false for every existing user and gates the only API that can create initial state (e.g. the first SAML config) locks out the first admin.
- Do not rely on a migration backfill unless it can name the trusted accounts; an explicit CLI command is the safe default.

5. **A narrowed allowlist admits every host the configuration itself declares** — when the change restricts which origins, hosts, addresses or identifiers may reach something (CORS origins, an IP allowlist, an authentication pattern, a redirect list):

- Enumerate every value the configuration declares legitimate — the URL another config key defaults to, the hosts the deployment manifests route, the addresses an environment template ships — and test the new rule against each one. A rule that drops one is a finding: the configuration now contradicts itself, and the dropped host fails closed in production while every test that builds its own value passes.
- Ask the inverse question the tightening invites: after this change, can the product's own declared entry point still reach what it is meant to reach? A rule narrower than the product's own published URLs is not hardening, it is an outage carrying a security rationale.
- WARNING; BLOCKER when the dropped host is the one the deployment tells clients to use.

6. **A configuration fixed at creation is reconciled, in full** — when the change adds or edits a resource whose configuration is applied once and then left alone (a container, a schema, a generated file, a provisioned object), and the tool in use will not reapply it:

- Establish **what defeats reapplication** — a `--no-recreate`, a skip-if-exists, an immutable attribute — and require an explicit reconcile step. "The file is correct" is not evidence the running resource is.
- Require the reconcile to be a whole-configuration comparison, not a hand-picked set of fields. A comparison of the two properties that happened to drift last time misses the next one added — a probe, a command flag, an environment value — and every future field joins the same blind spot.
- When the object carries a secret, a field the source masks or nulls does not prove the secret is usable: an "enabled" flag, or a placeholder read back from a list command, passes while the stored value is empty. Require the comparison to read the field that distinguishes present from absent and to repair when it is empty.
- Check the reconcile's own two edges: it must not churn on a clean start (a resource created moments ago is already current), and a failed reconcile must not be reported as success — an old resource that still answers its readiness check will otherwise read as reconciled, and the caller records a start that never applied the change.
- **A value fixed when a process starts takes effect only after a restart, and a credential held in two stores moves in both.** A Secret or environment value read at container start leaves a running workload on the old value: require the apply to compare the existing value and roll the workload when it changed, while a clean apply restarts nothing. Enumerate the workloads that actually consume the Secret from the manifests that reference it (`env`, `envFrom`, volume mounts) and roll each of those — a rollout naming a similarly named workload that never reads it leaves the real consumer on the old value. When the same credential is also stored by a datastore (a role password, a user record), require the change to update that store before the new Secret is published and the workload restarts — a bootstrap that never rotates an existing credential leaves the Secret and the datastore disagreeing.
- WARNING; BLOCKER when the stale configuration is the one being tested, or when the resource serves other consumers during the window.

7. **A layered source must not resurrect what the authoritative one rejected** — when two or more sources (config files, manifests, overlays) fill one resolved map and one of them is the authority per entry:

- Confirm a lower-precedence source cannot supply a value for an entry the authoritative one **rejected** — a parse error or an unreadable flag drops the entry from the resolved map, and a "fill in the gaps" pass (`setdefault`, `??`, `merge` with the secondary as the target) then reports the entry as valid while the error list says otherwise.
- Require the negative case in the tests: authoritative entry malformed **and** a duplicate in the secondary source, asserting the resolved state still reports the error.
- WARNING; BLOCKER when the resolved answer is `enabled`/`valid` and something acts on it while the error list contradicts it.

8. **A runtime configuration value is validated against its domain, not just its type** — when the change reads a value at runtime (feature flag, environment variable, remote config, a persisted payload) and applies it to a computation:

- Check the value against what the computation assumes, not only its type: a tolerance is non-negative, a ratio stays within bounds, a count is positive, a unit is one the code handles. A type test (`is_numeric`, an integer cast, an enum from string) admits values the arithmetic cannot survive.
- Verify an out-of-domain value fails loudly and attributably, naming the key and the value, instead of falling back to a default or quietly distorting every result it touches.
- Ask what a wrong-but-valid value does to results already stored, and whether the value is recorded alongside them so a later reader can tell what each record was computed with.
- A duration handed to a client, watchdog or lock-guarded operation is positive: many clients read a zero timeout as "no timeout", so clamp an environment-supplied `timeout`/`connect_timeout` to a positive minimum and pin the outgoing options in a test. A zero value passes every type check and turns the bound the change just added — including a row lock held across the call — into an unbounded wait.
- WARNING; BLOCKER when the value silently changes every computed result.

9. **A layered configuration keeps the derived value authoritative and an explicit empty value is an override** — when the change derives a value from an input (an account id, a host, a tenant, a resource path) and also accepts that same key from configuration:

- Verify the derived side wins. A derived value usually exists because deriving it avoids a known failure, so a merge that lets configuration replace it reinstates that failure silently. Read the merge direction (`derived + config` versus `config + derived`) rather than the surrounding intent, and ask why the derived value exists before deciding which side may override.
- Treat an explicitly present empty value as a value. When the higher-precedence layer carries `{}`, `[]` or `""`, a truthiness or length test — `if value:`, `[ -n "$value" ]` — reads it as missing and falls through to the inherited layer, so an operator can never clear inherited settings; only an absent or wrongly typed value may fall back.
- Ask which layer wins for every key the change touches, including the one the derivation owns, and test each decision with both the empty and the wrong-value case.
- WARNING; BLOCKER when the fallback reinstates the failure the change exists to prevent, or applies another project's or account's credentials.

10. **A rule that names destinations names the address the client really dials** — when a change adds an allow/deny rule that enumerates destinations (network policy, firewall, proxy allowlist, CSP, CORS):

- Check the transport's rewriting: a service address becomes a node address and port before the packet leaves the process, so a rule naming only the service address refuses the call it was written for.
- Prefer the narrowest selector the platform offers (pods by label) to a whole namespace, and ask what else lives in that namespace — "everything in the system namespace" includes every credential-bearing component.
- Verify against the running system, because a wrong rule usually fails silently or reports the pre-rewrite address and reads as "the service is down".
- WARNING; BLOCKER when the rule is what fences a credential-bearing process.

11. **A behaviour gate is defined for every process that reads it** — when a change introduces a setting that switches a component's behaviour (a mode, a ref, a tenant, a read-only flag):

- Enumerate every workload, process and entry point that reads the setting, and verify each one is given it. A setting added to the controller's environment but not to the server's is read as "unset" by the server, which then takes the default branch — the gate exists, the code tests it, and nothing it guards is in force.
- Check the default is the safe side, because the unset case is the one that ships: an absent value must fall back to the old, restricted behaviour, never to the mode the flag was added to leave.
- Verify the setting survives the path that renders or overrides the deployment (a template, an overlay, a per-environment rewrite) for the workloads it was added to, not only for the one it was tested against.
- **A gate that advertises availability names every dependency the action requires, and a silent no-op dependency fails the action.** When the action needs more than its primary store — a database plus a mail transport, a file plus a credential — a gate checking only the primary store reports the feature usable while its required side effect is unconfigured. Require the gate to require each dependency the action cannot complete without, and require a dependency helper that does nothing without sending, writing or calling to return failure rather than count as success.
- WARNING; BLOCKER when the flag is what keeps a preview, a sandbox or a tenant from writing shared state.

12. **An edit to a file changes nothing outside the region it targets** — when the change rewrites a file somebody else also owns (a shell init file, a generated config, a lockfile, a file with user content), it removes or renders one marked region:

- Establish the property as **bytes**: everything outside the region comes back identical, and the tests assert it by comparing the whole file, not by searching for expected substrings. A rewrite that reads correct line by line still differs byte for byte.
- Check the ends the middle tests never reach: a last line with **no trailing newline**, blank lines immediately before or after the region, and repeated trailing blank lines. Streaming tools that print records terminate each one — a `print`-per-line pass silently adds the newline the file never had, and a pass that buffers blank lines to preserve interior spacing drops the ones at EOF.
- Check the no-op path as well as the edit: a file that carries none of the region's markers must come back byte-identical and unwritten, because that is the case every user without the feature hits.
- Require a test per edge: no-final-newline, trailing blanks, and a file with no region at all. A single round-trip test against a fixture the code itself wrote proves only self-consistency.
- WARNING; BLOCKER when the file is the user's own configuration and the edit runs unattended, because nothing else will notice the damage.

13. **An additive reconciler builds the container it inserts into** — when the change adds an entry to an object, array or map that the target file may not carry yet:

- Treat absence as a case to handle, not a no-op. A reconciler that inserts into `agents` and returns early when `agents` is missing leaves the file without the entry it exists to add, and reports success — every file seeded before that key existed never converges.
- Verify the path for each container depth: the top-level key, the nested map, and the leaf. Each is a separate branch, each needs its own construction.
- Require a case for a file that predates the container, not only one that already has it.
- WARNING; BLOCKER when the un-reconciled file is the one the feature depends on.

14. **A path from configuration reaches a destructive operation before the existing validation** — when new code derives a filesystem path from user or project configuration and then reads, writes, moves or removes through it:

- Trace the order. When the validation that rejects absolute paths and `..` components lives in another function, a call placed above it bypasses it — validate in the function that acts, or move the action below the validated boundary.
- Distinguish the managed tree from the user's own. An operation that is safe in a disposable checkout is not safe in a working copy the caller owns, so gate it on the ownership the code actually has rather than on the path being non-empty.
- Test both refusals — a path that escapes its base, and a tree outside the managed one — and confirm nothing outside moved.
- BLOCKER: a traversal, or a rewrite of a user-owned tree, cannot be undone after the fact.

15. **A change that changes which location wins must audit every writer of it** — when the change makes one path, file or value authoritative over another (a new precedence, a fallback reordered, a generated file promoted to the source of truth):

- Find **every writer** of each candidate, not only the reader the change edits: a copy step, a generator, an install/update hook, a deploy script. A writer that still writes the newly-preferred location — with defaults or a template — silently overwrites the authority the change just gave it, and the reader that now prefers it reads the wrong thing.
- Name the writer per location in the review, and say which one the change leaves writing. A preferred path with a live writer is a finding even when the reader is correct.
- Require a test that pins the precedence with **both** locations populated, not only the one the happy path creates.
- WARNING; BLOCKER when the writer overwrites content the project owns.

16. **A guard runs after every extension point that can change what it guards** — when the change adds a check on a value that a configurable or extensible mechanism can also set (a version probe, a path, a flag, an environment value):

- Identify what runs later in the same load — included fragments, local override files, environment files sourced below it, plugins registered after it — and verify the checked value is the one still in force afterwards, or that the guard re-runs on it.
- Prefer resolving the value once at the top and asserting it after the last extension point, so the thing checked is exactly the thing used.
- Require a case that sets the override and proves the guard still refuses: a guard tested with no override present does not show the ordering.
- WARNING; BLOCKER when the override is documented for exactly this kind of change and the guard is the only thing standing between it and an unsupported state.

17. **A global switch is evaluated outside the caller's identity** — when a change reads a flag, toggle or kill switch that gates what is persisted, processed or reported, rather than behaviour that is genuinely per session:

- Verify the evaluation context, not just the call: a read with no explicit user may still resolve a contextual, authenticated or request-scoped one, so the same background command answers differently depending on who triggered it.
- Require an explicit system or anonymous evaluation path for a global switch, and check that the decorator or per-request override layer is skipped on that path.
- Check the default and the type: an absent flag falls to the caller's stated default, and a value of the wrong type fails rather than being coerced.
- BLOCKER when the value changes persisted state, so two executions of the same command disagree.

18. **A configuration key's spelling is verified against the vendor's documentation, not recalled** — when the change sets a setting, environment variable, option or flag:

- Check the exact key name, its units and allowed values against the official documentation for the version in use. A name recalled from an earlier release, or carried over from a sibling product with similar configuration, is not evidence.
- Treat a guessed key as a silent no-op rather than a near miss: an unrecognized environment variable or setting is accepted by the runtime and ignored, so the intended behaviour never activates and nothing raises. The diff looks right and only the behaviour is wrong.
- The same check governs a claim made about a key during review. Asserting that a setting name is correct closes the question the author asked, so it is a finding when the documentation was not consulted — verify, or say the check was not made.
- WARNING; BLOCKER when the ignored key is what makes the feature work.

19. **A user-supplied configuration value is resolved as a set of unset forms, and missing configuration is not a broken artifact** — when the change reads a value the user provides (an endpoint, a path, a credential reference) and substitutes a default:

- Enumerate every form that means "unset" for the reader the code actually uses — absent, `null`, the empty string, a whitespace-only string — and treat them together. A truthiness test (`value or default`) silently converts a supplied `false`, `0` or empty list into the default too, hiding a typo; only the unset forms may fall through, and every other type must fail loudly. A template placeholder is one of those forms: a value copied from a template file carries a recognisable placeholder marker until it is filled, and treating it as a real value prints or sends the marker instead of the fallback.
- Check the **classification** of a missing value: configuration the user still has to supply is not a defect in the manifest. Skip that consumer with a notice naming the exact key and keep the rest running, and keep a malformed declaration an error — a run that aborts because one optional module is unconfigured, or a typo reported as "unconfigured", are the same defect seen from either side.
- Verify **every consumer** of the resolver receives the same context (precedence chain, section/namespace, working directory). A caller that omits it resolves the default instead, so an overridden value is replaced by the default on the next run — the feature works from one entry point and silently reverts from another.
- Require the precedence to be stated and tested in both directions: a project value wins, and only **unset** falls through to the wider scope.
- When the change introduces a new resolver or merged-file reader, require every consumer to receive the same full precedence chain — caller environment, then local overrides, then defaults — including explicit empty overrides; a consumer that reads the files directly drops the caller's values. Test a caller override and an explicit empty override at each consumer.
- WARNING; BLOCKER when a wrong classification aborts a run or ships a value that dials the wrong target.

20. **A configuration rewrite is atomic, mode-preserving, and edits only the member it owns** — when the change rewrites a user's configuration file (a migration, a reconciler, an in-place edit):

- Write a candidate beside the original and rename it into place; never open the live file for writing. A truncated write during an interrupted run leaves the user with an empty configuration and no way back. Copy the original's mode, validate the candidate before the swap, and leave no temporary file behind.
- Locate the structure being edited with the file's own parser or scanner, never `text.index("{"` or a regex against raw text: the first brace may sit inside a comment, and the insertion then produces a document nothing can parse.
- Line-wise surgery is valid only on pretty-printed input. Refuse a document whose target member shares its line with other content rather than cutting it, and account for the separator comma the removal leaves behind.
- Replace every value that reads as **unset** (`""`, `null`, `false`, a number, whitespace) and never overwrite a value that differs from the shipped default; the down half retires only the value the up half seeded. Check the post-condition against the parsed result, not the intent.
- A key **rename** addresses the key by the span its parser reports, never a substring search from the line start: a comment carrying the same text before the key on its line matches first, so the renamed text is the comment's and the property keeps its old name. A rename **refuses a destination key that already exists** — in either direction — rather than writing a duplicate the parser folds to one value, silently discarding the other.
- WARNING; BLOCKER when the rewrite can empty, corrupt or silently revert a live configuration.

21. **A property applied to a class of resources is applied to every member, and the skipped members are named** — when a change sets the same field, label, tier or guard on a group of resources that share a purpose:

- **Enumerate the class before trusting the edit.** A file holding several resources is not one resource: the first document a pattern matched is not the set, and the manifest that declares two schedulers or two workloads needs the change on both. The same service may appear as a Deployment, a Job, a scaled job and a CronJob, each with its own template.

- Read the group from the repository, not from the diff: list every file the same service or component owns and check which of them carry the field. A change that lands on the parent and misses a sibling leaves the siblings on the old behaviour, and the omission is invisible because nothing looks wrong in the files it did touch.
- When a member is deliberately skipped, the change says so and says why — a different image, a vendor component, a decommissioned workload. Silence is a finding, because the next reader cannot tell a decision from an oversight.
- WARNING; BLOCKER when the skipped member is the one the change exists for, or when the class is the fleet and the skip is discovered by a metric that silently reports nothing.

22. **A value that only takes effect alongside another field is inert without it** — when the change adds or edits a configuration value a consumer reads together with something else (a label beside a selector, a tag beside a filter, a threshold beside the attribute that carries it, an annotation beside the template it decorates):

- Verify the companion exists on the same object, and that the object reaches the consumer at all: a selector that filters on the companion excludes the object before the value is ever read, so the value is dead while every file looks correct.
- Check the two ends agree. When the value is meant to mirror one already present elsewhere — a per-workload tier matching its service's, a name matching the deployment's, a default matching the parent — compare them, and prefer deriving the second from the first over copying it.
- Ask what would show the value had no effect, and whether anything would. A dead setting is the quietest defect in a configuration change: nothing errors, the field is present, and the behaviour it was supposed to switch on simply never happens.
- WARNING; BLOCKER when enabling that behaviour is the change's stated purpose.

23. **A published identity derives from the same value its consumers use** — when a change makes one configuration value the source of an identity (a host, an origin, an issuer, a URL) that several components publish or consume:

- Check that **every producer** renders it, not only the consumers: a server that advertises an address from a literal beside the one its clients read can disagree while both files are internally consistent, and the mismatch surfaces only as rejected tokens or a wrong redirect.
- Include the **sub-path**: an address with a path prefix is not the bare origin. A producer that advertises only the host, or a server that listens at `/`, must be configured for the same prefix the proxy forwards, or the prefix reaches a service that does not serve it.
- Require the derivation to be mechanical, not a second literal kept in step by a comment. Prefer one variable the producer renders from; when a value must stay literal because it produces the identity, pin the relation in a test.
- WARNING; BLOCKER when the disagreement rejects authentication or sends users to the wrong endpoint.

24. **An accepted configuration value is bounded by what the environment provisions** — when a change validates a value that must resolve and serve for real (a hostname, a certificate name, a DNS name, a service address):

- Check the accepted domain against the provisioned one, not only its syntax: a syntactically valid host outside the certificate's wildcard or the resolver's zone is unreachable through the trusted path, and the failure appears only at connect time.
- Reject a value the provisioning cannot serve — a different domain, a deeper label than the wildcard covers, a port a host-based router cannot carry — or refuse the deployment and name what is missing; never accept it because a regex matched.
- Test one accepted value inside the provisioned set and one rejected just outside it.
- WARNING; BLOCKER when the accepted value makes the deployment unreachable.

25. **A security pin is not relaxable through configuration or an environment override** — when a change pins a value that carries a security or integrity guarantee (a digest-pinned image, a fixed URL, a minimum version) and also accepts an override from an environment variable, flag or config:

- Require the override to be validated against the same pin, or not accepted at all; an override that takes an arbitrary value lets a caller silently replace the pinned artefact that every check and manifest test vouches for.
- Do not initialise the pinned value as `${VAR:-}` and fill it from the manifest only when empty: that makes the environment the first source and the pin the fallback. Read the pin from its source unconditionally.
- Test the override attempt: it must be refused or equal the pin.
- WARNING; BLOCKER when the override can run an unpinned image or point the consumer at an unverified target.

26. **A third-party plugin or middleware's defaults are checked against the required failure mode** — when the change enables a plugin, middleware, integration or sidecar and configures it from its catalog or default configuration:

- Read the pinned version's defaults for failure behaviour, timeouts and startup blocking — a security filter that fails closed by default (rejects all traffic, or holds config load, when its dependency is unreachable or errors) turns a dependency restart into an outage. Require explicit settings that match the stated degradation stance (e.g. never mark the stream unhealthy, do not block startup) and pin those settings in a test.
- Verify the defaults of the dependency's own registration or startup path: an init step that is not idempotent (fails when its record already exists) turns a pod restart into a crash loop.
- WARNING; BLOCKER when the default takes all traffic down or prevents startup on a dependency failure contradicting the change's stated availability goal.

27. **A shared service definition carries only what every caller shares, and its identity covers what changes behaviour** — when the change runs one shared instance behind requests from several callers (a gateway, worker or proxy) and reads caller-scoped settings from the environment:

- Put only values identical for every caller in the shared definition. A per-session credential, organization, toolset, mode or log level baked into the shared container becomes the first caller's setting for everyone, and rewriting it to admit the next caller recreates or restarts the instance and drops live connections. Forward supported per-caller settings over the request channel the service already accepts (a header, a token, a parameter), through the request adapter rather than the shared config.
- Any input that changes the service's behaviour or capabilities — its target URL, a startup credential that determines the tool or feature set, a schema default — is part of the instance's identity, not a setting to update in place. Key the instance (its name, runtime directory, port) on those inputs so callers that differ get distinct instances, and refuse an in-place switch of an input that cannot be scoped per request rather than recreating under live callers.
- A digest used as an identity boundary must be long enough to bound collisions (64 bits or more, never a display-sized prefix): two identities collapsing onto one key share another caller's state or mounts rather than merely mislabelling a log line.
- Verify with two callers holding different values for the caller-scoped settings, and two holding different values for an identity input, asserting each caller sees its own settings and neither instance is recreated.
- WARNING; BLOCKER when a caller's credential or capability set reaches another caller, or a live connection is dropped to admit a new setting.

28. **A guard resolves configuration through the parser its consumer uses and preserves the parser's types** — when code validates or probes a connection or endpoint derived from configuration (a URL and its credentials, a host and port, a scheme):

- Resolve the value through the same parser, aliases and precedence path as the consumer, instead of re-parsing the raw keys. A parser may merge URL components over configured fields (a URL without a port keeps the configured port), map scheme aliases to a driver (a TLS scheme becomes `tls`), and take credentials from the URL; a hand-written parse that drops one of those reads a different endpoint or credential than the component it guards.
- Preserve the types the parser produces. Parsers may coerce numeric URL components to integers or floats, so code expecting strings silently discards a numeric username or password and skips authentication; normalise scalar values to the type the consumer uses, and test a numeric credential.
- Test the shapes that alter the resolved endpoint: URL with port, URL without port falling back to configured port, TLS scheme, and configured credentials.
- WARNING; BLOCKER when the guard validates a different endpoint or credential than the consumer dials.

29. **A convergence script owns the whole entry list, not only its own entry** — when a seed, reconcile or setup script configures an external tool through add and delete commands that append entries (servers, peers, credentials, routes):

- Treat the desired state as the complete list: require the stored list to equal exactly the intended entries, not `any(...)` matching one of them, and when it differs delete every existing entry before adding the intended ones. Checking membership and deleting only the exact tuple leaves stale entries from an earlier configuration in place and appends beside them.
- Read every key the delete command needs to identify an entry (scheme, protocol, scope) from the tool's own list output; deleting by only one variant leaves entries with another variant behind.
- Test the migration from a stale configuration — an extra entry, a different variant, a wrong credential — not only a clean install; a check written against the add command's own output passes while the stale entry survives.
- WARNING; BLOCKER when the tool routes by the list and a stale entry competes with the intended one.

30. **A reconcile that mutates or removes existing records proves provenance and targets one identity** — when a reconcile, migration or seed finds records it did not just create and updates or deletes them:

- Matching the fields the code itself would write (a name, a host, an address) does not prove the record is the code's: a user-created record can carry the same values, and deleting or overwriting it destroys data the change promised to leave alone. Require an explicit identifier or marker written at creation, or leave unmatched records untouched.
- Selecting among matches by taking the first when the key can match several rows (a wildcard scope, a default entry) can overwrite an unrelated configured record. Require the key to be unique for the update or refuse an ambiguous set.
- Test the collision case: an existing record shaped like the one the reconcile targets but not created by it must survive unchanged, and a set with two matches must be refused rather than picking one.
- WARNING; BLOCKER when a user-owned record can be deleted or rewritten.

31. **One setting resolved by more than one implementation reads the same sources in the same precedence** — when the change adds or edits a setting resolved in more than one place (a shell getter and a Python tool, a frontend and a backend, a hook and a CLI) to reach the same decision:

- Enumerate every resolver of the key and write down the inputs each one reads: the config file and section, every environment variable, and the order between them. A resolver that reads a different variable name or drops one input silently selects a different value for the same configuration — one path builds for one engine while the dispatcher queries another.
- Prefer one resolver both callers invoke; where the languages cannot share it, require the same variable names, precedence and default in every implementation and pin the agreement with one test per implementation using a conflicting config and env.
- WARNING; BLOCKER when the disagreement routes a read or write to the wrong target.

32. **A predicate that interpolates a template variable stays in the form the query engine substitutes** — when a change writes a query, filter or expression embedding a variable placeholder (a dashboard panel query, a templated SQL string, a configuration filter):

- Keep the variable as the direct operand of the comparison the engine expects (`column IN $var`, `column = {{var}}`) instead of wrapping it in a hand-built `OR` or conditional branch to special-case a sentinel value such as "all". An engine that rewrites or removes templated predicates operates on the direct form; a hand-built branch can be left malformed or match nothing under the engine's own handling.
- Establish what the deployed engine substitutes for every variable state — a literal sentinel matches nothing, while a removed predicate matches everything — before adding a workaround for it, and prefer the engine's own behaviour over a guard the code assumes it needs.
- Exercise the query in each state the UI can produce (one value, several values, select-all) and confirm the resolved expression stays valid and returns the intended rows.
- WARNING; BLOCKER when a variable state yields invalid queries or silently wrong rows.

33. **A verification or security flag is enabled only with the configuration it reads** — when the change sets a flag that turns on signature validation, certificate verification, allow-listing or a similar check in an integration or broker:

- Require the companion setting the flag reads (the key URL, the certificate bundle, the allowed-host list) to be present in the same configuration, and gate the flag on it being non-empty. A flag enabled without its companion fails every request at runtime — or silently skips the check it was meant to enforce — while the tests that omit the flag stay green.
- Cover both configurations in tests: with the companion present the check runs, and without it the integration either refuses to enable the flag or refuses to start rather than falling back to an unverified path.
- WARNING; BLOCKER when the flag is enabled by default for providers that do not configure the companion setting.

34. **A scrape or poll of one fixed external target runs once, not once per node** — when a change adds or moves a receiver, exporter or poll that fetches a static external endpoint (a status API, a SaaS metrics endpoint, a broker) into a workload that runs per node or per replica (a DaemonSet, a sidecar on every pod):

- Run it in a single-replica Deployment (or coordinate a lease) so one instance fetches the target. Every replica of a per-node workload scrapes the same static URL: load on the target scales with the node count, and duplicate samples for the same probe land in the store, skewing any aggregate that counts them.
- Keep a per-node workload only for data that is node-local (kubelet, node exporter, host metrics); a static target has no per-node dimension to justify it.
- Pin the placement in the convention test that guards the wiring, and require the rollout and credential path to restart the workload that actually carries the receiver.
- WARNING; BLOCKER when duplicate samples corrupt an availability or accounting metric, or the target's rate limit is shared.

35. **A time-series point that describes a window aggregates the range, not the value at each step** — when a change writes a query whose per-bucket point summarises samples over the window (an availability share, an average, an error rate, a percentile):

- Require a range aggregation over the step's window — a range vector (`avg_over_time(x[5m])`, `rate(x[5m])`), a bucket aggregate in SQL, or an explicit window function — rather than the instantaneous value at each evaluation. A bare selector returns the last sample per step: with one series per group it renders only 0 or 100 and misses every event between two evaluations.
- Match the window to the probe or sample cadence and check the edges: a bucket shorter than the cadence holds a single sample, and an empty bucket renders a gap rather than 100 %.
- Exercise the query against a range containing a known dip and confirm the dip appears at its bucket.
- WARNING; BLOCKER when the panel's whole-range figure disagrees with its graph or hides an outage.

36. **A claim that an artefact reads one store covers every query in it** — when a change moves an artefact's queries off a data source (traces to metrics, a deprecated table, an old endpoint) or states that it reads only one source:

- Enumerate every query by the artefact's schema — panels, variable or dropdown queries, annotations, alerts — and move them all. A variable left on the retired source empties the selector once that source's retention expires, while the panels keep working, so the breakage surfaces only later.
- Prefer the store that outlives the others and say the retention it offers; a source whose TTL is shorter than the history the change promises contradicts the claim.
- Pin the claim in a convention guard that scans the whole artefact — every field that can hold a query (see `test-checks.md`).
- WARNING; BLOCKER when the stale query decides what the panels can show.

37. **A change to which config a reader reads is audited at every reader of that config** — when the change makes an owner read a configuration it did not read before (a governing config substituted for the owner's, a fallback promoted, a scope applied to other actors):

- Enumerate every reader of that config, not only the call sites the diff edits: shared helpers, companion scripts and sibling functions open the same file and take fields intrinsic to the owner — its name, identity, or an identifier that labels generated paths, contexts or credentials. Those must still come from the owner's own config whatever the settings substitution does.
- Make the substitution a named helper that returns the governing config for settings, and have each identity read name the owner's config explicitly; name the identity fields per reader and where each is read.
- Require a test where the governing config and the owner config disagree on the identity field and the owner's value wins.
- WARNING; BLOCKER when the substituted identity names another actor's resource (a kubeconfig, credential, account, bucket) or mislabels generated output.

38. **A scope decided by where the session runs is read from the session, not from the object it operates on** — when the change makes behaviour depend on the session's context (a config source, a workspace mode, a tenant) while commands also take an explicit target (a `--project` flag, a path, a user):

- Resolve the scope from the session root — the working directory, a session environment variable, an explicit session-root flag — and keep it fixed however the target changes. Deriving it from the target reads the target's own scope and silently drops the session's mode for every target but the session's own.
- Check every caller that answers a scope question (is this a workspace root? which config governs?) for the value it passes: a command with a target flag is the usual leak.
- Test the session scope with a target that differs from the session root.
- WARNING; BLOCKER when the wrong scope applies another owner's configuration or drops a governing scope.

39. **A removal from a declarative source is reconciled in the target** — when a change deletes a resource from a set a deploy or sync job applies (an alert rule, a route, a policy, a scheduled job):

- Establish what the applier does with entries absent from the source: an upsert-only applier leaves the deleted resource live, and a later apply from another branch that still carries it recreates it. Require the deletion to reach the live system — an explicit delete, or the applier learning to prune — and say so in the change.
- Verify the resource is absent after the apply, and check whether a concurrent apply from an unmerged branch can restore it before the removal lands.
- WARNING; BLOCKER when the stale resource keeps acting — paging, routing, enforcing — after the change lands.

40. **Every entry point that applies the configuration provisions what the change makes it require** — when a manifest or values change makes the applied resource depend on something that must already exist (a Secret referenced by `env`/`envFrom`, an object the template names, a bucket):

- Enumerate every path that applies the change — the manual bootstrap target, the upgrade path, and every automated routine a merge or schedule triggers — and verify each one either provisions the dependency or refuses before applying. A dependency only the documented manual step creates leaves a fresh install and the automated apply to fail after the change lands: the rendered workload cannot start, or the apply waits out its timeout with the old one already replaced.
- Put the preflight in the one invocation every path shares, not in a wrapper only one path uses, and find what the workload really references by rendering the chart, not by reading the values source.
- Have the automated path defer or skip while the dependency is absent, and say in the report which manual step has to run first.
- WARNING; BLOCKER when an install or automated path applies the configuration without its dependency.

41. **A shipped default is a value its consumer can use, never a placeholder** — when a change edits a default value, a seed or migration default, a fallback in generated code, or a template copied verbatim into other repositories:

- Name the consumer of the value (a URL a client dials, a shell command, a package name, a namespace or DNS label) and pass the literal through it: an angle-bracket or template placeholder is unusable there — `<` opens a redirection in the shell, it falls outside a package name's or DNS label's alphabet, and it never resolves.
- Keep every carrier of the default aligned — the distributed config, the migration or seed that writes it into an existing file, the user-facing message and the documentation table — and check that a fallback in generated code reads the same value, never a placeholder beside a real one.
- When the value is deployment-specific, prefer shipping no default (the consumer sets it) or a syntactically valid reserved example (a `.example` domain); never a value that only reads as a placeholder.
- Test the value as shipped: the generated artefact parses and the command runs with the default unchanged.
- WARNING; BLOCKER when a shipped default, copied template or migration writes a value its consumer cannot use.

42. **A value scoped to the caller is rewritten in every place it is named, not only in its own key** — when a change scopes or rewrites an identifier to the caller's own (a database name, a bucket, a prefix, a tenant) and another value repeats it:

- Enumerate every place the identifier appears — a path embedded in a connection string or URL, a host or topic carrying it, a default in a sibling key — and rewrite each to the scoped value. Scoping the dedicated key alone leaves the composite value naming the shared source, and a reader that prefers the composite value lands on the shared resource while every file looks scoped.
- Rebuild the composite from the scoped value; when the composite cannot be rebuilt, drop the inherited identifier or refuse the value rather than leaving the source's in place.
- Read occurrences that repeat the identifier as a bare literal as well as those inside a composite: a command hardcoding the database name beside siblings that interpolate the configured variable bypasses the override and targets the default on any deployment that sets it.
- Test the rewritten composite with the scoping applied, asserting it names the scoped identifier and no occurrence of the source's remains.
- WARNING; BLOCKER when the leftover identifier sends the caller's data to the shared resource.

43. **A rewrite that skips an empty value leaves the value it meant to replace** — when a transform reads a key and writes its rewritten form only while the source value is non-empty (a `continue`, an `if` around the write):

- Treat an empty value for the key as a refusal when a dependent field takes its meaning from it: skipping leaves the original in the output, and an unset database name beside a connection string's path leaves that path naming the shared source.
- Check what the untouched key still says after the skip: the inherited value is not benign, it is the identity the rewrite exists to remove.
- Test the empty case and assert the transform refuses, or explicitly resets the dependent field, rather than writing the inherited value.
- WARNING; BLOCKER when the skipped rewrite leaves a shared or foreign identity in force.

44. **A key a writer emits is the key its readers look up, in every reader** — when a change makes one artefact write map entries that others read by name (a ConfigMap or Secret data key, a generated JSON field, an environment variable, an ini section):

- Name both ends of the contract and compare the exact key string: the writer's key and the lookup every reader performs. A key renamed at the writer, or a reader added beside one that still looks up the old spelling, reads an absent entry as empty and fails at runtime with nothing pointing at the mismatch.
- Enumerate the readers rather than the ones the diff touches — a seeder, a provisioning script, a workload that mounts a specific key — and make every reader accept the key the writer actually emits.
- Test the writer's own output through a reader, not the key spelling the test constructs: a fixture written with the expected key passes while the generator emits another.
- WARNING; BLOCKER when a reader fails to find the entry the writer emitted.
