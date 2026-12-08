---
date: 2026-10-29
keywords: ["php", "aws-sdk", "retries", "http_handler", "phpunit"]
aliases: ["AwsClientTrait http_handler seam", "retry_mode adaptive"]
trigger-on: ["aws-sdk-client-construction", "aws-sdk-retry-testing"]
---

## The AWS SDK `http_handler` seam bypasses error parsing, so SDK retries cannot be tested through it

Passing `http_handler` to an AWS SDK client replaces `WrappedHttpHandler` rather than sitting inside it. Two consequences bite when a project injects a PSR-18 test double there: returning a `400` with a `{"__type":"ProvisionedThroughputExceededException"}` body is **not** converted into an `AwsException` — the SDK hands it back as a successful `Result` carrying only `@metadata.statusCode`, so `Rules` never fire and no retry happens; and throwing a `GuzzleHttp\Exception\ClientException` from the handler escapes unparsed as a raw Guzzle exception, which the retry decider cannot classify. Only throwing an `Aws\Exception\AwsException` already carrying `['code' => 'ProvisionedThroughputExceededException']` produces retries, which is not what production does. Test retry _wiring_ (config passed to the client constructor) rather than the retry loop. Separately, `'retries' => <int>` is the legacy option and means **retries**, not attempts — `'retries' => 1` yields two attempts. Use the array form `['mode' => 'adaptive', 'max_attempts' => 5]` so the name matches the semantics, and note that `getConfig('retries')` returns `null` after the resolver has consumed it.
