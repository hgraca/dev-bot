---
date: 2026-09-18
keywords: ["openai", "structured-outputs", "json-schema", "strict-mode"]
trigger-on: ["openai-structured-outputs", "strict-json-schema"]
---

## Strict structured outputs reject a schema whose `required` omits a declared property

With `strict: true`, the provider validates the `response_format` schema itself before running the call, and it requires **every** property in `properties` to appear in `required` — optionality is expressed by allowing null (`"type": ["string","null"]`), never by omission. Declaring four properties while listing two in `required` fails the whole call:

```
Invalid schema for response_format '<name>': 'required' is required to be supplied and to be
an array including every key in properties. Missing '<prop>'.
```

The response never arrives, so a fail-open caller around that call silently yields nothing — the feature appears to work while never producing data. `additionalProperties: false` is likewise mandatory on every object, and the rule applies at every nesting level (items, nested objects). A test whose fixtures are hand-written JSON never reaches the provider's validator, so assert the invariant against the schema itself: walk `properties`/`items` recursively and check `required` equals the property keys.
