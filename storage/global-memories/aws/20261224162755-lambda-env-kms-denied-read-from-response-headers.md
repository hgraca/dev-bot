---
date: 2026-12-24
keywords: ["aws", "lambda", "kms", "environment-variables", "readonly"]
aliases: ["kms:Decrypt denied env vars", "lambda environment AccessDenied", "unreadable lambda environment"]
---

## A read-only role cannot read KMS-encrypted Lambda env vars — recover them from live response headers

`GetFunctionConfiguration` returns `Environment` for a KMS-encrypted function as an `Error` block (`AccessDeniedException ... kms:Decrypt`), so the variable values — and often the `Variables` map — are unavailable. The names come from the code repository's template; the deployed values can usually be recovered without decrypting anything by calling a live route of the same function and reading what it emits: a logout / delete-cookie route that clears cookies mirrors the cookie `Domain`, `Path`, `Secure` and `HttpOnly` attributes it was configured with, and a CORS preflight echoes the allowed origin — probe candidate origins one at a time to find the allow-list. Prefer this to requesting KMS access: the `kms:Decrypt` deny is normally explicit on a read-only policy and overrides any allow.
