---
name: review-io-checks
description: "Review checks: external calls, credentials, retries, pagination, wire formats and gates."
---

# Io Checks

Read when the diff talks to another process or service.

Numbered 1..26 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **API contract round-trip** — every field required by a request must appear in the response representation (clients cannot round-trip otherwise); computed flags must handle **null vs empty** explicitly; cover with response tests.

2. **Declared interface vs the consumer's parser** — when the change adds a schema, manifest, tool descriptor or protocol message that another component reads:

- Read the consumer's parser and verify it can express **everything the declaration advertises**. A property the consumer drops, or a shape it reads as empty, is the finding even though each side looks correct alone — the feature works from one entry point and silently fails from the other.
- A declaration is not a contract until something enforces it: check that a test or validator fails when the two drift, because this class of mismatch passes every happy-path test.
- **Ask what the validator proves, not what it mentions.** A check that probes the artifact for tokens it must contain passes every artifact that contains them in the wrong place: the value set on one branch and not the other, the guard applied to one half, the clause that can move without the check noticing. Require the assertion to be structural — compare the artifact against the shape it must have, or parse it — and require the check itself to be mutation-tested: take a copy, introduce each defect the check claims to catch, and watch it fail. A validation that cannot be made to fail is not a validation.
- WARNING; BLOCKER when the dropped value makes the feature unusable through its advertised interface.

3. **External list and event reads: paginate, filter, bound by revision** — when the change reads a remote list, timeline or event log to decide something:

- **Paginate**, and filter to the subject (the bot, user or type meant) rather than taking the last entry — a mixed, multi-page response lets an unrelated entry end the logic or hides the one that matters.
- **Bound by the current revision**: an append-only history keeps old answers forever, so "an entry exists" is not "the current state is answered". Compare against the current head/version, or track a cursor taken before the action.
- Distinguish "the call failed" from "the answer was empty": a failure mapped to empty looks like a settled result and turns into a timeout or a silent skip.
- **Push the filter into the query.** A predicate applied client-side after a bounded page (the newest N) silently drops a match that exists beyond the bound; filter upstream, or paginate until the match is found. When the upstream filter needs a canonical value — a full SHA, a resolved id — resolve it first: the short form matches nothing, and that empty answer reads as "no such record".
- **An existence probe is a paginated read too.** "Is this already there?" answered from page one turns an item that sits beyond it into a duplicate create — and the API's own duplicate rejection, or the retry it provokes, then reads as the caller's bug rather than the lookup's. Walk the pages before deciding, cap the walk so it terminates, and let an unreadable page mean "unknown" rather than aborting a flow that used to succeed. Require the fixture to place the item on a later page: a single-page fixture passes against both implementations and is no evidence at all.
- **A list response is one page, and a page-size parameter is a cap rather than the size.** A caller that sends `max`/`limit`/`per_page` once and treats the reply as the whole collection loses everything past the page, and the loss is silent — no error, no short read, just fewer rows. Read until a page comes back shorter than the cap, merging the pages, and bound the walk so a server that ignores the offset cannot spin forever; keep a page that cannot be read a failure, never a shorter result. When the collected rows feed a generated artifact — a map, a configuration, a provisioned set — a partial collection that still passes a non-empty check is the defect: a member on page two is missing from the artifact while the run reports success, and any other consumer that reads the same list without paging then disagrees with it about what exists.
- WARNING; BLOCKER when the read drives an irreversible action or a gate, or when a partial collection becomes an artifact that grants access or provisions what the missing entries name.

4. **A hand-written guard enforces the whole contract, not one token of it** — when the change validates an identifier, name or path segment itself (rather than through a framework validator):

- Derive the contract from what the code does with the value — a filename, a namespace key, a URL segment, a user-visible id — then check the guard against every form that contract forbids: empty, whitespace, the separator alone, a trailing delimiter. A prefix or presence test that admits an empty remainder (`foo:`, `foo: bar`) passes every happy path and ships a malformed identifier into the place the guard was added to protect.
- Require a test per rejected form. A guard whose rejection cases are untested is a comment, and the malformed value only surfaces in the artifact.
- WARNING; BLOCKER when the value reaches the filesystem, an external namespace, or a user-visible identifier.

5. **A request parameter is validated, not coerced** — when the change reads a scalar from request input (query string, form, header) and converts it to a typed value (an integer limit, a page size, a boolean flag, an enum):

- Verify the conversion rejects malformed input instead of casting it. A cast accepts what validation would refuse: a leading-digit string becomes its prefix (`3abc` → 3), an array becomes 1, an empty string becomes 0. Framework input helpers often cast by default — read the helper's implementation in the installed version rather than trusting its name.
- Check that every malformed, missing and out-of-range value lands on the documented fallback or a 4xx, and that a test covers at least one non-numeric and one array input, not only the absent and valid cases.
- WARNING; BLOCKER when the coerced value bounds a query or a resource (a limit of 0 or an unbounded page size).

6. **A gate reads the declaration, not the subset that currently exists** — when the change decides "is everything required here?" by querying for the items themselves (a required-check list, a replica set, a set of migrations, an expected set of files):

- Establish what the query omits. A filtered view reports only what exists **now**, so an item that has not been created yet — a check that has not started, a job not yet scheduled, a file not yet written — is absent from the answer rather than reported missing. "All of the visible items passed" is then a vacuous truth, and the gate reports success on the one state it was built to catch.
- Resolve the expected set from the declaration instead: the repository's configured required contexts, the manifest's declared entries, the source of truth the items are derived from. Compare that set against what reported, and treat a declared-but-absent item as pending, never as satisfied.
- Treat an unreadable declaration as unknown, not as empty. A lookup that fails, is unauthorized, or returns an unparseable body must not collapse into "nothing is required" — that is the same false green by another route. An empty result is a third state too: distinguish "no items declared" from "no items yet".
- WARNING; BLOCKER when the gate's answer is reported as success or drives a merge, deploy or destructive step.

7. **A retry's guard reaches every request the mechanism issues** — when the change retries, replays or re-issues a call, or its text asserts that a mechanism is bounded, safe or behaviour-equivalent:

- Follow the guard — a flag on the request, an attempt counter, a state marker — into **every** request the mechanism creates itself: a token or cookie fetch, a refresh, a probe. Each of those is a new request with fresh state, so a guard stored on the original does not reach it, and a failure there re-enters the same handler: the retry is unbounded while reading as "once".
- Check the dependency's failure modes, not only its success: a rejection, a **resolved non-answer** (a shared hook that returns nothing), a redirect, and a status other than the one the mechanism keys on. A mechanism that only distinguishes "worked" from "the error I retry" replays on the third shape.
- Require the original call to reject when the mechanism's own dependency fails, and never to replay a mutating request after a failed dependency.
- WARNING; BLOCKER when the nested path can re-enter the handler, or a swallowed dependency failure replays a write.

8. **A shared interceptor keeps every caller's contract** — when the change adds or modifies a response interceptor, middleware or cross-cutting hook that several call sites share:

- Verify every branch ends in the outcome the caller expects. A branch that navigates, logs or retries but **returns nothing** resolves the caller's promise with `undefined`; a caller destructuring the response then throws a `TypeError` and the real status is lost. Require a rejection on every error branch.
- Check the status read is null-safe — `error.response?.status`, not `error.response.status` — because a network failure, timeout or abort carries no response object.
- When a new call site adopts the shared hook, check what it now inherits: navigation or redirects on statuses that call legitimately receives, retries, flags. Require an explicit opt-out where a background call must not navigate, and verify the opt-out reaches every nested request the operation issues.
- WARNING; BLOCKER when a legitimate response for an adopting caller navigates the page or loses the error.

9. **A step declared inert is inert in both directions** — when the change adds a probe, a healthcheck, a readiness check, or any step the text calls read-only, silent, or side-effect free:

- **It must retain nothing server-side.** A probe that opens a stateful session, a connection, a lock or a temporary resource must close it on every exit path — including the success path, which is the one nobody notices. A probe running on an interval multiplies the leak by the container's lifetime, and the resource count only shows up as memory growth long after.
- **It must write nothing it inspects.** Resolve, read and compare only: a probe that persists a value (a cache, a stamp, a config key) mutates the state it exists to describe, and a caller that trusts the probe now sees its own side effect as fact. Check the probe's whole call graph, not just its own body — every helper it invokes is part of the claim.
- **A probe's failure must not be indistinguishable from its success.** An exit status the caller ignores, or a swallowed error that reads as "nothing there", converts a broken probe into a clean result.
- WARNING; BLOCKER when the probe runs unattended on a schedule, or when its side effect changes what a later decision reads.

10. **A credential is graded by every surface it travels** — when the change moves a secret to a process, a file or an output, or echoes a caller-supplied value that can carry one:

- Treat a **new output** as a trigger in its own right, not only a moved secret. A line that interpolates a caller-supplied value — a URL, an endpoint, a header, a connection string — is graded even when that value is usually harmless: userinfo and query parameters carry tokens, and the new line echoes them on the success path, where nobody is looking for a leak. A pre-existing leak elsewhere in the file is not a reason to pass the new one.
- Name each surface it reaches and grade that surface, not the intent: the process's **argv** (world-readable through `ps`), the child's **environment**, an on-disk **file** — its mode _and_ the mode of the directory holding it — the log and error paths, and any inspection or debug command the change adds (`--print-config`, `--dry-run`).
- A fix that moves a value from the environment onto the command line has changed the surface, not removed it. The same holds for resolving a reference into a file: the file becomes the credential, so its permissions are now load-bearing.
- An exposure noted as "acceptable if deliberate, worth one line in the docs" is not a grade. Grade by surface and reachability: argv, and a file another user can read, are findings.
- Require the permission to be **enforced**, not attempted. `chmod … || true`, or a check that runs before the `chmod`, continues on a filesystem that ignored it, and the guarantee the docs state is then false.
- WARNING; BLOCKER when the secret reaches argv, a file readable by another user, or an inspection command whose output is pasted into a diagnosis.

11. **An external contract is verified against the implementation that defines it** — when the change binds to a host or library API, or parses a format another component writes:

- Verify the call and response shapes against the installed version or the repository's own working consumer — an event payload under `data` rather than `properties`, a client envelope `{ data: [...] }` rather than a bare array, an agent entry shaped `{ info, parts }` rather than `{ type, content }`. A sibling file's naming is not evidence, and neither is the API of the previous major version.
- For a parser, read the code that writes the format: a record per content block, a repeated message id, a second directory for delegated runs. Group and normalise from that, not from how one sample line looked.
- A fixture built on the implementer's assumption verifies the assumption, not the integration. Take the shape from the writer or a live call.
- Exit status is not proof the requested work ran: a tool can succeed while silently skipping a step (reranking skipped below two results), so assert the observable output that proves it executed — a count, result shape or side effect — and cover the skip case.
- WARNING; BLOCKER when the integration is inert where it ships — the happy-path test passes and nothing ever happens at runtime.

12. **A bounded read proves termination and completeness** — when the change reads a growing file or stream through a window, or grows a scan until it finds what it needs:

- Show where the loop stops. A cap that leaves the window at its previous size spins forever, and a hook that spins hangs the caller; every growth must change the thing the loop reads or end it.
- A truncated read is not a complete one. When the bound is reached with the unit still incomplete, publish nothing and say so — a partial result that downstream treats as whole clears state it should have preserved.
- Keep the per-invocation cost bounded: re-reading a file that grows for the life of a session makes every later call slower than the last.
- Require a test at the boundary, not only below it: the size that exceeds the cap, and the input that never settles.

13. **A request-supplied identifier authorises, not merely scopes** — when a handler looks a row up by an id the requester supplied (query string, body, path segment):

- Verify the lookup is constrained to what the caller is entitled to, not merely to the tenant, account or project the request already sits in. "It resolves inside this tenant" answers _whose_ data it is, not _whether this caller may have it_ — a built-in scope is not an authorisation check.
- Check what happens on a miss: a refusal, or a silent substitution of a different row the caller _is_ entitled to? Substituting serves an object the caller never asked for and hides the denial; it also breaks any caller that bound a choice to one id (a page renders generation A while the follow-up request serves B).
- Test the accessor with an id that exists and is not the caller's to see.
- WARNING; BLOCKER when the id reaches stored files, another user's data, or an action.

14. **A token must carry what the provider's version requires, not only the role** — when a change authenticates to an external API with client credentials or a service account:

- Check the provider version's acceptance rule: an audience and a dedicated client scope are commonly required on top of the role, and a hand-made audience claim may not satisfy it.
- Treat a `401` as "this token is not acceptable here", not "the role is missing", until the token's own claims (`scope`, `aud`, `resource_access`) have been read.
- Anything that caches such a token must drop it and retry once on `401`, or a scope change under it looks permanent.
- WARNING; BLOCKER when the credential grants a privileged operation.

15. **A write to another system is confirmed, and an error answer is a failure** — when a change writes to an external system and then reports success (an HTTP call, a CLI mutation, a config push):

- Verify the client treats a non-2xx answer as a failure: HTTP clients commonly exit 0 on a 4xx/5xx unless told otherwise (`curl` without `-f`, a request helper that ignores the status), so a rejected write is reported as applied and the caller proceeds on state that never changed.
- Confirm the write landed rather than assuming it: read the object back and assert the property the write was for. This also covers the write that raced another writer of the same record — the periodic reconciler, a second operator — which the remote accepts and then overwrites; retry from a fresh read, and fail once retries are exhausted instead of reporting an update that is gone.
- When the record is shared, read **all** the parts the step meant to change, not only the first: a write that sets a primary field and an auxiliary one can lose the auxiliary half and still pass a check aimed at the primary.
- WARNING; BLOCKER when the reported success is the only evidence the write happened.

16. **A successful read is validated before its absence is concluded** — when a change reads remote or stored state and treats "absent" as a legitimate answer:

- Count **three** outcomes, not two: the call failed, the call succeeded with the shape the code expects, and the call succeeded with something else. Folding the third into "absent" is how a guard disappears — a permissions or protection read that returns an unexpected object is reported as "nothing set", and the caller then writes state that drops what it could not read.
- Give each absence answer its own evidence. A status that means "not found" is absence; a successful response is absence only when its own body says so — an empty collection, or a documented marker — never merely because the expected field is missing from it.
- Validate the body's type before a filter consumes it, and validate what the serialisation wrapped: a flag that concatenates pages turns an error object into a one-item list that passes a bare array check and then fails, or yields nothing, inside the shaping step.
- WARNING; BLOCKER when the absence decides a write — a record created, a guard removed, a migration skipped — rather than only what is displayed.

17. **A client is checked against the service's real wire format, and a tool against its runner's contract** — when the change adds code that talks to another process, service, or tool runner:

- Read what the counterpart actually sends, not what a stub returns. A client that parses a bare JSON body works against a fixture that answers JSON and fails against a real streamable-HTTP server that frames every response as `text/event-stream` — the stub proves the mapping, never the protocol. Name the transport in the check: framing, session or correlation ids, compression, pagination.
- Distinguish "the peer answered with an error" from "the peer answered something unparseable", and surface both. Decoding an unparseable body into an empty success reports a transport break as a clean result.
- Match the exit-code contract of whatever executes the code. A runner that treats any non-zero exit as a failure turns a structured refusal into an error the caller cannot read, so a tool whose answer includes a refusal must signal it in the payload and exit successfully; reserve non-zero for genuine failure.
- When the peer rejects a value, reject it at the boundary. A lookup table with a default converts a misspelled option into the default silently, which is indistinguishable from the caller's intent — validate against the documented set first, once, where every branch sees it.
- WARNING; BLOCKER when a real deployment cannot reach the code path the tests exercise.

18. **A new authorization widens what an unattended process may do** — when the change grants a permission, an allow-rule or a token (to a tool palette, an MCP server, a service account, a headless run):

- Verify the grant is scoped to the thing named, not to its container: a rule per server, not a wildcard over every server; a token per action, not a blanket credential.
- Verify it is recorded and reversible: what was granted, by whom, and the path that retires it when the granting module or config goes away. A grant no code retires is permanent.
- Ask what the grant silently widens: enabling a module, installing a package or adding a config entry must not enlarge what a non-interactive run may call without anyone deciding it.
- WARNING; BLOCKER when the widened authority reaches an unattended or production path.

19. **A retryable failure advertises a retry only where replay is safe and the cause is transient** — when the change maps a dependency failure to a "try again" response, status or job re-run: one exception class usually covers several causes (a selection failure, a socket reset mid-operation, a certificate rejection, an unresolvable host), so verify the classification separates the transient ones from those that need intervention; **never** attach a retry hint to an operation whose outcome is unknown — a write that may already have committed must not be replayed — and gate the hint on replay safety rather than on the error alone; and match the whole exception chain (`getPrevious()` or equivalent), since the driver error usually arrives wrapped. Classify by the error code or kind the dependency names, not by the transport status: a 401 on a misconfigured client credential is not a rejected end-user secret, and mapping both to one user-facing outcome lies to the caller and hides the misconfiguration. WARNING; BLOCKER when the advertised retry can repeat a non-idempotent effect.

20. **A cross-cutting failure handler keeps every surface's contract and silences nothing it does not intend to** — when the change adds a branch to a central error handler, middleware or reporter: a generic fallback runs for every path whose specific handler declined, so imposing one body shape there breaks the surfaces that document their own (a problem+json API, a `{code, message}` API, an HTML view) — enumerate them and scope the branch; and suppression written for an HTTP request also silences a queue worker, a CLI command or a scheduled job, where the log is the only evidence — keep the log and suppress only the alerting path. Verify the tests cover a surface that must keep its old contract and a context that must still report. WARNING; BLOCKER when the change makes a real failure invisible or breaks a documented client contract.

21. **A retry has exactly one owner** — when the change retries a call, verify no other layer on the same path retries it too: an adapter with its own attempts wrapped in a command that also loops multiplies the count and repeats the work that already succeeded, so a transient fault that would clear in seconds pins the caller for a minute and a permanent one is tried as many times as the product of the layers. Count the layers between the outermost entry point and the call, keep exactly one retrying, and let a failure that cannot succeed on a second attempt pass straight through. WARNING.

22. **A parse boundary rejects a wrong-shaped success, not only invalid bytes** — when the change consumes a subprocess or service response: exit zero with empty or malformed output is a failure, not an empty result, and syntactically valid JSON that is not the expected object (a `null`, a list, a bare scalar) carries no status to read. Assert the shape before using it and raise with the producer's own stderr, rather than substituting an empty value — the substitution turns a broken producer into "zero results", which is the one class of wrong number no later check can detect. WARNING; BLOCKER when the substituted value feeds a count, a total or a report.

23. **A request from inside the network sends a host the service trusts** — when the change calls a service over a loopback or cluster-local address while the service validates its own host or origin (trusted domains, allowed hosts, origin checks):

- Check the Host header or URL host against the service's configured allow-list, not merely whether the socket connects: an address like `localhost` or a Service name that is not in the trusted list is rejected before the handler runs, so the call fails on every attempt while the network path looks correct.
- Send the trusted host explicitly (or use the canonical URL) and test against the real service configuration; a unit stub that ignores host checks hides the rejection.
- WARNING; BLOCKER when the internal call is how the change provisions, reconciles or restores state.

24. **A signed capability token is not a live flow** — when a change accepts a signed token, nonce or state value in a callback or action route to resume or complete a flow:

- Verify the signature and expiry, then verify against the store that owns the flow that the flow is still live — not cancelled, not consumed, not superseded — before acting on it, and mark it consumed on use. A token whose signature still verifies after cancellation, completion or timeout must be refused rather than opening a fresh callback state for a flow that no longer exists.
- A signature proves who minted the token, never that the operation it authorises is still pending. Where the flow is stored, accept only a token whose identity is present in that live state, and check the consuming lookup itself is not deferred past the decision it guards.
- Bind the token to every component that identifies the exact object and version: owner subject, immutable request or resource id, and a version marker that changes on replacement. A timestamp with coarse resolution (seconds) is not unique — a replacement ready in the same second produces the same signature and replays the old token. Require the immutable id in the signed payload and test a same-second replacement with a new token.
- WARNING; BLOCKER when the token starts a privileged action or its acceptance is reported as a completed operation.

25. **A negotiated protocol value comes from the peer's answer, and fixed framing is parsed after the buffer** — when the change writes a client or proxy for a protocol that negotiates versions, sessions or framing:

- Read the version, session id or capability the peer returned in its handshake response and send that on later requests; echoing the value the client requested selects a version the peer never agreed to. Capture it from the parsed response, not from the request parameters.
- A framed stream's delimiter can split across reads: `\r\n\r\n` arriving as `\r\n` plus `\r\n`, or a multi-byte character cut mid-chunk, misses a per-chunk replacement and the event is never dispatched. Buffer the bytes, split on `\n`, strip any trailing `\r` from the line, and test a frame split inside the terminator.
- Parse only complete messages from the buffer, and flush a final unterminated frame on stream end.
- WARNING; BLOCKER when the wrong negotiated value makes the peer reject every later request, or a split frame stalls the client indefinitely.

26. **A side effect created while proving a credential is undone on every outcome, and its cleanup retries after a stale credential** — when a change verifies a secret by signing in, requesting a token or opening a connection:

- The provider may create durable state that outlives the check — a session, a refresh token, a connection slot. Remove it before answering the caller, and make the removal run on the failure and refusal paths too (a rejected write included): a compensating step placed after a branch that returns is the defect.
- When the cleanup authenticates with a cached credential, drop it on a 401 and retry once, the way the other calls on that path do; log a cleanup that still fails rather than masking the outcome.
- Test success, refusal and provider-failure outcomes for the cleanup, and assert the resource is gone in each.
- WARNING; BLOCKER when a credential or session the caller did not ask for stays active.

27. **A transport-security upgrade is mandatory once requested, and credentials wait for it** — when a client negotiates STARTTLS or another in-band security upgrade on a mail, database or protocol connection:

- Check the command's result and abort before authentication or data transfer unless TLS is established. A library that returns a failure tuple, a method that only raises on some errors, or a catch that falls through to plaintext turns a refused upgrade into a downgrade — never continue the session unencrypted.
- Use certificate-verifying TLS context settings, and treat a rejected upgrade as a hard failure that surfaces to the caller.
- Test the refusal path and assert that no credentials or payload were sent after the rejected upgrade.
- WARNING; BLOCKER when credentials, message content or exported data can be sent in clear after TLS was refused.

28. **An outbound request authenticates in a header, never the URL** — when the change calls an external service with a token, key or signature:

- Send the credential in the `Authorization` header (or the request body the provider's own documentation requires) and never as a query parameter: URLs are recorded whole by proxies, access logs, browser history and error trackers at both ends, so a token in a URL is replayed by anyone who reads those records. Treat an access-token-in-query from an upstream example as a defect unless the provider offers no other transport, and say so in the report when that is the case.
- Check the provider's documented client-authentication transport for token exchanges too (`Authorization: Basic` versus form-body credentials); sending one shape to every provider makes the one that requires the other fail at the provider's door.
- WARNING; BLOCKER when the credential is a token whose reuse grants access outside the request.

29. **Two integrations of the same external provider select the same identity and trust the same signal** — when the change adds its own login or exchange against a provider that another component also talks to (an identity broker, a gateway, a second consumer):

- Verify both sides pick the **same email** and the **same subject**: read the other integration's implementation (a broker's provider class, an installed connector) rather than the provider's profile documentation — it may take the profile's own email over the listed primary, the first listed address over the primary, or a different id field. Record only an email the other side will also report, and only after that same address is marked verified.
- Align the **verification policy** with the other side's default: a provider that never marks its email verified is only trusted if the broker is explicitly told to trust its email, and a provider that asserts verification is not trusted blindly. A portal that accepts an address the broker later refuses to link leaves accounts that can never sign back in.
- Make the fixtures mirror the other integration's selection: a fixture where the profile's email and the listed primary differ, asserted to one choice, locks in the mismatch the integration will hit.
- WARNING; BLOCKER when the mismatch makes a later sign-in, link or reconciliation unable to find the account.

30. **An identity token is verified and bound to the attempt it belongs to** — when the change accepts an OIDC/OAuth ID token, assertion or signed claims document back from an authorization flow:

- Verify the signature against the provider's published keys, require an expiry (`exp`) to be present and not passed, and check the issuer and audience. Accepting a missing `exp` or skipping the issuer check turns a valid token for another context into an accepted one.
- Bind the token to **this** attempt with a nonce: generate it per flow, seal it with the state, send it in the authorization request and require the token's `nonce` claim to equal it. A signature alone proves who minted the token, not that it was minted for this sign-in; a replayed or substituted token from another attempt passes without the nonce check.
- When the flow's state arrives in a cookie, verify the cookie attribute lets the browser send it on the provider's callback method (a cross-site POST callback needs a cookie policy that allows cross-site delivery).
- WARNING; BLOCKER when claims from an unverified or unbound token establish the user.

31. **An optional multipart file input arrives as an empty placeholder** — when a change parses a multipart form that has file fields a user may leave empty:

- A browser submits every `input[type=file]` as a File part even when nothing was chosen: it has an empty name and zero bytes. Treat the placeholder as "no upload" before counting or validating files, or every optional-upload submission is refused with the wrong error.
- Still refuse a named zero-byte file, and validate the real file count and size after dropping the placeholders.
- Test a submission that leaves the file field untouched as well as one that attaches a file.
- WARNING; BLOCKER when the form cannot be submitted without choosing a file.
