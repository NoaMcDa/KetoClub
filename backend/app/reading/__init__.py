"""Reading photographed and PDF menu pages on this server (#506, D33).

A page becomes positioned words, and positioned words become dishes:

* :mod:`app.reading.words`: the word a reader gives (its text, box, size and
  weight) and the page that holds them. Pure.
* :mod:`app.reading.structure`: the structurer, positioned words to a scan
  ``Menu`` (lines, columns, prices, names, descriptions, headings, each dish
  with its page). Pure.
* :mod:`app.reading.pdf`: a PDF's own text layer through pypdfium2, and the
  rendering of a page or a photograph to the greyscale image Tesseract reads.
* :mod:`app.reading.pdf_process` and :mod:`app.reading.pdf_worker`: the
  process a request's files are opened in, and its two sides (#760).
* :mod:`app.reading.budget` and :mod:`app.reading.process`: how long a read
  may go on, and running a page's process so that it can be ended.
* :mod:`app.reading.images`: a photograph's header (size, orientation) and
  the one-page PDF that lets PDFium decode and scale it. Pure.
* :mod:`app.reading.tesseract`: Tesseract 5 through its command line, its TSV
  read back as words.
* :mod:`app.reading.tessdata`: the ``tessdata_best`` models Tesseract reads
  with by default (#571), pinned by sha256, and the folder they live in.
* :mod:`app.reading.reader`: the pages of one request, each read the
  cheapest way that works.
* :mod:`app.reading.lexicon_fix`: a misread Hebrew word replaced by the food
  word it most likely was (``SCAN_WORD_FIX``, #570). Pure but for reading
  its lexicon file once.

Nothing here makes a network request, and no page is written to disk.
"""
