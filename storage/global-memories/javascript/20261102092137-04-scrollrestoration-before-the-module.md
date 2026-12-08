---
date: 2026-11-02
keywords: ["javascript", "safari", "ios", "scrollrestoration", "reload"]
trigger-on: ["scroll-restoration", "opening-film-reload"]
---

## iOS restores the scroll after the deferred module runs — set `scrollRestoration` in the head

A page that must open at the top on reload (an opening film, a full-screen intro) cannot rely on
`history.scrollRestoration = 'manual'` set from a module script: **iOS Safari decides where to restore
after the deferred module has executed**, so the assignment lands too late, the restore happens
anyway, and any `scrollTo(0, 0)` that ran before it is a no-op. Symptom on a real device: the film
replays with the page already scrolled to where the guest was.

What works: set it in an **inline head script, before paint**. Then, while the intro still holds the
page, re-pin on `load` and `pageshow` — but guard both with "am I still in the intro" (e.g.
`document.body.classList.contains('is-filming')`), or a slow image will yank a reader who has already
started scrolling back to the top.

Adjacent trap: a counter-based scroll lock (`hold()`/`release()`) leaks when an opener can be called
twice. Guard `if (!sheet.hidden) return;` at the top of the open function; one leak makes the page
unscrollable after closing, on every browser, which is easy to misread as a Safari bug.
