# Free OCR for photographed and PDF menus, Hebrew first (#505)

> **Note.** Surya's code and the word fixer measured here are deleted (D68). The last commit that has them is `fb41be2e7a00f89d13a8f9f9d4b45a2d58df79b4`. Tesseract is what the server reads with.

Measured on 2026-12-02 and 2026-12-03 on one Windows 11 desktop (Intel Core
i7-10700, 8 cores, 64 GB, NVIDIA RTX 2080 SUPER 8 GB). Every engine ran on
this machine. No page, image or dish left it. Nothing went to Gemini or any
other model API, and nothing went to a cloud OCR service. The only network
traffic was plain downloads of public menus and of the engines themselves.

**The question (#505):** can a free tool turn a photographed or PDF menu
into text that Keton classifies about as well as it classifies a clean menu?
The answer decides how #506 and #507 replace Gemini (D15) on the scan path.

## Short answer

1. **PDF: read the PDF's own text, do not OCR it.** 36 of the 38 pages in
   the 9 PDFs tried (the owner's PDF included) carry a text layer. The two
   without one are the first and last page of one menu, each a single
   image. pypdfium2 reads that layer in Hebrew logical order in **0.03 s a
   page**, and through today's parser Keton agrees with the clean-text
   verdict on **79%** of Hebrew PDF dishes.
   pdfplumber writes Hebrew in visual (reversed) order: 25%. Do not use it
   for Hebrew.
2. **Photos: Tesseract 5 is the only free, CPU-only, small engine that
   reads Hebrew here, and it is not good enough on its own yet.** It needs
   the `tessdata_fast` `heb+eng` models, `--psm 3`, small images scaled up,
   and its word boxes used to put each price back on its dish's line (the
   `-rows` reader). With all of that, Keton agrees on **54%** of the dishes
   on the five Hebrew pictures and **70%** on Hebrew PDF pages rendered as
   images. It takes **2.4 s a page on one core**. Surya 2.5 reads Hebrew
   letters better, but only matches Tesseract on Keton agreement (58% /
   68%). It needs a GPU to be usable (3 to 8 minutes a page on 8 CPU
   cores), and its weights' licence stops companies above $5M in revenue
   or funding.
3. **The bottleneck is structure, not letters.** Even a perfect transcription
   with no descriptions gets only 81% agreement. That is the "names only"
   bound below: Keton needs the descriptions. Today's paste parser
   (`text_menu.parse`, `TextMenuSource.parse`) cannot attach a Hebrew
   description unless prices sit on the dish lines and descriptions do not
   wrap. OCR and PDF text break both conditions, so description lines
   become dishes. Keton then gives a verdict to almost every such line:
   between 0.8 and 4 extra non-dishes shown per real dish.
4. **Recommendation for #506: build the reader on the server, in
   `/v1/scan`.** Use the text layer first, then Tesseract `heb+eng` on image
   pages. Add a layout-aware menu structurer between them and Keton, and
   do not route OCR text through `text_menu.parse` unchanged. Add a
   not-a-dish filter for OCR lines. The deployment needs and the order of
   work are in "What #506 and #507 should build".

## What was measured

**Menus (14 units, 325 dishes).** Each unit is one page:

| Group | Units | Dishes |
|---|---|---|
| Hebrew PDF pages (text layer present) | 6: the owner's PDF (page 2, a bilingual grid), a Word-exported dairy menu, and four InDesign menus (two of them bilingual, one in three columns) | 149 |
| Hebrew pictures | 5: the owner's PNG (586 x 837, dense, colourful), two real phone photographs from Wikimedia Commons (a restaurant menu, a price sign at a fast-food stand), two **synthetic** phone photos made from PDF pages (rendered at 200 DPI, perspective warp, rotation, uneven light, blur, 1280 px, JPEG q70) | 123 |
| English | 3: two PDF pages, one synthetic photo | 53 |

The menus were downloaded with plain GETs from rest.co.il, isrotel.com,
firststation.co.il and Wikimedia Commons. Their files, their text and the
transcriptions are not in git. The full source list, with licences and the
synthetic recipe, is `ml/eval_505/SOURCES.md` on the measuring machine.
Each unit's ground truth was transcribed by hand into
`ml/eval_505/truth/<menu>.json`: categories, then dishes with name and
description, plus the second language of a bilingual menu. The
transcription was done by Claude from the rendered page images and checked
against each PDF's text layer. **No person has reviewed it.**

**The pipeline is the server's own.** The steps are:

1. A reader (`backend/tools/ocr_read.py`) turns the page into text.
2. `clean_ocr` removes bidi marks: Tesseract starts many Hebrew lines with
   U+200F, which the parser reads as a bullet.
3. `app.keto.text_menu.parse`, the parser behind `/v1/text-menu` and the
   Python port of `TextMenuSource`, makes a menu.
4. Its dishes run through Keton (the `keton-0.4` bundle) exactly as the server
   serves a `scan` menu: `dish_inputs`, validation, `dish_text`, the
   runtime, `decide`, `compose_menu`.

`backend/tools/ocr_eval.py` matches parsed dishes to the truth, one to one,
on normalised names: a fuzzy ratio of at least 0.8, or the name found inside
a longer parsed line. It counts:

- **recovered**: truth dishes with a match.
- **exact**: the normalised name is equal to the truth.
- **desc**: of the truth dishes with a description, those whose description
  arrived with the dish.
- **junk shown**: parsed lines that match no dish but that Keton gives a
  verdict, so the app would list them.
- **Keton agreement**: the share of all truth dishes whose matched dish gets
  the same verdict as Keton gives the clean transcription. A lost dish
  counts as a disagreement. This is the number that matters for #506. It is
  agreement with Keton on clean text, not correctness against labels.

Two bounds come from the truth itself:

- `truth-lines`: each dish as `name 50` with its description on the next
  line. It gets 100% by construction.
- `truth-names`: the same with no descriptions. Every name is right and
  nothing else is there.

## The comparison

Speeds are seconds per page, one thread (`OMP_THREAD_LIMIT=1`), averaged
over the pages read, measured with nothing else running on the machine,
except where a cell says otherwise. Surya's GPU times are from the scoring
run.
Rendering a PDF page to an image is not counted. "He PDF" is the 6 Hebrew
PDF pages (as text layer, or rendered at 300 DPI for OCR). "He pic" is the
5 Hebrew pictures. "En" is the 3 English units (the text layers read 2).

| Engine and settings | Runs where | Licence | Install size | s/page | Recovered he PDF / he pic / en | Names exact he PDF / he pic / en | **Keton agreement** he PDF / he pic / en | Junk shown per dish he PDF / he pic |
|---|---|---|---|---|---|---|---|---|
| *Bound: clean text, one dish per line (`truth-lines`)* | - | - | - | - | 100 / 100 / 100% | 100 / 100 / 100% | **100 / 100 / 100%** | 0 / 0.03 |
| *Bound: names only, no descriptions (`truth-names`)* | - | - | - | - | 99 / 100 / 100% | 99 / 100 / 100% | **85 / 78 / 77%** | 0 / 0 |
| PDF text layer, pypdfium2 5.15.2 | server (any OS); phone not measured | Apache-2.0 / BSD-3-Clause (PDFium BSD-3-Clause) | 8.4 MB installed | **0.03** | 98 / - / 95% | 58 / - / 38% | **79 / - / 74%** | 1.1 / - |
| PDF text layer, pypdf 7.2.0 | server, pure Python | BSD-3-Clause | 4.1 MB | 0.15 | 98 / - / 95% | 48 / - / 38% | **74 / - / 77%** | 1.3 / - |
| PDF text layer, pdfplumber 0.11.11 | server | MIT (pdfminer.six MIT) | 10 MB | 0.37 (not re-timed idle) | 43 / - / 90% | 3 / - / 21% | **25 / - / 64%** | 1.4 / - |
| Tesseract 5.4.0, `tessdata_fast` heb+eng, psm 3, scaled up | server or desktop (CLI) | Apache-2.0 (engine and models) | models 0.96 MB heb + 4.1 MB eng; on Debian see "Deployment" | **2.7** | 83 / 66 / 77% | 36 / 20 / 26% | **64 / 47 / 60%** | 1.1 / 1.2 |
| same, word boxes with prices put back on their rows (`-rows`) | same | same | same | **2.4** | 92 / 71 / 92% | 41 / 25 / 49% | **70 / 54 / 74%** | 1.2 / 0.8 |
| Tesseract `tessdata_best` heb+eng, psm 3, scaled up | same | Apache-2.0 | models 3.7 MB heb + 15.4 MB eng | 5.4 | 84 / 66 / 77% | 38 / 20 / 26% | **63 / 46 / 60%** | 1.1 / 1.2 |
| same, `-rows` | same | same | same | 6.6 | 92 / 68 / 92% | 43 / 25 / 49% | **70 / 49 / 72%** | 1.2 / 0.9 |
| Tesseract fast, psm 3, **not** scaled up | same | same | same | 4.4 (contended run) | 85 / 36 / 79% | 37 / 12 / 25% | **68 / 24 / 58%** | 1.1 / 0.8 |
| Tesseract fast, psm 4 (one column), scaled up | same | same | same | 4.3 (contended run) | 81 / 61 / 75% | 14 / 7 / 17% | **58 / 38 / 55%** | 0.8 / 1.1 |
| Tesseract fast, psm 6 (one block), scaled up | same | same | same | 4.5 (contended run) | 75 / 60 / 77% | 12 / 6 / 2% | **50 / 33 / 47%** | 0.8 / 1.2 |
| Tesseract fast, psm 11 (sparse text), scaled up | same | same | same | 2.9 | 85 / 75 / 98% | 48 / 42 / 49% | **63 / 50 / 74%** | 2.1 / 4.2 |
| same, `-rows` | same | same | same | 2.8 | 89 / 84 / 94% | 52 / 50 / 49% | **67 / 58 / 68%** | 1.3 / 3.5 |
| Surya 2.5 (`surya-ocr` 0.24.0, Q8_0 GGUF, llama.cpp), image as given | GPU server; CPU possible but slow | code Apache-2.0; **weights modified OpenRAIL-M** (see below) | weights 836 MB (Q8_0 629 MB + projector 207 MB); llama.cpp CPU build 65 MB; Python client 60 MB | GPU: median 14, 6 to 38 (first request 160); CPU (8 threads, idle, scaled-up pages): 199 for a 13-dish page, 487 for the owner's 36-dish PNG | 94 / 57 / 94% | 60 / 20 / 49% | **68 / 37 / 70%** | 1.5 / 2.1 |
| same, small images scaled up first (`surya-up`) | same | same | same | GPU: median 15, 7 to 64 | 94 / 80 / 94% | 60 / 22 / 49% | **68 / 58 / 70%** | 1.5 / 1.1 |

Over all 325 dishes, Keton gives the clean-text verdict to:

| Reader | Share of all 325 dishes |
|---|---|
| `truth-names` | 81% |
| pypdfium2 text layer (188 PDF dishes) | 78% |
| Tesseract fast psm 3 `-rows` | 65% |
| Surya scaled up | 64% |
| Tesseract fast psm 11 | 60% |
| Tesseract fast psm 3 | 57% |

The clean transcription's verdicts are 156 `nonKeto`, 142 `modifiable` and
27 `orderAsIs`. The errors that matter most:

- **Red dishes read as green.** Every reader sends at most 3 of the 156
  `nonKeto` dishes to `orderAsIs`.
- **Green dishes lost.** The `orderAsIs` dishes are lost more often. Of the
  27, a matched dish gets another verdict 16 times with Tesseract `-rows`,
  15 times with Surya and 3 times with `truth-names`. The PDF text layer,
  which reads only the 8 PDF pages, does it 6 times.

The full results are in `ml/eval_505/out/scores*.json` on the measuring
machine. They cover every psm, model and preparation, each with and without
the repairs below.

**Two text-only repairs were tried and do not help on their own.**

- `--reflow` moves a line that is only a price onto the first line of its
  dish. It changes Keton agreement by at most 1 point on the text layers and
  on Tesseract. On Surya it trades groups: +5 points on Hebrew pictures,
  -17 on English.
- `--reflow --join` also joins a description's wrapped lines. It attaches
  far more descriptions: pypdfium2 goes from 44% to 79% of descriptions and
  from 184 to 45 junk lines. But it swallows dish names, headings and
  numbers into descriptions wherever a price is not on the name's line.
  Recovered dishes fall from 97% to 79% and agreement from 78% to 66%. On
  plain Tesseract and Surya it moves agreement by a few points either way.
  On the `-rows` text it costs 21 points.

Text alone does not carry enough layout to repair the structure. The
`-rows` reader, which uses Tesseract's word boxes, is the one change that
raised psm 3's agreement in every group (fast: +6 points on Hebrew PDF
pages, +7 on Hebrew pictures, +14 on English).

## The PDF text-layer finding

| | Pages | With a text layer |
|---|---|---|
| Owner's sushi PDF (InDesign, A5, bilingual) | 6 | 6 |
| 5 Hebrew restaurant or hotel PDFs (InDesign 4, Word 1) | 18 | 16 (the 2 without are the first and last page of one menu, each one image) |
| 3 English PDFs (InDesign, Word through Ghostscript, a merged PDF) | 14 | 14 |
| **Total** | **38** | **36** |

The text layer itself is close to perfect: names were recovered 98% of the
time, and exact names were limited by layout, not letters. Its problems:

- **Reading order differs by library.** pypdf and pypdfium2 give Hebrew in
  logical order, column by column. Each puts a dish's price on its own line
  after the description. pdfplumber gives Hebrew in visual order: 74 of its
  lines on the 6 Hebrew pages read correctly only when reversed. It also
  reads across columns. pypdfium2 reverses the word order of English inside
  bilingual Hebrew lines.
- **Producer quirks.** A Word export drops spaces between some words and
  puts punctuation at the wrong end of lines. One hotel PDF mirrors
  parentheses in English. One InDesign table glues name, description and
  price with no separator. The owner's grid PDF gives most sections as a
  run of English names, then a run of Hebrew names, then (in some) a run
  of prices, so nothing ties a price or a translation to its dish.
- **PyMuPDF** was not tried: it is AGPL-3.0.

So **a PDF that has a text layer needs no OCR at all**. The open question
is the same as for photos: how to turn that text into dishes.

## Failure modes, with numbers

1. **Prices away from their dishes.**
   - Tesseract psm 3 reads a column of prices as a block of its own, after
     the dishes. The parser then reads each dish name, standing alone
     between blank lines, as a heading, and each description as a dish. On
     the English ranch page plain psm 3 recovers 6 of 14 dishes, and the
     `-rows` reader 14.
   - The text layers and Surya put each price on a line after the
     description.
   - Either way the parser loses the "priced line starts a dish" signal.
   - Joining prices back by row (`-rows`) is worth +6 points of agreement
     on Hebrew PDF pages, +7 on Hebrew pictures and +14 on English.
2. **Wrapped Hebrew descriptions.**
   - Hebrew has no lower case, so the parser attaches a Hebrew description
     only in a "priced paste": at least 3 priced lines, and at least half as
     many priced lines as unpriced ones. Two- or three-line descriptions
     break that ratio, and every line becomes a dish.
   - "Description cut off as a dish" is the largest kind of junk on Hebrew
     PDF pages for every reader but pdfplumber: 128 of pypdfium2's 167
     junk lines there.
   - Descriptions attached: 39% at best on Hebrew PDF text layers, and 6 to
     45% on Hebrew pictures.
3. **Keton classifies the junk.** Of the lines that are not dishes, Keton
   gives a verdict to 96% or more for every reader: headings, description
   fragments, opening hours, prices with words. It does not filter them
   out. The app would show them as dishes.
4. **Losing descriptions costs about 19 points by itself.** Names alone get
   81% agreement over all 325 dishes.
5. **Small images.**
   - Over the five Hebrew pictures, Tesseract on the images as given
     recovers 36% of the dishes, against 66% when every picture is scaled
     up (up to 3x, towards a short side of 2400 px).
   - The owner's PNG is 586 px wide. Surya on it as given writes real
     Hebrew words that are mostly not on the page ("באר בקר" for "בשר
     בקר"). It recovers 3 of 36 dishes, against 28 of 36 after a 3x
     upscale.
   - A wrong transcription that looks right is worse than a visibly broken
     one.
6. **Digits dropped from prices.** Tesseract read one Hebrew page's prices
   with their first digit missing ("5 ₪" for "65 ₪"): 24 of the 30 prices
   it read with `tessdata_fast`, 30 of 31 with `tessdata_best`. A scan menu
   carries no prices, so Keton is not affected. But a lost or broken price
   is what stops the parser from seeing a dish.
7. **Headings missed.** Tesseract (fast, psm 3, scaled up) found 4 of the
   7 category headings on the dairy page, where they are white on grey
   bands, and 2 of 9 on the owner's PNG. Surya found 7 and 6.
8. **Page segmentation.**
   - psm 6 (one block) and psm 4 (one column) read two columns across, line
     by line. Their exact names fall to 2 to 17% per group, against 20 to
     36% for psm 3.
   - psm 11 (sparse text) splits every phrase into its own line: 4.2 junk
     lines per dish on Hebrew pictures.
   - psm 3 (automatic layout) is the best base.
9. **Grids and interleaved columns.** On the owner's grid page the text
   layer recovers 30 of 31 names, but Keton agrees on only 18, against 30
   for the names alone (see "The owner's two samples"). On the real
   restaurant photo from Commons, Surya interleaves the two columns and
   recovers 10 of 24 dishes, against 24 for Tesseract.
10. **Bidi marks and line ends.** Tesseract starts many Hebrew lines with U+200F, and
    pypdfium2 and Tesseract use CRLF line ends on Windows. Both must be
    cleaned before parsing: `clean_ocr` and `unix_lines` in the tools.
11. **Phone-quality degradation hurts Tesseract on dense pages.** On the
    Hebrew dairy page (31 dishes, two columns), Tesseract fast psm 3
    recovers 27 dishes from the clean render and 17 from its synthetic
    photo (`-rows`: 30 and 22). Surya scaled up recovers 31 from both. On
    the two sparser pages (13 and 14 dishes) the photo cost Tesseract at
    most 1 dish and Surya 3 (on the Hebrew grill page). Plain psm 3 on the
    English page even rose, from 6 to 12.
12. **Surya on a GPU is not deterministic.** The same page read twice gave
    different text.

## Engines that were not measured

These are documentation only, read on 2026-12-02 and 2026-12-03, and **not
measured**:

| Engine | Where it runs | Hebrew? | Source |
|---|---|---|---|
| Google ML Kit text recognition v2 | Android, iOS, on device | **No**: Latin, Chinese, Devanagari, Japanese and Korean scripts only | https://developers.google.com/ml-kit/vision/text-recognition/v2/languages |
| Apple Live Text | iOS, on device | **No**: not in Live Text's language list (Arabic neither) | https://www.apple.com/ios/feature-availability/ (Live Text section) |
| Apple Vision `VNRecognizeTextRequest` | iOS, on device | Not checked: the list is read at run time (`supportedRecognitionLanguages()`), and no device was available | - |
| Windows OCR (`Windows.Media.Ocr`) | Windows only, not phones | Not checked: only the en-US and en-GB recognisers are installed here, and adding a language needs admin | https://learn.microsoft.com/en-us/windows/powertoys/text-extractor |
| EasyOCR | server | **No**: 80+ languages, Hebrew not among them | https://www.jaided.ai/easyocr/ |
| PaddleOCR PP-OCRv5 multilingual | server | **No**: 106 languages, Hebrew not among them | https://www.paddleocr.ai/latest/en/version3.x/algorithm/PP-OCRv5/PP-OCRv5_multi_languages.html |
| docTR | server | No pretrained Hebrew recogniser (a Hebrew vocabulary exists for training) | https://mindee.github.io/doctr/modules/datasets.html |
| Kraken | Linux, macOS | Its Hebrew models are for manuscripts | https://kraken.re/main/index.html |

**Surya's own benchmark** scores Hebrew 76.8%, against 90.3% for English
and 45.4% for Arabic (`static/docs/multilingual.md` in
https://huggingface.co/datalab-to/surya-ocr-2.5-gguf).

**Surya's weights licence** ("AI Pubs Open RAIL-M, modified") forbids use by
anyone whose organisation had more than $5M gross revenue in the prior year,
or has raised more than $5M, except for personal use or research. It also
forbids use by anyone offering a product or service that competes with
Datalab's. The `surya-ocr` code is Apache-2.0. The clauses are quoted in
`docs/SURYA_LICENCE.md` (#563).

**No on-device engine with documented Hebrew support was found for Android
or iOS** other than Tesseract itself (through a third-party binding, not
measured).

## Recommendation

**Not good enough for Hebrew photos yet; good enough for Hebrew PDFs once
the structuring step exists.**

- **PDFs.** Read the text layer with pypdfium2. Its letters are right and it
  costs nothing. What it lacks is a structurer. With today's paste parser
  Keton agrees on 79% of Hebrew PDF dishes, close to the 85% names-only
  bound, but it also shows about one non-dish per dish.
- **Photos.** The best free CPU reader is Tesseract `tessdata_fast` heb+eng,
  psm 3, scaled up, read through its word boxes. It gives 54% agreement on
  Hebrew pictures against 78% for names-only text, and on a dense page it
  lost a third of the dishes to phone-quality degradation. Surya does not
  change that picture (58%). It would cost a GPU host and a licence review.

What is needed before photos are good enough:

1. **A menu structurer that reads layout, not plain text.** It should take
   Tesseract's word boxes (TSV/hOCR) or the PDF's character boxes and fonts
   (pypdfium2 gives both) and output dishes. Its job is to:
   - join each price to its dish;
   - tell a dish name from its description by font size, weight and line
     gaps;
   - join wrapped lines;
   - keep columns apart.

   The `-rows` reader is the smallest piece of this, and it already gives
   +8 points overall. The paste parser was built for typed pastes and should
   stay as it is.
2. **A not-a-dish filter for OCR lines.** Keton gives a verdict to 96% or
   more of the junk. Either train `notADish` on OCR fragments (headings, description
   pieces, footers) or filter before Keton.
3. **Scale small images up before reading.** This is +30 points of
   recovered Hebrew picture dishes for Tesseract and +23 for Surya.
4. **More real photographs.** This sample has two real phone photos and one
   owner image. The synthetic photos suggest phone quality costs Tesseract
   a third of a dense page. That needs real photos of printed Hebrew menus
   to confirm.

## The owner's two samples

**The PNG** (586 x 837, 36 dishes, 18 with a description, 9 headings).
Keton agrees on 31 of 36 for the names alone.

| Reader | Recovered | Exact names | Keton agrees | Non-dishes shown |
|---|---|---|---|---|
| Tesseract fast psm 3, scaled up | 15 | 0 | 11 | 40 |
| same, `-rows` | 17 | 2 | 12 | 37 |
| Tesseract fast psm 11, scaled up | 24 | 16 | 15 | 98 |
| Surya, as given | 3 | 0 | 2 | 148 |
| Surya, scaled up 3x | 28 | 0 | 21 | 50 |

No reader attached any of the 18 descriptions. Surya scaled up is the best
reader of this image, but none of its 28 recovered names is exactly right.

**The PDF** (6 pages, all with a text layer; page 2 scored: 31 dishes in a
bilingual grid, 9 with a description). Keton agrees on 30 of 31 for the
names alone.

| Reader | Recovered | Exact names | Keton agrees | Non-dishes shown |
|---|---|---|---|---|
| Text layer, pypdfium2 | 30 | 25 | 18 | 43 |
| Text layer, pypdf | 31 | 22 | 17 | 40 |
| Tesseract fast psm 3, scaled up (300 DPI render) | 20 | 0 | 9 | 15 |
| Tesseract fast psm 11, scaled up | 30 | 30 | 16 | 59 |
| Surya | 29 | 29 | 10 | 54 |

The letters are right, and the structure is what fails. The text layer
gives most sections' English names, Hebrew names and prices as separate
runs, so nothing ties a price or a translation to its dish, and the
section descriptions never attach.

## What #506 and #507 should build

**Server, not on device.** Neither ML Kit nor Apple Live Text documents
Hebrew. A phone would need its own Tesseract binding plus the
structurer in Dart, twice the code for the same engine. The backend already
receives scan pages (`/v1/scan`, D15) and already runs Keton.

1. **#506, the reader, in `/v1/scan`:**
   - Accept the pages as today.
   - For a PDF, use pypdfium2's text layer on each page that has one (more
     than about 50 characters). Render the rest at 300 DPI.
   - For each image page, run Tesseract (`-l heb+eng --psm 3`, scaled up
     like `prepared(..., "up")`) and read its TSV.
   - Structure the words into dishes. This is the new code, and the hard
     part.
   - Keep `Dish.page` (D22).
   - The pages stay in memory, as today.
2. **#507, the classifier half:** classify the structured dishes with Keton
   under `scan`. This part is already shaped by #546. With #506 as above,
   #507 is the last step of the same request, and one of the two issues can
   close.
3. **Deployment:**
   - Add `apt-get install tesseract-ocr tesseract-ocr-heb` to the container
     image. In Debian's pool (5.5.4-1) the .deb downloads are
     `tesseract-ocr` 434 KB, `libtesseract5` 1.4 MB, `libleptonica6` 1.0
     MB, `tesseract-ocr-heb` 424 KB, and `tesseract-ocr-eng` 1.5 MB and
     `tesseract-ocr-osd` 2.9 MB, which `tesseract-ocr` depends on.
   - `tesseract-ocr` 5.5.4-1 also depends on cairo, pango, harfbuzz, ICU,
     curl and libarchive. On a slim Python base image these come in too.
     The installed total was not measured: there is no Docker here.
   - Debian's `tesseract-ocr-heb` 4.1.0-2 ships exactly `tessdata_fast`'s
     `heb.traineddata` (same SHA-256).
   - Add **pypdfium2** to `backend/pyproject.toml`: 8.4 MB, Apache-2.0 and
     BSD-3-Clause, and it renders pages too. It was not added by this issue.
   - Call Tesseract through `subprocess`, as the tool does. No Python
     binding is needed.
   - Budget about 2.5 s of one core per image page with `tessdata_fast`, and
     about twice that with `tessdata_best`, which is not better here.
   - Tesseract's memory use was not measured.
4. **Gemini (D15) was not measured**: this research made no model calls.
   #506 keeps it as a consented fallback, and #507 records the owner's
   decision to build nothing new on it. Nothing here changes either.

## Install footprint on this machine

| What | Size |
|---|---|
| Tesseract 5.4.0.20240606 (UB-Mannheim Windows build) | 239 MB as installed, including training tools; the executable and its DLLs 160 MB |
| `tessdata_fast` | `heb` 961,404 B; `eng` 4,113,088 B |
| `tessdata_best` | `heb` 3,704,077 B; `eng` 15,400,601 B |
| `osd` | 10.5 MB (not needed) |
| pypdfium2 | 8.4 MB installed (the PDFium binary 7.9 MB) |
| pypdf | 4.1 MB |
| pdfplumber and pdfminer.six | 10 MB |
| Surya client venv (`surya-ocr` 0.24.0 and its 33 dependencies) | 60 MB |
| llama.cpp b12931 | CPU build 65 MB; CUDA 12.4 build with its runtime 1.38 GB |
| Surya GGUF weights | Q8_0 628,680,096 B and projector 207,345,920 B (the fp16 GGUF is 1,180,178,976 B) |

On Windows, Surya's own server starter fails (`os.WNOHANG`), so
`llama-server` was started by hand. The CUDA 13.5 build failed on this
driver (610.88) with an unsupported-toolchain error; the CUDA 12.4 build
ran. The first GPU request took 160 s while kernels compiled; later pages
took 6 to 64 s. On the CPU build (8 threads, idle) each page spent about
90 s on the image, then wrote about 10 tokens a second: 1,162 tokens for a
13-dish page, 3,840 for the owner's PNG. Everything sits under the git-ignored `ml/eval_505/`.

## Reproduce

The engines are not backend dependencies. Create a scratch venv with
`pypdf pdfplumber pypdfium2 pillow`, then:

```
# 1. text from every reader (add --readers surya,surya-up with a surya-ocr venv)
python backend/tools/ocr_read.py --units ml/eval_505/units.json \
    --out ml/eval_505/out/text --tesseract <tesseract.exe> \
    --tessdata fast=<tessdata_fast> --tessdata best=<tessdata_best>
# 2. score it (backend venv; Keton bundle)
cd backend
uv run python tools/ocr_eval.py --truth ../ml/eval_505/truth \
    --texts ../ml/eval_505/out/text --bundle bundle/keton-0.4 \
    --out ../ml/eval_505/out/scores.json [--reflow] [--join]
```

Neither tool is imported by the server, and CI runs only their pure-helper
tests (`backend/tests/test_ocr_eval.py`, synthetic text).

## Limits

- **Small sample.** 14 units: 2 real photographs, 1 owner image and 3
  synthetic photos. Real phone photos of printed Hebrew menus are the gap.
- **Unreviewed truth.** The transcriptions were made by Claude and checked
  against the PDFs' text layers. No person reviewed them.
- **Agreement, not accuracy.** Keton agreement measures agreement with
  Keton's own verdict on the clean text. It is not accuracy against the
  project's labels (#535).
- **Timing conditions.** Speeds come from one machine, single-threaded,
  idle. Rows marked "contended run" came from 8 runs in parallel, and
  Surya's GPU times from the scoring run. Linux and
  container behaviour, memory use and Tesseract on a phone were not
  measured.
- **Duplicate checks.** The matcher's "merged" count is not reported: it
  over-counts when one truth name contains another.

## `tessdata_best` inside the served reader (#571)

Measured on 2026-12-07 and 2026-12-08 on the same Windows 11 desktop (Intel
Core i7-10700, 8 cores and 16 threads, 64 GB), with Tesseract 5.4.0. The
machine was shared with eleven other test runs for the whole measurement:
its sampled CPU load was between 14% and 100%, and mostly above 70%.

**The question.** The photo bake-off (2026-12-03 and 2026-12-04,
`ml/eval_photos/REPORT.md` on the measuring machine) scored the research
reader with `tessdata_best` and the row repair at 46% Keton agreement on
the owner's 23 photos, against 41% for the served reader with
`tessdata_fast`. That comparison changed the
models and the reader around them together. This one changes only the
models: the served reader (`app/reading/`, `PageReader`, then
`structure.py`), as `/v1/scan` runs it, with `TESSDATA_DIR` pointing at one
model set and then the other.

| Model set (`heb` + `eng`) | Owner's 23 photos, 547 dishes: Keton agreement | #505's 14 units, 325 dishes: Keton agreement | #505's 6 pictures, 137 dishes | Seconds per page, one core: owner's photos | Seconds per page: #505, all 14 units / the 6 pictures | Junk lines (shown): owner's photos | Junk lines (shown): #505 |
|---|---|---|---|---|---|---|---|
| `tessdata_fast` (5 MB) | 226 = **41.3%** | 228 = **70.2%** | 70 = 51.1% | **2.9** | 2.3 / 5.3 | 267 (261) | 100 (99) |
| `tessdata_best` (19 MB) | 238 = **43.5%** | 231 = **71.1%** | 73 = 53.3% | **5.3** | 4.3 / 9.9 | 297 (289) | 95 (95) |
| best minus fast | **+2.2 points** (12 dishes) | **+0.9 points** (3 dishes) | +2.2 points | 1.8 times | 1.8 / 1.9 times | +30 (+28) | -5 (-4) |

The `tessdata_fast` row reproduces the bake-off's served reader exactly
(226 of 547 and 228 of 325), so the reader has not changed since. Each of
the 37 units was read five times with each model set and gave the same
dishes every time. The eight PDF pages of #505 are read from their text
layer and never reach Tesseract: both sets score 158 of 188 on them.
`backend/tools/ocr_eval.py --served`, run once more for each model set on
each set of pages, gives the same agreement counts (226, 238, 228 and 231)
and the same junk counts as the bake-off's scorer.

Other counts, fast then best:

| | Owner's photos | #505 |
|---|---|---|
| Dishes recovered | 52.7% / 53.0% | 81.2% / 80.0% |
| Names exact | 28.2% / 27.8% | 61.8% / 61.8% |
| Descriptions attached | 52 / 53 of 241 | 188 / 184 of 236 |
| Green dishes that lost their green | 22 / 14 | 10 / 6 |
| Red dishes read as green | 5 / 5 | 2 / 3 |
| The owner's 6 phone photos (121 dishes): agreement | 19 / 21 | - |
| The owner's 6 phone photos: junk lines shown | 40 / 66 | - |
| The owner's 17 digital images (426 dishes): agreement | 207 / 217 | - |
| The owner's 17 digital images: junk lines shown | 221 / 223 | - |

**The rule (#571) and the default.** The rule was: if `tessdata_best` is at
least 2 points better on the owner's photos and not worse on #505, it
becomes the documented default. On the photos as given it was met by one
dish (+2.2 points, 12 dishes where 11 were needed; +0.9 on #505). At
1280 px, the size the app shrinks a photograph to, it was not met (+1.5).
So **`tessdata_fast` stays the documented default** and `tessdata_best` is
documented as an option in `backend/README.md` and `backend/.env.example`,
with these numbers, its cost and the advice on the timeout. The choice is
put to the owner. No code changes either way: the switch is `TESSDATA_DIR`.

*(Superseded on 2026-12-16. The owner decided "Surya stays off; the photo
reader is Tesseract best only" (`docs/SURYA_HOSTING.md`), so `tessdata_best`
is the default: with `TESSDATA_DIR` empty the server reads the pair from
`backend/tessdata_best` (`/srv/tessdata_best` in the image), pinned by
sha256 in `backend/app/reading/tessdata.py`, fetched by
`backend/tools/fetch_tessdata.py` and added to the image by
`backend/Dockerfile`, which keeps Debian's `tessdata_fast` files out. The
pinned files are the ones measured here. `architecture.md` D36 records it.
The numbers below are unchanged.)*

**How far this sample separates the two: not far.**

- The rule needed 11 dishes of 547 and got 12.
- 106 dishes change sides between the two sets: 47 agree only with fast, 59
  only with best. The 12 is what is left after they cancel.
- By photo, best is better on 9, worse on 8 and level on 6.
- Resampling the 23 photos (20,000 draws) puts the difference between -2.1
  and +6.7 points (95%). 54% of the draws reach +2, and 83% are above 0.
- Leaving one photo out moves the difference between +1.1 and +3.1 points.
  Without any one of the eight photos on which best gains two dishes or
  more, the rule is not met.
- Eight of the 23 photos have a long side above 1280 px, the size the app
  shrinks a photograph to when it is over its byte target. With every
  photo shrunk to 1280 px first (`--long-edge 1280`: in grey, with no JPEG
  re-encoding), fast scores 227 and best 235: +1.5 points, under the rule's
  2, with an interval of -2.1 to +5.1.
- On #505 the interval is -1.2 to +3.3 points: 3 units better, 1 worse, 10
  level.
- The one steady signal is green dishes: best keeps more of them green on
  the owner's photos (14 lost against 22; 15 against 23 at 1280 px) and on
  #505 (6 against 10).
- Going by this spread (about 2.2 points of standard error from 23
  photos), roughly 100 photos would be needed to tell a 2-point gain from
  none.

So `tessdata_best` is probably a little better and is not shown to be, at
about twice the time. The default does not move on that; a measurement on
more photos may move it later at no cost but an environment variable.

**Seconds per page.** One page at a time, `OMP_THREAD_LIMIT=1`, the whole
read: decoding, scaling up, Tesseract, the structurer. Rendering the eight
PDF text pages takes 0.03 to 0.15 s each and is in the #505 figure.

- The figures in the table are the mean, over the pages, of each page's
  fastest of five reads. The two sets were read in turn, page by page, so a
  loaded moment slowed both.
- The spread is wide because of the load. The five per-run means on the
  owner's photos were 3.2 to 9.5 s for fast (median 5.6) and 5.9 to 15.4 s
  for best (median 11.6); on #505's six pictures 5.4 to 9.1 s and 9.9 to
  18.9 s.
- A second measurement ran Tesseract at high priority, three reads a page,
  at 69% to 100% load. It gave 3.9 s (fast) and 7.9 s (best) on the owner's
  photos and 7.3 s and 13.3 s on #505's six pictures: slower for both, since
  every core's second thread was busy. Tesseract's CPU time equalled its
  wall-clock time there.
- The ratio of best to fast is steadier than either figure: 1.8 in the
  first measurement, 1.8 to 2.0 in the second, and 1.1 to 3.3 from page to
  page.
- The fast figure agrees with the bake-off's 2.8 s on a quieter machine, so
  the minimum is close to an idle core's time. No idle measurement of best
  inside the served reader exists.
- The bake-off's "1.5 times" set the research reader with best (4.0 s)
  against the served reader with fast (2.8 s). The research reader with
  fast took 1.8 s. Inside one reader best costs 1.8 to 2 times fast.

**The page timeout (`OCR_PAGE_TIMEOUT_SECONDS`, 30 s).** Measured with the
timeout lifted to 300 s, so that no slow page was cut off. These are
Tesseract's own seconds, which is what the timeout bounds, over both
measurements (232 Tesseract reads a set):

| | fast | best |
|---|---|---|
| Slowest page, its fastest read (owner's photos / #505) | 7.7 s / 6.6 s | 15.4 s / 19.1 s |
| Slowest read of any page, any run | 36.7 s | 48.5 s |
| Page reads over 30 s, of 232 on this loaded machine | 1 | 7 (on 3 pages) |
| Page reads between 20 and 30 s | 1 | 17 |

On a quiet desktop core the 30 s holds for both sets: 1.5 times to spare
with best, 3.9 times with fast. It did not hold on this machine while it
was loaded: 3% of the reads with best would have been cut off, and a page
cut off loses every dish on it. The slowest page is #505's small dense
picture, which the reader scales up three times. A host with slower or
shared cores should raise the timeout to 60 s when it uses `tessdata_best`,
or stay with `tessdata_fast`. Six average photos take about 32 s with best
on a quiet desktop core, inside the app's 120 s wait for a scan; six dense
pages on a core half as fast would not fit.

**Not measured.** An idle machine; Linux or a container; a hosted core;
memory use; more than one page at once; any photo beyond these 23 and the
six pictures of #505. The transcriptions are unreviewed, as above, and
agreement is with Keton's verdict on the clean text, not with labels.

**Reproduce** (the photos, transcriptions and outputs stay in the
git-ignored `ml/eval_photos/` on the measuring machine; the scripts are in
`ml/eval_photos/work/issue_571/`):

```
cd backend
# read each unit with both sets, five times
uv run python ../ml/eval_photos/work/issue_571/read_sets.py \
    --units ../ml/eval_photos/units_photos.json --truth ../ml/eval_photos/truth \
    --out <out>/photos --tesseract <tesseract.exe> \
    --set fast=<tessdata_fast> --set best=<tessdata_best> --runs 5
# score (the bake-off's scorer over ocr_eval.py), then compare dish by dish
uv run python ../ml/eval_photos/harness/score.py --truth ../ml/eval_photos/truth \
    --outputs <out>/photos --bundle bundle/keton-0.4 --report <scores.json>
uv run python ../ml/eval_photos/work/issue_571/compare.py \
    --truth ../ml/eval_photos/truth --outputs <out>/photos \
    --bundle bundle/keton-0.4 --harness ../ml/eval_photos/harness \
    --a served-fast --b served-best --timing <out>/photos/timing_all.json
# the second timing: wall-clock and CPU seconds, Tesseract at high priority
uv run python ../ml/eval_photos/work/issue_571/time_sets.py --high-priority \
    --units ../ml/eval_photos/units_photos.json --truth ../ml/eval_photos/truth \
    --tesseract <tesseract.exe> --set fast=<tessdata_fast> \
    --set best=<tessdata_best> --runs 3 --report <timing.json>
# or one set at a time with the backend's own tool
uv run python tools/ocr_eval.py --served --units ../ml/eval_505/units.json \
    --truth ../ml/eval_505/truth --bundle bundle/keton-0.4 \
    --tesseract <tesseract.exe> --tessdata <tessdata_best>
```

## The photo pipeline's pieces (#569, #570, #561)

Measured on 2026-12-07 and 08 on the same desktop, with the bake-off's scorer
and Keton 0.4 (`docs/OCR_PHOTO_BAKEOFF.md` explains the columns). Each cell
is recovered / exact names / descriptions attached / junk lines / **Keton
agreement**, in percent but for junk, which is a count; the phone and #505
English columns are Keton agreement only.

| Reader | Owner photos | Phone | #505 | #505 English |
|---|---|---|---|---|
| Surya 2.5 scaled up, blocks structured by position (#569) | 79 / 57 / 69 / 123 / **69** | 44 | 83 / 68 / 73 / 55 / **72** | 59 |
| Surya 2.5 scaled up, re-run, paste parser | 78 / 31 / 40 / 419 / **64** | 47 | 89 / 47 / 13 / 426 / **65** | 70 |

Structuring Surya's blocks by position, not the paste parser, is what the
served pipeline does (`app/reading/surya_structure.py`,
`app/services/surya_improver.py`): 5 points more on the owner's photos and
7 on #505, with about a quarter of the junk lines.

The food-word lexicon (#570, `SCAN_WORD_FIX`, off by default), on the served
Tesseract reader, Keton agreement:

| Served reader | #505 | Owner photos |
|---|---|---|
| As served | 70.2% | 41.3% |
| With the word fix | 70.8% | 42.6% |

**The pipeline joined, one real run (#561, 2026-12-08).** With
`SCAN_PHOTO_READER=surya`, the real Keton 0.4 bundle, Tesseract `tessdata_fast`
and a local llama-server serving Surya on the GPU, two public #505 photo
units were posted to `/v1/scan` one at a time. Counts and timings only:

| Unit | First answer | Dishes (with a description) | Surya's page read | Improved answer | Improved dishes | Kept |
|---|---|---|---|---|---|---|
| Hebrew restaurant photo (web) | 6.0 s | 27 (25) | 12.3 s, 7 blocks | 19.8 s | 14 | first reading |
| English ranch page, phone-shot (synthetic) | 4.3 s | 21 (15) | 6.3 s, 2 blocks | 13.4 s | 13 | first reading |

On these two pages Tesseract's first reading had more dishes with a
description, so the replace rule kept it; both improved menus were classified
by Keton from the background job. The owner's photographs, where the bake-off
measured Surya's gain, are not public and were not posted. No free host has
been measured (#562).
