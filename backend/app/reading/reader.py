"""The pages of one scan, each read the cheapest way that works (#506, D33).

* A **PDF** page whose text layer holds words is read from it: no pixels,
  no OCR, and the fonts tell names from descriptions.
* A PDF page without one (a scanned PDF) is rendered at 300 dpi and read by
  Tesseract, at most :attr:`PageReader.max_ocr_pages` such pages a request.
* A **JPEG or PNG** is wrapped as a one-page PDF (:mod:`app.reading.images`),
  rendered in grey with a small picture scaled up (#505), and read by
  Tesseract; a **WebP** or a picture that cannot be wrapped goes to
  Tesseract as it is.

A photograph that Tesseract read on its side or upside down is turned and read
again, and one whose few words are nonsense counts as holding none (#931,
:mod:`app.reading.turned`). A page read well the first time is read once.

With no Tesseract configured, a page that needs one is counted in
:attr:`Reading.needs_ocr` and not read. Tesseract reads up to
:attr:`PageReader.ocr_workers` pages at once, and a page is drawn only when
its turn comes, so one read never holds more pictures than that.

**What a request may cost** (#760, #764). Its files are opened in a process
of their own (:mod:`app.reading.pdf_process`), a PDF page and a whole
request hold at most so many characters (:data:`MAX_PAGE_CHARS`,
:data:`MAX_CHARS`), and the read stops when its
:class:`~app.reading.budget.ReadBudget` is spent: what was read by then is
the answer, and the pages left are counted in :attr:`Reading.timed_out`.

Synchronous: the scan service runs :meth:`PageReader.read` in a worker
thread. Never raises for a page it cannot read: a damaged page, a crash or a
timeout adds nothing and is counted in :attr:`Reading.unreadable`.
"""

import logging
from collections.abc import Iterator, Sequence
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field, replace
from functools import partial
from itertools import batched
from typing import Final

from app.reading import images, pdf, pdf_process, process, turned
from app.reading.budget import ReadBudget
from app.reading.readable import nothing_to_read
from app.reading.tesseract import Runner, Tesseract, read_words
from app.reading.words import PageWords, Word

logger = logging.getLogger("ketoclub.reading")

MAX_PDF_PAGES: Final = 30
"""The most pages of one PDF whose text layer is read."""

MAX_OCR_PAGES: Final = 6
"""The most pages of one request read by Tesseract."""

MAX_PAGE_CHARS: Final = 30_000
"""The most characters one PDF page's text layer may hold (#760); a page
with more is unreadable. A dense menu page holds a few thousand."""

MAX_CHARS: Final = 150_000
"""The most characters read from the text layers of one request; the pages
past it are skipped. Thirty dense pages hold about 90,000."""


@dataclass(frozen=True, slots=True)
class Reading:
    """What the reader found in one request's pages.

    ``pages`` holds one :class:`PageWords` per page read (a PDF of several
    pages gives several, all numbered with its scan page). ``needs_ocr``
    counts pages left unread because no Tesseract is configured,
    ``unreadable`` the pages nothing could be read from, ``skipped`` the
    pages past the caps, and ``timed_out`` those left when the read's time
    was up (a PDF whose pages were never counted is one).
    """

    pages: tuple[PageWords, ...]
    needs_ocr: int = 0
    unreadable: int = 0
    skipped: int = 0
    timed_out: int = 0


@dataclass(frozen=True, slots=True)
class _Drawing:
    """A page to draw for Tesseract: the scan page it belongs to and the
    file it is in, with its place in it (from 0) and the scale to draw it
    at when that is a PDF."""

    page: int
    data: bytes
    index: int | None = None
    scale: float = 1.0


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
    tests; ``None``: :func:`app.reading.process.run`)."""

    tesseract: Tesseract | None
    max_pdf_pages: int = MAX_PDF_PAGES
    max_ocr_pages: int = MAX_OCR_PAGES
    max_page_chars: int = MAX_PAGE_CHARS
    max_chars: int = MAX_CHARS
    ocr_workers: int = 1
    runner: Runner | None = None

    def read(self, pages: Sequence[bytes], budget: ReadBudget | None = None) -> Reading:
        """``pages`` (each a JPEG, PNG, WebP or PDF's bytes, in the
        request's order) read until ``budget`` is spent; see the module
        docstring."""
        budget = budget or ReadBudget()
        found = _Found()
        drawings = self._text_layers(pages, budget, found)
        jobs = self._jobs(drawings, budget, found)
        for batch in batched(jobs, max(1, self.ocr_workers)):
            self._read_jobs(batch, budget, found)
        found.read.sort(key=lambda page: page.page)
        logger.info(
            "read pages=%d words=%d ocr=%d needsOcr=%d unreadable=%d skipped=%d "
            "timedOut=%d",
            len(pages),
            sum(len(page.words) for page in found.read),
            found.drawn,
            found.needs_ocr,
            found.unreadable,
            found.skipped,
            found.timed_out,
        )
        return Reading(
            tuple(found.read),
            found.needs_ocr,
            found.unreadable,
            found.skipped,
            found.timed_out,
        )

    def _text_layers(
        self, pages: Sequence[bytes], budget: ReadBudget, found: "_Found"
    ) -> list[_Drawing]:
        """Every PDF text layer worth reading added to ``found``; the pages
        that need Tesseract, in order."""
        drawings: list[_Drawing] = []
        chars = 0
        for number, data in enumerate(pages, start=1):
            if images.sniff(data) != "pdf":
                drawings.append(_Drawing(number, data))
                continue
            if budget.spent():
                found.timed_out += 1
                continue
            text = pdf_process.pdf_text(
                data,
                budget,
                max_pages=self.max_pdf_pages,
                max_page_chars=self.max_page_chars,
                max_chars=self.max_chars - chars,
            )
            chars += text.chars
            found.unreadable += text.unreadable
            found.skipped += text.skipped
            found.timed_out += text.timed_out
            for layer in text.pages:
                if layer.words is None:
                    scale = pdf.ocr_scale(layer.width, layer.height)
                    drawings.append(_Drawing(number, data, layer.index, scale))
                else:
                    found.read.append(
                        PageWords(number, layer.width, layer.height, layer.words, True)
                    )
        return drawings

    def _jobs(
        self, drawings: Sequence[_Drawing], budget: ReadBudget, found: "_Found"
    ) -> Iterator[_Job]:
        """Each of ``drawings`` drawn when it is asked for, at most
        :attr:`max_ocr_pages` of them."""
        for drawing in drawings:
            if self.tesseract is None:
                found.needs_ocr += 1
            elif found.drawn >= self.max_ocr_pages:
                found.skipped += 1
            elif budget.spent():
                found.timed_out += 1
            elif (job := _drawn(drawing, budget)) is not None:
                found.drawn += 1
                yield job
            elif budget.spent():
                found.timed_out += 1
            else:
                found.unreadable += 1

    def _read_jobs(
        self, jobs: Sequence[_Job], budget: ReadBudget, found: "_Found"
    ) -> None:
        """``jobs`` read by Tesseract, at once, into ``found``."""
        if len(jobs) == 1:
            results = [self._page(jobs[0], budget)]
        else:
            with ThreadPoolExecutor(max_workers=len(jobs)) as pool:
                results = list(pool.map(lambda job: self._page(job, budget), jobs))
        for page in results:
            if page is not None:
                found.read.append(page)
            elif budget.spent():
                found.timed_out += 1
            else:
                found.unreadable += 1

    def _page(self, job: _Job, budget: ReadBudget) -> PageWords | None:
        """``job``'s page, read the way up it is; ``None`` when Tesseract gave
        nothing."""
        words = self._ocr(job.image, budget)
        if words is None:
            return None
        read: tuple[int, list[Word]] | None = (0, words)
        if turns := turned.turns_to_try(words):
            read = (
                _raw_turned(job, words)
                if job.width is None  # Its pixels are not ours to turn.
                else self._reread(job, words, turns, budget)
            )
        if read is None:
            return None
        page = _upright(job, words, *read)
        return replace(page, words=()) if nothing_to_read(page) else page

    def _reread(
        self, job: _Job, words: list[Word], turns: tuple[int, ...], budget: ReadBudget
    ) -> tuple[int, list[Word]] | None:
        """The turn, of 0 and ``turns``, on which Tesseract was sure of the most
        words, and those words; ``words`` are the ones it read with none. ``None``
        when the page lies on its side and could not be read again."""
        sideways = turned.lies_sideways(words)
        best = None if sideways else (0, words)
        for turn in turns:
            if budget.spent():
                break
            again = self._ocr(turned.turned_picture(job.image, turn), budget)
            if again is None:
                continue
            if best is None or turned.sure_words(again) > turned.sure_words(best[1]):
                best = (turn, again)
            if not turned.read_poorly(again):
                break
        if best is None and job.width and not turned.read_poorly(words):
            return 1, turned.stood_up(words, job.width)  # No time to read it again.
        return best

    def _ocr(self, image: bytes, budget: ReadBudget) -> list[Word] | None:
        assert self.tesseract is not None
        left = budget.at_most(self.tesseract.timeout_seconds)
        return read_words(
            image,
            replace(self.tesseract, timeout_seconds=left),
            runner=self.runner or partial(process.run, spent=budget.spent),
        )


def _raw_turned(job: _Job, words: list[Word]) -> tuple[int, list[Word]]:
    """What is left of ``words`` when Tesseract read them on its side or poorly,
    in a picture whose pixels nothing here can turn: a page on its side that it
    read well is stood up, and what is not to be believed is no word at all, so
    that the app asks for the page again."""
    size = images.picture_size(job.image)
    if turned.lies_sideways(words):
        if size is None or turned.read_poorly(words):
            return 0, []
        return 1, turned.stood_up(words, size[0])
    if turned.not_to_be_believed(words):
        return 0, []
    return 0, words


def _upright(job: _Job, words: list[Word], turn: int, upright: list[Word]) -> PageWords:
    """The page of ``job``, first read as ``words``, from the ``upright`` ones it
    gave after ``turn`` quarters."""
    width, height = job.width, job.height
    if turn % 2:
        width, height = height, width
    # A picture sent as it is is measured by its words; with no word
    # it is 0 x 0, not measured (#614: never judged small for it).
    seen = upright or words
    return PageWords(
        job.page,
        width or max((word.x1 for word in seen), default=0.0),
        height or max((word.y1 for word in seen), default=0.0),
        tuple(upright),
        False,
        job.scale,
        turn,
    )


@dataclass
class _Found:
    """What a read has found so far, and the counts :class:`Reading`
    reports; ``drawn`` counts the pages given to Tesseract."""

    read: list[PageWords] = field(default_factory=list)
    drawn: int = 0
    needs_ocr: int = 0
    unreadable: int = 0
    skipped: int = 0
    timed_out: int = 0


def _drawn(drawing: _Drawing, budget: ReadBudget) -> _Job | None:
    """``drawing`` as Tesseract's job: a PDF page drawn, or a photograph
    decoded in grey and scaled up, its own bytes when it is no picture
    PDFium can carry and not too large (#807); ``None`` when nothing is to
    be read from it."""
    if drawing.index is not None:
        picture = pdf_process.pdf_page(
            drawing.data, budget, drawing.index, drawing.scale
        )
        if picture is None:
            return None
    else:
        try:
            picture = pdf_process.photo(drawing.data, budget)
        except pdf_process.Unreadable:
            return None
        if picture is None:
            if images.too_large_to_hand_over(drawing.data):
                return None
            return _Job(drawing.page, drawing.data, None, None)
    return _Job(drawing.page, picture.pgm, picture.width, picture.height, picture.scale)
