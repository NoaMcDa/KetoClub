"""The pages of one scan, each read the cheapest way that works (#506, D33).

* A **PDF** page whose text layer holds words is read from it: no pixels,
  no OCR, and the fonts tell names from descriptions.
* A PDF page without one (a scanned PDF) is rendered at 300 dpi and read by
  Tesseract, at most :attr:`PageReader.max_ocr_pages` such pages a request.
* A **JPEG or PNG** is wrapped as a one-page PDF (:mod:`app.reading.images`),
  rendered in grey with a small picture scaled up (#505), and read by
  Tesseract; a **WebP** or a picture that cannot be wrapped goes to
  Tesseract as it is.

With no Tesseract configured, a page that needs one is counted in
:attr:`Reading.needs_ocr` and not read. Rendering holds the PDFium lock;
Tesseract runs outside it, up to :attr:`PageReader.ocr_workers` pages at once.

Synchronous: the scan service runs :meth:`PageReader.read` in a worker
thread. Never raises for a page it cannot read: a damaged page, a crash or a
timeout adds nothing and is counted in :attr:`Reading.unreadable`.
"""

import logging
import subprocess
from collections.abc import Sequence
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from typing import Final

from app.reading import images, pdf
from app.reading.lexicon_fix import fix_words
from app.reading.tesseract import Runner, Tesseract, read_words
from app.reading.words import PageWords, Word

logger = logging.getLogger("ketoclub.reading")

MAX_PDF_PAGES: Final = 30
"""The most pages of one PDF whose text layer is read."""

MAX_OCR_PAGES: Final = 6
"""The most pages of one request read by Tesseract."""


@dataclass(frozen=True, slots=True)
class Reading:
    """What the reader found in one request's pages.

    ``pages`` holds one :class:`PageWords` per page read (a PDF of several
    pages gives several, all numbered with its scan page). ``needs_ocr``
    counts pages left unread because no Tesseract is configured,
    ``unreadable`` the pages nothing could be read from, and ``skipped``
    the PDF pages past the caps.
    """

    pages: tuple[PageWords, ...]
    needs_ocr: int = 0
    unreadable: int = 0
    skipped: int = 0


@dataclass(frozen=True, slots=True)
class _Job:
    """One picture for Tesseract: the scan page it belongs to, its size
    when known (a raw WebP's is read off its words), and how much a
    photograph was scaled up (:attr:`PageWords.scale`)."""

    page: int
    image: bytes
    width: float | None
    height: float | None
    scale: float = 1.0


@dataclass(frozen=True, slots=True)
class PageReader:
    """Reads a scan's pages. ``tesseract`` is ``None`` when no
    ``TESSERACT_CMD`` is configured; ``runner`` runs it (a fake in
    tests). ``word_fix`` (``SCAN_WORD_FIX``, #570) replaces each misread
    Hebrew word Tesseract gives with the food word it most likely was
    (:mod:`app.reading.lexicon_fix`), keeping its box; a PDF's text layer
    is never touched."""

    tesseract: Tesseract | None
    max_pdf_pages: int = MAX_PDF_PAGES
    max_ocr_pages: int = MAX_OCR_PAGES
    ocr_workers: int = 1
    runner: Runner = subprocess.run
    word_fix: bool = False

    def read(self, pages: Sequence[bytes]) -> Reading:
        """``pages`` (each a JPEG, PNG, WebP or PDF's bytes, in the
        request's order) read; see the module docstring."""
        read: list[PageWords] = []
        jobs: list[_Job] = []
        needs_ocr = unreadable = skipped = 0
        for number, data in enumerate(pages, start=1):
            kind = images.sniff(data)
            if kind == "pdf":
                outcome = self._pdf(number, data, len(jobs))
                read += outcome.pages
                jobs += outcome.jobs
                needs_ocr += outcome.needs_ocr
                unreadable += outcome.unreadable
                skipped += outcome.skipped
            elif self.tesseract is None:
                needs_ocr += 1
            elif len(jobs) >= self.max_ocr_pages:
                skipped += 1
            else:
                jobs.append(_picture_job(number, data))
        results = self._run(jobs)
        for job, words in zip(jobs, results, strict=True):
            if words is None:
                unreadable += 1
                continue
            if self.word_fix:
                words = fix_words(words)
            # A picture sent as it is is measured by its words; with no word
            # it is 0 x 0, not measured (#614: never judged small for it).
            width = job.width or max((word.x1 for word in words), default=0.0)
            height = job.height or max((word.y1 for word in words), default=0.0)
            read.append(
                PageWords(job.page, width, height, tuple(words), False, job.scale)
            )
        read.sort(key=lambda page: page.page)
        logger.info(
            "read pages=%d words=%d ocr=%d needsOcr=%d unreadable=%d skipped=%d",
            len(pages),
            sum(len(page.words) for page in read),
            len(jobs),
            needs_ocr,
            unreadable,
            skipped,
        )
        return Reading(tuple(read), needs_ocr, unreadable, skipped)

    def _pdf(self, number: int, data: bytes, queued: int) -> "_PdfOutcome":
        outcome = _PdfOutcome()
        with pdf.open_pdf(data) as document:
            if document is None:
                outcome.unreadable += 1
                return outcome
            count = pdf.page_count(document)
            outcome.skipped += max(count - self.max_pdf_pages, 0)
            for index in range(min(count, self.max_pdf_pages)):
                try:
                    text = pdf.text_page(document, index)
                except Exception:  # A page PDFium cannot parse adds nothing.
                    outcome.unreadable += 1
                    continue
                if text.usable:
                    outcome.pages.append(
                        PageWords(number, text.width, text.height, text.words, True)
                    )
                elif self.tesseract is None:
                    outcome.needs_ocr += 1
                elif queued + len(outcome.jobs) >= self.max_ocr_pages:
                    outcome.skipped += 1
                else:
                    scale = pdf.ocr_scale(text.width, text.height)
                    grey = pdf.render_grey(document, index, scale)
                    if grey is None:
                        outcome.unreadable += 1
                        continue
                    outcome.jobs.append(
                        _Job(number, grey.pgm, float(grey.width), float(grey.height))
                    )
        return outcome

    def _run(self, jobs: Sequence[_Job]) -> list[list[Word] | None]:
        tesseract = self.tesseract
        if not jobs or tesseract is None:
            return [None for _ in jobs]

        def run(job: _Job) -> list[Word] | None:
            return read_words(job.image, tesseract, runner=self.runner)

        if self.ocr_workers <= 1 or len(jobs) == 1:
            return [run(job) for job in jobs]
        with ThreadPoolExecutor(max_workers=self.ocr_workers) as pool:
            return list(pool.map(run, jobs))


@dataclass
class _PdfOutcome:
    """What one PDF gave: pages read from its text layer, pages queued for
    Tesseract, and the counts :class:`Reading` reports."""

    pages: list[PageWords] = field(default_factory=list)
    jobs: list[_Job] = field(default_factory=list)
    needs_ocr: int = 0
    unreadable: int = 0
    skipped: int = 0


def _picture_job(number: int, data: bytes) -> _Job:
    """A photograph as Tesseract's job: decoded in grey through PDFium, one
    pixel to a point, then scaled up (Lanczos) when it is small; its own
    bytes when it cannot be wrapped."""
    wrapped = images.image_pdf(data)
    if wrapped is not None:
        with pdf.open_pdf(wrapped.pdf) as document:
            pixels = (
                None
                if document is None
                else pdf.render_pixels(document, 0, 1.0, exact=True)
            )
        if pixels is not None:
            grey = pdf.grey_image(images.lanczos_scale(pixels, wrapped.scale))
            scale = grey.width / pixels.shape[1] if pixels.shape[1] else 1.0
            return _Job(number, grey.pgm, float(grey.width), float(grey.height), scale)
    return _Job(number, data, None, None)
