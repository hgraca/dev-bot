---
date: 2026-12-04
keywords: ["laravel", "dotenv", "env", "immutable"]
aliases: ["env empty string not null", "dotenv immutable override"]
trigger-on: ["laravel-env-fallback"]
---

## An empty `.env` entry is `''`, not null — and `.env` never overrides the real environment

Declaring `SOME_KEY=` in a `.env` file makes `env('SOME_KEY')` return the **empty string**, so a `??` fallback does not fire — `'' ?? $default` is `''`. Only an absent key returns the default. Write `env('SOME_KEY') ?: $default` when an empty value must mean "not set", which is the normal case for a variable a deployment injects.

The second half matters more in containers: Laravel builds its env repository with `RepositoryBuilder::createWithDefaultAdapters()->immutable()->make()`. An immutable repository never overwrites a variable already present in the process environment, so a value injected by Kubernetes or a shell always wins over the same name in `.env`, in both direction — a placeholder line cannot clobber the real value, and a real value in the file cannot overrule the environment. That makes "declare it empty in the template, inject it at runtime" a safe pattern.
