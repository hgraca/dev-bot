---
date: 2026-12-17
keywords: ["laravel", "middleware", "pipeline", "metrics", "exception"]
---

## Metric outcomes recorded at a middleware-pipeline boundary need the callback's throwable

When a processing-duration metric is recorded around `Pipeline::send(...)->through($middlewares)->then($callback)` instead of inside the callback's `finally`, inferring success from "nothing escaped the pipeline" is wrong: a middleware may catch an exception thrown by `$next` and return normally (for example a concurrency middleware that postpones on a lock exception). The callback must capture its throwable class in a variable passed by reference, and the boundary must record that class on the normal-return path too — not only the exception that escapes. Also track whether the callback actually ran so middleware short-circuits that never invoke the handler record nothing rather than a success. By-reference state captured in a closure is invisible to PHPStan's narrowing: annotate the variable with an inline `@var` type or it reports the value as always null.
