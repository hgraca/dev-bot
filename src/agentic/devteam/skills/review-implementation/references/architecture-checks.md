---
name: review-architecture-checks
description: "Review checks: layering, dependency direction, domain model and request-path cost."
---

# Architecture Checks

Read when the diff adds a class, a port, an adapter, an import across a layer, or a registration.

Numbered 1..5 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **Architecture/design smells** — ports named by domain/area (not by implementation); API inputs reduced to what cannot be derived; no duplicated output or duplicated invariants (single source of truth); queries/logic in intent-named private methods; **compare values before mutating** them; check mutation order (comparing post-mutation values is always equal).

2. **Per-request performance** — request-path code must not do work proportional to a global structure per request:

- Do not scan the full route collection (hundreds of routes × regex) per fallback/404 request — use the framework's compiled matcher.
- Keep synchronous waits (e.g. Kafka `flush()`, external calls) short for request-path observers/loops; a 10s per-call stall on outage exhausts workers. Long delivery/retry windows belong in a background/outbox path, and the config comment must state which is which.

3. **A new entry honours the gates its siblings do** — when the change registers an artifact beside existing ones (a hook, a manifest entry, a plugin, a command):

- Enumerate the gates every sibling passes — module enablement, platform, environment — and show the new one passing them too. Registration completeness asks whether the system sees it (the _Registration Completeness_ step); this asks whether the gates that suppress its siblings suppress it as well.
- A dispatcher that never consults the enablement set makes the new entry fire in every project, including the ones that switched the module off. Silence on that path is the defect, not a detail.
- Test the suppressed case, not only the enabled one.
- WARNING; BLOCKER when the entry performs an external side effect for a module its owner disabled.

4. **The architecture linter passing is not evidence that the dependency rule holds** — when a change adds a class, a port, an adapter, or any import that crosses a layer boundary:

- Read the imports of every file the change touches and decide which layer each belongs to. A lint tool enforces only the rules its configuration encodes: a rule naming the modules that may not be imported leaves every other pair allowed, so a domain class importing a concrete adapter exception passes the arch target, CI's static job and a local review alike while inverting the dependency the layering exists to protect.
- When a layer needs a failure contract, an identifier or a value from an adapter, the contract belongs in the port both sides already share — define the exception or value object beside the interface and let the adapter throw or build it. That is the only shape that needs no exception to the rule.
- Treat "the tool is green" as a claim about the configuration, not about the code. Name the rule you checked and the files it applied to.
- BLOCKER: the inversion reintroduces exactly the coupling the layering exists to prevent, and no automated gate will report it again.

5. **The project's architecture rules reach every new type and boundary** — when the diff adds or changes a domain class, a port, an adapter, a DTO, a command, a query or a controller:

- Check each against `devbot:architecture-rules` and the project's architecture document, naming the rule and the files it applied to. The lint job passing is not evidence the rule holds (see the linter check above).
- Domain model: a rich model rather than an anemic one; a value object where the domain already has one for the concept; `final` or sealed where the project's convention asks for it.
- Port contracts: a typed DTO at the boundary, never a raw array crossing a port; a domain exception at the port, never the transport's own; no transport type — a request, a response, a frame — leaking past the port.
- Application boundary: the presentation layer receives a DTO, never a domain entity.
- File placement: the new file sits in the layer the project's structure document names for it.
- Style: symbols imported rather than referenced by an inline fully-qualified name, and every guard explicit rather than implied by what surrounds it.
- WARNING; BLOCKER when the deviation inverts a dependency the layering exists to protect.
