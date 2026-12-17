---
date: 2026-12-17
keywords: ["zendesk", "oauth", "api-token", "client-credentials", "401"]
aliases: ["zendesk couldn't authenticate you", "zendesk token deactivated"]
trigger-on: ["zendesk-api-auth", "zendesk-oauth-client-credentials"]
---

## Zendesk API tokens are being retired; use OAuth client credentials server-to-server

Zendesk Support API tokens stop working on 2027-04-30: from 2026-07-28 a token unused for 30 days auto-deactivates (reactivable for 60 days), and since 2026-10-27 new tokens cannot be created. Any token failure answers the same `401 {"error":"Couldn't authenticate you"}` as a wrong email, missing `/token` suffix or revoked token, so check the token's status in Admin Center before debugging headers. For unattended server-to-server integrations create a confidential OAuth client, request an access token with `POST https://<subdomain>.zendesk.com/oauth/tokens` (`grant_type=client_credentials`, `client_id`, `client_secret`, `scope`), send `Authorization: Bearer <token>`, and re-request when it expires (default 1800 s); there is no refresh token. An expired or revoked OAuth token returns `401 {"error":"invalid_token"}`, unlike the opaque API-token 401. Scopes are granular (`read`, `users:read|write`, `organizations:read|write`, `tickets:read|write`); the unified `/api/v2/search` endpoint accepts only `read`, and an omitted or empty `scope` can yield full read/write access. Client-credentials tokens act as the user who owns the OAuth client.
