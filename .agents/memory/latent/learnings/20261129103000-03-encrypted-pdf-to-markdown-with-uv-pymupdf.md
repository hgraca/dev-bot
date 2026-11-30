---
date: 2026-11-29
keywords: ["pdf", "pymupdf4llm", "uv", "markdown-conversion", "encrypted-pdf"]
aliases: ["password protected pdf to markdown", "scan to markdown", "pdf transcription"]
---

# Password-protected PDF to markdown: `uv` + PyMuPDF4LLM, verified by token count

Converting an encrypted report to markdown for a knowledge base needs three things the obvious tools do not give together: decryption, structure (headings, tables) rather than a text dump, and a verification that nothing was lost.

```bash
PDF_PW='…' uv run --quiet --with pymupdf4llm python3 convert.py
```

- **`uv run --with`** gives a throwaway environment, so no PyMuPDF install lands on the machine for a one-off conversion.
- **Decrypt in-process, never on the command line.** `fitz.open(path)` reports `doc.needs_pass`, and `doc.authenticate(os.environ["PDF_PW"])` takes the password; reading it from the environment keeps it out of argv, shell history and logs. `pdftotext -upw` and `pdfinfo` handle the password too, but they only produce flat text.
- **`pymupdf4llm.to_markdown(doc)`** emits real `#` headings, GFM tables, and `<!-- picture text -->` blocks for image-borne text. Its "RapidOCR is missing" warning is harmless when the pages carry a text layer — check the output before installing OCR for a document that does not need it.
- **Verify two ways.** Compare alphanumeric token multisets before and after any post-formatting pass (7,903 in, 7,903 out here) to catch silent loss, and run the project's own prettier invocation over the result — the file has to satisfy the lint gate once it is tracked, and the local formatter version must match CI's pin.
- **Keep the TLP/classification marking in the transcription.** A converted report usually carries a distribution caveat that a summarising pass would drop; it belongs at the top of the file that replaces the original.
