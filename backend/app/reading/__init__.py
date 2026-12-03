"""Reading photographed and PDF menu pages with no language model (#506, D33).

A page becomes positioned words, and positioned words become dishes:

* :mod:`app.reading.words`: the word a reader gives (its text, box, size and
  weight) and the page that holds them. Pure.
* :mod:`app.reading.structure`: the structurer, positioned words to a scan
  ``Menu`` (lines, columns, prices, names, descriptions, headings, each dish
  with its page). Pure.
* :mod:`app.reading.pdf`: a PDF's own text layer through pypdfium2, and the
  rendering of a page or a photograph to the greyscale image Tesseract reads.
* :mod:`app.reading.images`: a photograph's header (size, orientation) and
  the one-page PDF that lets PDFium decode and scale it. Pure.
* :mod:`app.reading.tesseract`: Tesseract 5 through its command line, its TSV
  read back as words.
* :mod:`app.reading.reader`: the pages of one request, each read the
  cheapest way that works.

Nothing here makes a network request, and no page is written to disk.
"""
