---
date: 2026-12-14
keywords: ["nestjs", "microservices", "esm", "jest"]
aliases: ["@nestjs/microservices 12 ESM", "Cannot use import statement outside a module nestjs", "safe-instance-decorator not found"]
trigger-on: ["nestjs-major-upgrade", "jest-esm-node-modules"]
---

## `@nestjs/microservices` 12 is ESM-only and breaks Jest; and 11.x minors are not interchangeable

Two failures come from bumping `@nestjs/microservices` alone:

- **v12 publishes ESM.** A CommonJS Jest setup then dies with `SyntaxError: Cannot use import statement outside a module` on `node_modules/@nestjs/microservices/index.js` (`import 'reflect-metadata'`), failing the suites that import `RpcException` or other symbols from it.
- **11.x minor mismatch.** A caret range such as `^11.1.16` resolves to `11.2.x`, whose `nest-microservice.js` requires `@nestjs/core/helpers/safe-instance-decorator` — a helper that `@nestjs/core` 11.1.x does not ship, producing `Cannot find module '@nestjs/core/helpers/safe-instance-decorator'` when the lock keeps `@nestjs/common`, `@nestjs/core` and `@nestjs/platform-express` on 11.1.x.

Keep `@nestjs/microservices` on the exact version that matches the locked `@nestjs/core` (pin it exactly, not with a caret), and treat a 12.x jump as a full ESM migration — moving to Jest ESM support or transforming the package — rather than a routine Dependabot bump.
