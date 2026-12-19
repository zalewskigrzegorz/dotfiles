---
name: pdf-form-pl
description: >-
  Fill, merge, print and OCR Polish PDF paperwork (bank and leasing applications, urząd forms, contracts, scans)
  without losing ą/ę/ó/ś/ż, and file the result in the right Dom/<topic> folder on Drive. Use on "wypełnij formularz",
  "uzupełnij PDF", "wniosek leasingowy/kredytowy", "umowa", "akt", "do wydruku", "wydrukuj", "scal skany", "zrób OCR",
  or a fillable PDF from a bank, dealer or urząd. Wraps the generic pdf skill with tool checks and a font fallback.
---

# pdf-form-pl

The generic `pdf` skill covers mechanics; this adds what a Polish form cost ~40 turns to learn (2026-09-29).

## 0. Tool check first (one call)

```bash
for t in qpdf ocrmypdf tesseract mutool; do command -v $t >/dev/null && echo "ok  $t" || echo "MISSING $t"; done
python3 -c 'import fitz, pypdf; print("ok  pymupdf pypdf")' 2>&1 | tail -1
tesseract --list-langs 2>/dev/null | grep -q pol && echo "ok  tesseract pol" || echo "MISSING tesseract-lang (pol)"
```

Missing → `brew install qpdf ocrmypdf tesseract-lang`, `pip3 install pymupdf pypdf` before touching the form. No `reportlab` needed.

## 1. Fill

- `pypdf` field fill first (`PdfWriter.update_page_form_field_values`), then **check the Polish glyphs**: Helvetica forms drop them silently.
- Missing glyphs, or any radio groups (the `pdf` skill's `fill_fillable_fields.py` crashes with `IndexError`) → PyMuPDF overlay: `page.insert_text((x, y), text, fontname="Arial", fontfile="/System/Library/Fonts/Supplemental/Arial.ttf", fontsize=9)`, save with `garbage=3, deflate=True`.
- `Incorrect password` → ask Greg for it in one line; retries never help.

## 2. Verify once

`mutool draw -r 110 -o <scratch>/p%d.png out.pdf`, read each PNG once, fix, re-render only changed pages.

## 3. Scans and OCR

- Merge: `qpdf --empty --pages a.pdf b.pdf -- merged.pdf`.
- OCR: `ocrmypdf -l pol --skip-text in.pdf out.pdf` (`--force-ocr` for image-only, `-l pol+eng` mixed).
- Phone photos: `sips -s format pdf` or PyMuPDF (`magick` isn't installed).

## 4. Where it goes

Drive (`My Drive/faktury`, `Dom/Kredyt`, `Dom/Skaner`), never bazgroly (rule `pii-documents-on-drive.md`). PESEL, ID and account numbers live in the PDF only: never in memory, bazgroly or the transcript beyond what the form needs.

`D=$(echo ~/Library/CloudStorage/GoogleDrive-*/My\ Drive/Dom)`: list it (`find "$D" -maxdepth 2 -type d`) and use the matching folder, never a new top-level one; a topic with no folder → one line asking which.

| Document | Folder |
|---|---|
| car sale, insurance, service papers | `Samochody/<car>` (`Fiesta`, `Elroq`) |
| inheritance, court, kancelaria | `Dziedziczenia/<person>` |
| contracts with people and vendors | `umowy/<party>` |
| anything Greg will print | a copy in `Do wydrukowania` too |
| scans in | `Skaner` (read-only for agents) |

1. **Every field filled, nothing blank for Greg** ("nie uzupełniamy ręcznie, wszystko wpisujemy, ja będę podawał, tylko pytaj", 5666f824). PESEL, ID number, address, account number go into the Drive file. Collect first from `Skaner` scans, Spark, SMS (`chat.db`, ops-traps), never asking him to retype a scan; ask the rest in groups (buyer, terms, the car's legal state), one popup each, write each answer in at once and regenerate the PDF in both folders. A field nobody can know gets a question, never an empty line.
2. **bazgroly keeps the draft only**, as `.md` with personal fields as placeholders.
3. **Report both paths**, each a complete absolute path, plus any placeholder still open.
4. **Printing**: `lpstat -p -d`; no printer configured → say so and give the `lp <path>` line. Never print on your own.
5. **Material to print** (slides, scans, notes) becomes a text PDF: extract or OCR the text, typeset A4 black on white, check with `pdftotext` that it is text and with one rendered page that nothing is cut off; never an image PDF of slides or scans (2026-12-10).
6. Drive sync lags: `ls` the target once after writing, don't re-write on a first miss.
7. **Before ending a family, court or notary case**: `git -C ~/Code/personal/bazgroly ls-files | rg -i '\.(pdf|png|jpe?g)$'` shows nothing from it.
