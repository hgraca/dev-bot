---
date: 2026-12-01
keywords: ["php", "message-bus", "handler-convention", "query-bus", "rename"]
aliases: ["QueryClassHandler", "HandlerConvention", "renaming a query forces the handler rename"]
trigger-on: ["message-bus-handler-wiring", "query-rename"]
---

## A `<ORG>/message-bus` handler must be `<QueryClass>Handler` in the query's namespace

`<ORG>\MessageBus\Support\HandlerConvention::getHandlerClass()` builds the handler FQCN as `$messageClass . 'Handler'`. There is no registration map to update, which cuts both ways: nothing to forget, but also no place that names the pair. Renaming a query class silently orphans its handler — dispatch then fails at runtime with no handler found, and static analysis stays green because both classes still exist.

So renaming a query is always a two-class rename, and the handler must land in the same namespace as the new query name: `FindSamlConfigByEmailDomain` → `FindEnforcedSamlConfigByEmailDomain` requires `…\FindSamlConfigByEmailDomain\FindEnforcedSamlConfigByEmailDomainHandler` to become `…\FindEnforcedSamlConfigByEmailDomain\FindEnforcedSamlConfigByEmailDomainHandler`, in the matching directory. A test that dispatches through the real bus is the only thing that proves the pairing — a unit test that constructs the handler directly does not.
