"""Server-side menu scanning: photographed or PDF pages of one menu, read
with no tokens and classified (D15, D22, D25, D33; #506).

:func:`scan` is the path ``POST /v1/scan`` takes; :func:`read_menu` is its
first half, which a website's PDF menu (``POST /v1/website-menu``) takes too
before it is classified under its own ref. Since D33 the pages are read on
this server:

1. :class:`app.reading.reader.PageReader` reads each page the cheapest way
   that works: a PDF's text layer (pypdfium2), else Tesseract on the page's
   pixels. At most ``SCAN_MAX_CONCURRENT_READS`` scans are read at once, in
   a worker thread.
2. :func:`app.reading.structure.structure` turns the words into a ``Menu``:
   headings as categories, each dish with its ``page`` (D22), addressed
   ``scan/<fingerprint hex>`` (D18, D23), price 0.0.
3. :func:`app.services.classify.classify` analyses it as it analyses a
   pasted menu: the analysis cache, Keton, then the rule engine (D31). The
   rule engine can answer a scan now (D33 amends D15): the reader gives it
   text.

No page is 422 ``noDishesFound``. Pages that needed Tesseract when none is
configured, and nothing else read, are 503 ``notConfigured`` (the app says
reading photographs is not available yet, #557); pages read with no dish in
them are 422 ``noDishesFound``. :func:`scan` says more where the reading
shows why (#588, :func:`no_dish_error`): 422 ``tooSmall`` when a page
was too small to read, naming the pages, and 422 ``noText`` when every page
was read and none held writing (a blank page, a photo of the food). A
website's PDF (:func:`read_menu`) keeps ``noDishesFound``.
A menu read in a language no engine answers yet is :func:`classify`'s 422
``unsupportedLanguage`` (D40). Pages that gave no dish because their
words are in another script (a Russian or Arabic PDF: the structurer reads
only Hebrew and Latin words) are 422 ``otherLanguage`` (#632, R5 T5), on
this route and a website's PDF alike (:func:`in_other_script`).

The answer also names the pages whose photograph was too small to read
well (:func:`app.reading.readable.too_small_pages`, #565): their fast
reading stands, and the app asks for them to be taken again. Among them
are the photographs too small to give any word at all (#614,
:func:`app.reading.readable.small_and_blank`): a lone 260 px photo of a
menu is told it is too small, not that it holds no writing. It names too
the other pages nothing was read from (:func:`unread_pages`): Tesseract
failed, timed out or found no word on a big enough picture, the picture
could not be decoded, none is configured, or the page was past the OCR
cap. A page in ``unread_pages`` is never also in ``too_small_pages``
(:func:`page_marks`).

Pages are dropped: nothing here stores or logs them, nor any word read from
them; the read is logged as counts only.
"""

import asyncio
import logging
from collections.abc import Sequence
from dataclasses import dataclass, field
from datetime import UTC, datetime
from typing import TYPE_CHECKING, Literal

from fastapi import Request

from app.errors import BackendError
from app.keto.models import AnalysisOptionsSnapshot, Menu, MenuAnalysed
from app.reading.readable import (
    Readability,
    page_readability,
    small_and_blank,
    too_small_pages,
)
from app.reading.reader import PageReader, Reading
from app.reading.structure import structure
from app.reading.words import PageWords, letter_counts, other_letter_count
from app.schemas import ScanPage
from app.services.classify import (
    ClassifyContext,
    UnsupportedLanguage,
    classify,
    dart_now,
)

if TYPE_CHECKING:
    from app.services.keton_classify import KetonTail

logger = logging.getLogger("ketoclub.scan")


@dataclass(frozen=True, slots=True)
class Scanned:
    """The menu read from the pages, its analysis, where the analysis came
    from (the route's ``X-KetoClub-Cache``), and the scan pages (1-based)
    Tesseract read words from: the pages a background job may read again
    (#567), each with the readability gate's answer (#565), worked out once
    from this reading's words so the job never reads a page twice to know
    whether Surya may have it. ``tail`` is the classification's second pass,
    when it left dishes past ``KETON_MAX_DISHES`` to the rule engine
    (D38)."""

    menu: Menu
    analysis: MenuAnalysed
    cache: Literal["hit", "miss", "bypass"]
    too_small_pages: tuple[int, ...] = ()
    unread_pages: tuple[int, ...] = ()
    ocr_pages: frozenset[int] = frozenset()
    readability: dict[int, Readability] = field(default_factory=dict)
    tail: "KetonTail | None" = None


@dataclass(frozen=True, slots=True)
class ScanReader:
    """The server's page reader and the slots that bound how many scans are
    read at once (``SCAN_MAX_CONCURRENT_READS``)."""

    reader: PageReader
    slots: asyncio.Semaphore

    @classmethod
    def of(cls, request: Request) -> "ScanReader":
        """The app's reader and slots."""
        state = request.app.state
        return cls(reader=state.page_reader, slots=state.scan_slots)


async def read_menu(
    pages: Sequence[bytes], scan_reader: ScanReader, *, now: datetime
) -> Menu:
    """The scan ``Menu`` ``pages`` show (each a JPEG, PNG, WebP or PDF's
    bytes, in order), stamped ``now``. Raises 503 ``notConfigured`` when
    nothing was read because no Tesseract is configured, and 422
    ``noDishesFound`` when no dish was read, or ``otherLanguage`` when the
    pages are written in another script (:func:`in_other_script`)."""
    menu, _ = await _read_menu(pages, scan_reader, now=now, explain=False)
    return menu


async def _read_menu(
    pages: Sequence[bytes],
    scan_reader: ScanReader,
    *,
    now: datetime,
    explain: bool,
) -> tuple[Menu, Reading]:
    """:func:`read_menu`, and the :class:`Reading` the menu was made from
    (the pages Tesseract read, #567; their readability, #565). With
    ``explain``, a reading with no dish raises :func:`no_dish_error`'s
    answer rather than a bare ``noDishesFound``."""
    if not pages:
        raise BackendError(422, "noDishesFound")
    fetched_at = dart_now(now)

    def read() -> tuple[Reading, Menu | None]:
        reading = scan_reader.reader.read(pages)
        return reading, structure(reading.pages, now=fetched_at)

    async with scan_reader.slots:
        reading, menu = await asyncio.to_thread(read)
    if menu is None:
        if reading.needs_ocr:
            error = BackendError(503, "notConfigured")
        elif in_other_script(reading.pages):
            error = UnsupportedLanguage("other")
        elif explain:
            error = no_dish_error(reading, len(pages))
        else:
            error = BackendError(422, "noDishesFound")
        _log_read(pages, reading, dishes=0, outcome=error.reason)
        raise error
    dishes = sum(len(category.dishes) for category in menu.categories)
    _log_read(pages, reading, dishes=dishes, outcome="menu")
    return menu, reading


def _log_read(
    pages: Sequence[bytes], reading: Reading, *, dishes: int, outcome: str
) -> None:
    """One line of counts for a scan read: never a word or a page."""
    logger.info(
        "scan pages=%d read=%d needsOcr=%d unreadable=%d skipped=%d dishes=%d "
        "outcome=%s",
        len(pages),
        len(reading.pages),
        reading.needs_ocr,
        reading.unreadable,
        reading.skipped,
        dishes,
        outcome,
    )


MIN_OTHER_LETTERS = 10
"""Pages are in another script only when they hold at least this many of
its letters: a stray symbol PDFium reads as a letter is not a language."""


def in_other_script(read: Sequence[PageWords]) -> bool:
    """Whether the words of ``read`` are written mostly in a script that is
    neither Hebrew nor Latin (Cyrillic, Arabic): its letters at least
    :data:`MIN_OTHER_LETTERS` and more than the Hebrew and Latin ones
    together (#632, R5 T5). The structurer keeps only Hebrew and Latin
    words, so such pages give no dish, and the app should say the menu is
    not in Hebrew, not blame the photographs."""
    hebrew = latin = other = 0
    for page in read:
        for word in page.words:
            he, la = letter_counts(word.text)
            hebrew += he
            latin += la
            other += other_letter_count(word.text)
    return other >= MIN_OTHER_LETTERS and other > hebrew + latin


def no_dish_error(reading: Reading, count: int) -> BackendError:
    """Why ``count`` scan pages read as ``reading`` gave no dish (#588), when
    no page waited for a Tesseract the server does not have:

    * 422 ``tooSmall`` when some page Tesseract read words from was too
      small to read (:func:`app.reading.readable.too_small_pages`), or a
      photograph under 600 px gave no word at all (#614): the photo should
      be taken again, closer. The body names those pages, and the pages
      nothing was read from, as a 200 answer does (:func:`page_marks`).
    * 422 ``noText`` when every page was read, none failed or was left out,
      and none held writing: no word at all on a picture big enough to
      read, or one on which Tesseract was sure of almost nothing
      (``no_text``).
    * 422 ``noDishesFound`` otherwise: words were read but no dish was
      found in them, or a page could not be read at all.
    """
    small, unread = page_marks(reading.pages, count)
    if small:
        return BackendError(422, "tooSmall", too_small_pages=small, unread_pages=unread)
    blank = all(
        not page.words or page_readability(page) is Readability.NO_TEXT
        for page in reading.pages
    )
    if reading.pages and blank and not reading.unreadable and not reading.skipped:
        return BackendError(422, "noText")
    return BackendError(422, "noDishesFound")


async def scan(
    pages: Sequence[ScanPage],
    options: AnalysisOptionsSnapshot,
    context: ClassifyContext,
    scan_reader: ScanReader,
    *,
    now: datetime | None = None,
) -> Scanned:
    """``pages`` read (:func:`read_menu`) and classified under ``options``
    (see the module docstring). The caller bounds the pages
    (``SCAN_MAX_PAGES``, ``SCAN_MAX_PAGE_BYTES``)."""
    moment = now or datetime.now(UTC)
    menu, reading = await _read_menu(
        [page.content() for page in pages], scan_reader, now=moment, explain=True
    )
    result = await classify(menu, options, context, now=moment)
    if result is None:  # pragma: no cover - a read menu always has a dish
        raise BackendError(422, "noDishesFound")
    small, unread = page_marks(reading.pages, len(pages))
    return Scanned(
        menu=menu,
        analysis=result.analysis,
        cache=result.cache,
        ocr_pages=frozenset(page.page for page in reading.pages if not page.styled),
        readability=ocr_readability(reading.pages),
        too_small_pages=small,
        unread_pages=unread,
        tail=result.tail,
    )


def ocr_readability(read: Sequence[PageWords]) -> dict[int, Readability]:
    """The readability gate's answer (#565) for each scan page Tesseract
    read: ``readable`` only when every page read under that number is (a
    scanned PDF gives several); else ``too_small`` when one of them is,
    else ``no_text``. A page read from a text layer is not listed."""
    answers: dict[int, list[Readability]] = {}
    for page in read:
        if not page.styled:
            answers.setdefault(page.page, []).append(page_readability(page))
    return {
        number: Readability.READABLE
        if all(answer is Readability.READABLE for answer in found)
        else Readability.TOO_SMALL
        if Readability.TOO_SMALL in found
        else Readability.NO_TEXT
        for number, found in answers.items()
    }


def page_marks(
    read: Sequence[PageWords], count: int
) -> tuple[tuple[int, ...], tuple[int, ...]]:
    """The scan pages, from 1 to ``count``, to take again, as ``(too
    small, unread)``, each ascending and disjoint: too small, the pages
    some reading of which was too small to read
    (:func:`app.reading.readable.too_small_pages`) and those nothing was
    read from because the photograph is small
    (:func:`app.reading.readable.small_and_blank`, #614); unread, the other
    pages nothing was read from (:func:`unread_pages`)."""
    nothing_read = unread_pages(read, count)
    small_blank = {
        number
        for number in nothing_read
        if (readings := [page for page in read if page.page == number])
        and all(small_and_blank(page) for page in readings)
    }
    unread = tuple(number for number in nothing_read if number not in small_blank)
    small = {number for number in too_small_pages(read) if number not in nothing_read}
    return tuple(sorted(small | small_blank)), unread


def unread_pages(read: Sequence[PageWords], count: int) -> tuple[int, ...]:
    """The scan pages, from 1 to ``count``, that no word was read from:
    none of ``read`` is numbered with them, or every one that is holds no
    word. A PDF counts as read when any of its pages gave a word."""
    with_words = {page.page for page in read if page.words}
    return tuple(number for number in range(1, count + 1) if number not in with_words)
