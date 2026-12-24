---
date: 2026-12-24
keywords: ["javascript", "ts-morph", "node_modules", "eacces"]
aliases: ["ts-morph EACCES mkdir /node_modules", "in-memory lib folder"]
---

## ts-morph queues a real mkdir for its in-memory lib folder

ts-morph serves its bundled default `lib.*.d.ts` files from memory at the virtual path
`/node_modules/typescript/lib`. A type-aware operation (e.g. `node.rename()`) loads them into the
CompilerFactory, and the next `project.save()` flushes a queued `mkdir /node_modules/typescript/lib`
to the real file system: a non-root user gets `EACCES: permission denied, mkdir '/node_modules'`,
while root silently creates the directory (so a root CI runner hides the bug). Fix: give the Project
a `fileSystem` host whose `directoryExistsSync` reports `/node_modules/typescript/lib` and its
parent paths as existing — take the default host from `new Project({ skipAddingFilesFromTsConfig:
true }).getFileSystem()` and wrap that one method before constructing the real project.
