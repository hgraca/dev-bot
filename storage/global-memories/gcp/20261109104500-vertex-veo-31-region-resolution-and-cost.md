---
date: 2026-11-09
keywords: ["gcp", "vertex", "veo", "1080p", "generateaudio"]
aliases: ["veo pricing", "veo resolution", "generateAudio", "vertex video region"]
---

## Vertex Veo 3.1: region, resolution and cost

`veo-3.1-fast-generate-001` is served only in `us-central1`; EU regions return 404. Model IDs are the `-001` GA suffixes, not the short `veo-3.1-fast` alias. The `parameters` object accepts `resolution: "1080p"` and `generateAudio: false` — verified live on 2026-11-09: the returned MP4 was 1920x1080, 8 s, with only an `avc1` track and no audio. Pricing in USD per second: 720p silent 0.08, 720p+audio 0.10, 1080p silent 0.10, 1080p+audio 0.12, so 8 s of silent 1080p costs the same as 720p with audio (~$0.80). Output goes to the `storageUri` bucket and the LRO is polled with `:fetchPredictOperation`; a finished operation can carry `error` instead of `response.videos`, so surface `error.message` or a real failure looks like "no videos". Clips are 7–18 MB at 720p/1080p, so stream the GCS object to disk rather than accepting inline base64.
