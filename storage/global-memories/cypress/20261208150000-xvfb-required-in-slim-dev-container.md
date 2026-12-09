---
date: 2026-12-08
keywords: ["cypress", "xvfb", "docker", "typescript"]
trigger-on: ["cypress-docker-run", "cypress-included-image"]
---

## Cypress cannot run in a slim node dev image, and the included image rejects newer tsconfigs

A dev container built on `node:*-slim` (or any image without Xvfb) cannot run `cypress run` at all: it fails with `Your system is missing the dependency: Xvfb` / `spawn Xvfb ENOENT`. The obvious workaround — running the suite in `cypress/included:<version>` against the app on a shared docker network — breaks differently when the project is on a newer TypeScript: the image bundles its own TS, so a tsconfig carrying `"ignoreDeprecations": "6.0"` (TypeScript 6) fails compilation with `TS5103: Invalid value for '--ignoreDeprecations'` and the spec errors before any test runs.

The reliable path is to give the _project's own_ container the missing system libraries, so Cypress uses the repo's own TypeScript and config: `docker exec -u root <container> apt-get update && apt-get install -y --no-install-recommends xvfb libgtk-3-0 libnss3 libasound2 libgbm1 libxss1 libxtst6`, then run `npx cypress run` inside it. The install is ephemeral (container only), so it never touches the committed image.

Two further traps in the same setup: a served dev/preview server is usually not reachable by name from another container, so pass the container IP or `CYPRESS_BASE_URL` explicitly; and a production preview build strips React component stacks, so an app crash surfaces only as a generic error-boundary page with `TypeError: Cannot read properties of undefined` — rerun the probe against the dev server to get the real message.
