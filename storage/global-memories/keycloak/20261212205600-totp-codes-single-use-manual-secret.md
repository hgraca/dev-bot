---
date: 2026-12-12
keywords: ["keycloak", "totp", "otp", "code-reusable"]
aliases: ["invalid authenticator code after enrolment", "otp code already used"]
trigger-on: ["keycloak-totp-e2e", "keycloak-otp-policy"]
---

## TOTP codes are single-use in Keycloak, and only manual mode prints the secret

`OTPCredentialProvider.isValid` spends every code it accepts in the single-use store for `period × (2 × lookAheadWindow + 1)` seconds unless the realm sets `otpPolicy.codeReusable` true. A test that enrols a second factor and then signs in again within the same 30-second window submits the code the enrolment just consumed, and Keycloak answers "Invalid authenticator code" — take the challenge's code from a later window, and submit early enough in it that the click cannot cross the window's end. The enrolment page's hidden `#totpSecret` is an opaque encrypted token, not the base32 secret; the readable secret is `#kc-totp-secret-key` in manual mode (reachable via `#mode-manual`), and the form posts `#totp` and `#userLabel` with `#saveTOTPBtn`. The challenge form is `#kc-otp-login-form` posting `#otp`. Verified on Keycloak 26.8.2.
