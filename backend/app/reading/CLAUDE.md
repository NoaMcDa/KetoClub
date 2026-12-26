# Reading photos and PDFs (`backend/app/reading/`)

A PDF page is read from its text, and a picture with Tesseract. No model outside
the server is asked (D33), unless `FACTS_ENGINE` says `photos`, which is off (D107). `structure.py` then turns the words and their positions
into a menu, which is judged like pasted text.

- PDFium is not safe with threads: every call to it holds `PDFIUM_LOCK` (`pdf.py`).
  A file from outside is opened in a process of its own, with a limit on time and
  memory (`pdf_process.py`, #760).
- No test needs a real menu or Tesseract. `structure.py` is pure and is tested on
  invented word boxes (`tests/reading_support.py`). The one test that runs Tesseract
  is skipped unless `TESSERACT_CMD` is set.
- Tesseract reads with the `tessdata_best` models, pinned by checksum in
  `tessdata.py`. `tools/fetch_tessdata.py` downloads them (#571).
- A server with no Tesseract answers a photo with 503 `notConfigured`, and still
  reads a PDF that has text.
- The limits on pages and bytes are the app's too. `tests/test_scan_limits.py` fails
  when the two sides differ (D35).
- Score a change with `tools/ocr_eval.py --served` on the measured pages in
  `ml/eval_505/`, which are never committed, and report every page. Tuning for one
  page has broken others before.
- On a photograph a name whose price was lost is known by how the page sets its other
  names (`rhythm.py`), and a page that may miss a dish is named in `doubtfulPages`
  (D106). A scrap of a price is never turned into a price.
- The log carries counts only, never a word of a menu. A test checks it.
- `readable.py` says which photos were too small or hold no writing, so the app can
  ask for them again (#565). There is no second photo reader on
  the server (D68).
- `turned.py` turns a page that Tesseract read on its side or upside down, and
  `no_menu.py` says when the pages are a text that is no menu (D111). A page read well
  is read once, and a real menu is never refused in doubt: keep both so.
- With `photos` on, Tesseract still reads every page first. Only a page that
  `struggled.py` names may go to the model, and `copied.py` checks the copy against
  Tesseract's words. A dish that was not found stays and is marked `unsure`: never drop
  one. A PDF is never sent.
