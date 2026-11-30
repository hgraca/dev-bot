---
date: 2026-11-25
keywords: ["app-map", "file-system-access", "svg-export", "foreignobject", "skill"]
---

## AppMap keeps a File System Access handle and exports a content-fit SVG

The app-map editor (`src/agentic/docs/skills/app-map/assets/AppMap.html`) loads through `showOpenFilePicker` and keeps the `FileSystemFileHandle`: Save writes into it, Save as and Export SVG pass it as `startIn`, and Reload re-reads it from disk. Browsers without the File System Access API fall back to `<input type=file>` plus a download, where Save downloads, Save as is the only picker, and Reload re-reads the last loaded `File` snapshot. A browser cannot address the OS home directory, so with no handle the picker omits `startIn` and keeps its own default — an accepted limitation, stated in the skill rather than faked. Export writes a `foreignObject` wrapping a clone of `#board`, sized to the measured content box plus exactly 10px (`ceil(box.x + box.w) - (floor(box.x) - 10) + 10`, so no side is ever under 10px), with selection classes and resize handles stripped and group children clipped to their group. `New` drops the association so Reload returns to disabled. The trade-off is that the exported file renders in browsers but not in Illustrator or Inkscape.
