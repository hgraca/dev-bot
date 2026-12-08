---
date: 2026-09-27
keywords: ["python-pptx", "arrowhead", "font", "multi-line"]
trigger-on: ["python-pptx-generate-deck", "python-pptx-connector-arrow", "python-pptx-textbox-styling"]
---

## python-pptx: arrowheads need raw XML, and multi-line text needs every run styled

Two silent defects when generating decks programmatically. (1) There is no API for arrowheads: setting `shape.line.end_arrowhead` raises `AttributeError`. Append the XML yourself — `ln = shape.line._get_or_add_ln()` then `ln.append(ln.makeelement(qn("a:tailEnd"), {"type": "triangle", "w": "med", "len": "med"}))`, importing `qn` from `pptx.oxml.ns`. Without it connectors render as bare lines and a flowchart stops reading as a flowchart. (2) Assigning multi-line text to `frame.paragraphs[0].text` and then styling `paragraphs[0].runs` leaves every later line at the theme default, so the first line looks correct and the rest inherit a different size — hard to notice until someone measures the file. Use `frame.text = tekst` and then loop over `frame.paragraphs` and each paragraph's `runs` to set size, bold, font name and colour on every run. For shapes with several lines, build them as explicit paragraphs in a loop rather than embedding `\n`. Also note that connectors need `begin/end` coordinates and that `add_connector` takes inches, so a helper that wraps both calls keeps the geometry readable.
