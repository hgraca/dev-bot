---
date: 2026-12-14
keywords: ["vite", "rolldown", "manualchunks", "build"]
aliases: ["manualChunks is not a function", "vite 8 build fails manualChunks", "Expected Function but received Object"]
trigger-on: ["vite-8-upgrade", "rollup-manualchunks"]
---

## Vite 8 (Rolldown) requires `manualChunks` to be a function

Vite 8 replaces Rollup with Rolldown. The legacy object form of `build.rollupOptions.output.manualChunks` — `{ ui: ['@mui/material', ...], vendor: [...] }` — fails the build with:

```
Warning: Invalid output options — For the "manualChunks". Invalid type: Expected Function but received Object.
TypeError: manualChunks is not a function
```

Rewrite it as a function that returns a chunk name per module id:

```ts
manualChunks(id: string) {
    if (!id.includes('node_modules')) return;
    if (/node_modules[\\/]@mui[\\/](x-data-grid-pro|x-date-pickers-pro|icons-material)/.test(id)) return 'components';
    if (/node_modules[\\/](@mui[\\/]material|@emotion[\\/]react)/.test(id)) return 'ui';
    if (/node_modules[\\/]react(-dom|-router)?[\\/]/.test(id)) return 'vendor';
}
```

Rollup accepts the function form too, so the change can land on vite 7 first and the vite 8 bump then applies cleanly. Two things to know: order matters (test more specific package prefixes first — `@mui/x-*` before `@mui/material`), and chunk _sizes_ shift between bundlers because Rolldown resolves the manual-chunk graph differently — the same chunk names survive but contents move between them, so smoke the built app rather than trusting identical names.
