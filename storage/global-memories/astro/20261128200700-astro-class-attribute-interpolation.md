---
date: 2026-11-28
keywords: ["astro", "class", "attribute", "interpolation"]
aliases: ["class={field} rendered literally", "class attribute not evaluated"]
---

## In Astro, `class="{variable} more"` renders the braces literally

An attribute that mixes text and an expression — `class="{field} mt-0"` — is not evaluated: the element ends up with the literal string `{field} mt-0` and every class in `field` is lost, which shows as an unstyled, collapsed control rather than an error. Use a template literal (`class={`${field} mt-0`}`) or a bare expression (`class={field}`). A component that spreads `...rest` onto its root element is also how extra attributes such as `data-*` reach the DOM — without the spread they are silently dropped, and a script that looks for them finds nothing.
