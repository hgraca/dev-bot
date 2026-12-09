---
date: 2026-11-19
keywords: ["laravel", "HttpException", "withExceptions", "Retry-After", "JsonResponse"]
aliases: ["header not present on response", "render callback loses headers"]
---

## A custom JSON exception renderer must pass $e->getHeaders() or HttpException headers are lost

A `withExceptions()->render()` callback that turns every `HttpExceptionInterface` into `new JsonResponse([...], $e->getStatusCode())` silently drops the headers set on the exception (`Retry-After`, `WWW-Authenticate`, `Allow` …): `throw new HttpException(503, '…', $prev, ['Retry-After' => '10'])` arrives as a bare 503. Pass them as the third argument: `new JsonResponse($body, $e->getStatusCode(), $e->getHeaders())`. Cover it with a feature test asserting the header, since status-only assertions pass either way (flight-service `bootstrap/app.php`, TP-7155, 2026-11-19).
