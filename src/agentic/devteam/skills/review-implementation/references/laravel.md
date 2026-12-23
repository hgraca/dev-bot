---
name: review-laravel
description: "Review checks: Read when the diff touches a Laravel application."
---

# Laravel

Read when the diff touches a Laravel application.

Numbered 1..16 within this file.

1. **Async/distributed command correctness** — for commands dispatched async (message-bus/queue):

- Derive behaviour from **persisted state**, not a flag carried on a single queued message (a lost/retry-exhausted message silently loses the intent).
- Make dispatch **idempotent**: a retried command must re-enqueue the lost side-effect when the persisted state says it is still pending.
- Check-then-act races: an existence check is not atomic with a later insert — convert the resulting DB constraint failure into the intended domain exception (e.g. non-retryable conflict) instead of leaking a generic DB error that retries forever.
- Cancellation paths must **clear persisted flags/states** — a cancelled operation must not leave a flag that permanently blocks the feature.
- A retried command must **re-validate every dispatch-time precondition from persisted state**, not just one field. Distinguish **terminal no-op states** (cancelled, never eligible — return silently, a later re-dispatch is impossible or unnecessary) from **retryable not-ready states** (e.g. awaiting confirmation or dependency sync — throw so the bus retries). A retry that swallows a not-ready state as success permanently loses the intent.
- Verify the **re-dispatch path exists** for every state that becomes ready without saving the aggregate that triggers the observer (e.g. confirmation or group-sync rows saved without a `Trip::save()`): if no later observer fires, the ride/job is permanently missed unless the command retries itself.
- Do not judge atomicity on an assumed transaction boundary: establish from configuration that a transaction wrapper sits in a middleware list that actually runs for this message (dispatch-time lists carry logging and context, never the wrapper), and establish how this project **composes** those lists — a configured list may replace the defaults or merge with them, so read the semantics rather than assuming replacement. The generic rule is in `devbot:software-development` → `annexes/system-design/message-bus.md`; the `<ORG>/message-bus` keys (`command_bus.sync_middlewares`, `command_bus.async_middlewares.execution_middlewares`, `event_bus.execution_middlewares`, `transaction.max_nested_transactions`) are in `annexes/php/message-bus.md`.

2. **Test coverage of security-critical and infrastructure code** — adapters, middleware, and security-critical branches need **direct tests**, not only handler-level tests with fakes; cover the happy path and every rejection path; verify security claims at runtime (e.g. a signature validated by the _secondary_ key when multi-cert support is claimed).

- A test must exercise the **real middleware stack on the path under test** — `WithoutMiddleware` (or a fake auth guard) masks exactly the auth/preflight behaviour the change is about; add a middleware-enabled test for auth-gated routes (e.g. an OPTIONS preflight must be answered before auth rejects it).
- A test that needs a **specific host** must build the request itself: the feature-test client derives scheme and host from the app root, so an `HTTP_HOST` server var never reaches `$request->getHost()`. Construct it with `Request::create('https://host/path', 'OPTIONS', server: [...])` and invoke the unit under test directly; a test whose two sides both resolve `localhost` proves nothing about host-dependent behaviour.
- A test that **passes via type coercion** (e.g. asserting a `string` where an `int` column stores `0`, MySQL coerces `'PHPUNIT_RIDE_ID'` to `0`) proves nothing — assert the real persisted value in its true type so the test fails if the value is never written.

3. **HTTP error/exception semantics** — a domain exception mapped to an HTTP status must carry that semantics itself and behave consistently across every response path:

- Extend `HttpException` with the status (e.g. 409) so any path that falls through to the default renderer still returns 4xx instead of 500 — do not rely only on named handlers matching the exception.
- Bound status-range checks to **400–499**: a `< 500` check accepts 1xx/2xx/3xx and renders a non-error page for e.g. a 302 without its `Location` header.
- Preserve `HttpException` headers (`Allow` on 405, `WWW-Authenticate` on 401, `Retry-After` on 429) on the rendered response.
- Only render **vetted messages** (the explicit domain exception) to signed-out users; arbitrary 4xx messages may carry internal context.
- Apply the same exception type across **all sibling code paths** (e.g. `updateCost` and `updateSales` both throw `InvoicePeriodClosedException`), not just the path under test.

4. **Catch-all fallback & HTTP-method semantics** — when a catch-all/fallback route is added or changed:

- Preserve real-route **405 + `Allow`** for paths registered under another verb; map only truly-unknown paths to 404. A catch-all matching every verb turns legitimate method mismatches into 404s.
- Derive the `Allow` header from **non-fallback routes only**; if the catch-all matches every verb, an OPTIONS probe advertises methods that do not exist.
- Answer OPTIONS **before auth middleware** for authenticated groups: register a dedicated pre-auth OPTIONS route (a fallback inside an auth group makes preflight return 401). Keep every fallback's OPTIONS branch reachable — excluding OPTIONS from a shared helper silently disables the controllers' OPTIONS handling.
- Route registration order decides precedence for same-URI patterns; verify with a middleware-enabled test, not just a `WithoutMiddleware` one.

5. **View/layout rendering** — a view rendered as a response must extend a layout: a Blade file containing only `@section` blocks produces an **empty body** when used as the top-level view. Wrap it in the layout's `viewContent`/`contentView` slots, and add a test asserting the rendered body contains the intended content.

6. **Laravel Authorization & Policies** — when a Laravel controller's `authorize()` calls or policy methods are added or modified:

- Verify controller `authorize()` calls pass VOs to policies, not raw primitives, when VO already constructed in controller.
- Verify policy methods accept corresponding VO type, not primitive.

7. **API resource serialization is scalar** — for every field in a resource `toArray()` or a JSON response array:

- Verify the value is scalar (string/int/bool/array). Backed enums must use `->value`; value objects must use `->getValue()` (or an explicit string conversion). Never rely on implicit `JsonSerializable`.
- json_encode of a PHP backed enum (no `JsonSerializable`, no public properties) silently yields `{}` — clients receive `"status": {}` with no error. A VO that implements `JsonSerializable` works but relies on the interface staying present.
- Response tests must assert the serialized field value (`assertJsonPath('data.status', 'active')`), not just presence — the bug only surfaces when a test reads the field.

8. **Validation bounded to DB schema** — for every string field validated by a FormRequest:

- Verify a `max` rule matches its DB column length (`string(255)` column → `max:255`); oversized input must fail validation (4xx) before reaching the DB (500).
- Check list-item rules too (`email_domains.*`), not just scalar top-level strings. A unique-index column (`string(255)`) exceeded by input is the common 500 leak.

9. **DB constraint-violation → field mapping** — when a handler converts a unique-key `QueryException` (MySQL 1062) into a 4xx validation error:

- Verify the mapped field matches the actually-violated constraint, not a hardcoded field. Parse the key name from the error message (`for key 'schema.table_index'`) and map it (e.g. `*_slug_unique` → `slug`, `*_owner_key_unique` → `owner_type`); fall back to a default only for unknown keys.
- A 400 that blames the wrong field (always `email_domains` when `slug`/`owner_key`/`idp_entity_id` was violated) misleads clients and makes conflicts unresolvable.

10. **Case-sensitive identifiers need binary collation** — when a migration creates a column that stores identifiers matched server-side (SAML entity IDs, codes, tokens):

- Verify the column uses a case-sensitive (binary) collation, e.g. `->collation('utf8mb4_bin')`. The default `utf8mb4_unicode_ci` is case-insensitive: a UNIQUE index and lookups (`WHERE col = ?`) conflate values differing only by case.

11. **Single-use cache consumption must be atomic** — when a one-time token/correlation value is consumed from the cache:

- Verify the consume is atomic. `Cache::pull()` is read-then-delete (get + forget): two concurrent requests can both read the same value before either delete lands, breaking single-use guarantees. Guard with a cache lock (`Cache::lock(...)->get()` + `finally` release) or an atomic GETDEL.

12. **Route params constrained to value-object constructors** — when a route parameter feeds a value-object/entity constructor (`new SomeUuid($routeParam)`):

- Verify the route constrains the parameter (`->whereUuid('uuid')`, etc.) so malformed input is a 404, not a constructor exception (e.g. `InvalidUuidException` → 500).

13. **A hand-written matcher reproduces the framework's own matching rules** — when the change re-implements a check Laravel already performs (matching a path against a config list, comparing origins, resolving a route):

- Verify it accepts **every shape the config key accepts**. A path list may be flat, or keyed by host with each host carrying its own list (`['portal.example.com' => ['api/*']]`); a matcher that reads only the top-level list silently drops every keyed entry, so those paths exist in configuration and never match.
- Verify the **edge values**: `'/'` is the root path itself, not an empty prefix — trimming slashes from every entry turns it into `''`, which then matches everything or nothing depending on the matcher. Read the framework's implementation (`Illuminate\Routing\Route::hasMatchingPath`, `CorsService::isOriginAllowed`) and copy its normalisation instead of inventing one.
- Require a test per shape the key can take — flat list, host-keyed, root path — because the flat-list test passes while the other two are dead.
- WARNING; BLOCKER when the dropped shape or value is the one the deployment actually configures.

14. **A query-builder read bypasses the model's casts** — when a change reads a column with `value()`, `pluck()`, `DB::table()` or a raw `select` instead of loading the model:

- Verify the caller expects the raw driver type. `Model::query()->whereKey($id)->value('is_backoffice')` returns `1`/`0`, not the `boolean` the model's `casts()` produces, so a strict `=== true` is false and the branch taken is the wrong one. The same holds for dates, enums, decimals and JSON columns.
- Prefer the cast attribute off a loaded model (`$model->is_backoffice`); where the scalar route is deliberate, cast explicitly (`(bool) $value`, `(int)`, `CarbonImmutable::parse()`) and say why.
- Require a test covering the value the cast decides — both sides, not only the one the fixture happens to produce.
- WARNING; BLOCKER when the value decides authorisation, attribution, a status transition or a destructive action.

15. **A write honours the column's nullability and default, not the model's intent** — when a change assigns attributes to a model from a source where a value can be absent (an optional field of a spec, a partial payload, an inherited row):

- Establish each target column's reality from the schema or migration — `is_nullable`, `column_default`, `data_type` — rather than from the property's type. Assigning `null` to a `NOT NULL` column fails outright under strict SQL mode and is silently coerced to the column default otherwise, so the intent is hidden either way.
- Write the column's default explicitly (`$spec->value ?? 0`, `?? ''`) and say in the comment that "absent" means the default. Do not pass `null` and let the connection decide.
- Keep "absent" and "clear" apart. Dropping absent keys with `array_filter(..., fn ($v) => $v !== null)` applies a _gap-fill_ policy silently: a value the source omits then keeps whatever the row already had. Where the policy is "overwrite", write the defaults and filter nothing; where it is "gap-fill", say so — the two must never be one unstated filter.
- Require a test that starts the row with a different value in every column the change writes, so a cleared column and an inherited one cannot both pass.
- WARNING; BLOCKER when the column is read later as present — a currency, a rate, a status, an attribution — where one of the two values is wrong rather than merely different.

16. **A constraint stated only in the HTTP request is not a rule** — when a change adds validation to a FormRequest for a value the command persists:

- Enumerate every request rule that bounds a persisted value (`min:`/`max:`, `numeric`, `required_if`, `prohibited`, `distinct`, enum) and check the use-case validator — or the domain — rejects the same input. A command dispatched from the CLI, a job, the scheduler or another handler never runs the FormRequest, so a rule that lives only there is enforced on the HTTP caller and bypassed by every other one.
- The command validator is the boundary that holds for every delivery mechanism; the request may repeat it for a fast 422, never replace it. Flag any constraint present in one and absent in the other.
- Require a test that drives the command directly with the rejected value (negative amount, duplicate item, forbidden combination) and asserts the validation error — a request test stays green while the command path is open.
- WARNING; BLOCKER when the unbounded value is money, an authorisation scope or reaches a destructive step.
