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
them are 422 ``noDishesFound``; a menu read in a language no engine answers
yet is :func:`classify`'s 422 ``unsupportedLanguage`` (D40).

The answer also names the pages whose photograph was too small to read
well (:func:`app.reading.readable.too_small_pages`, #565): their fast
reading stands, and the app asks for them to be taken again. It names too
the pages nothing was read from (:func:`unread_pages`): Tesseract failed,
timed out or found no word, the picture could not be decoded, none is
configured, or the page was past the OCR cap. A page in ``unread_pages`` is
never also in ``too_small_pages``.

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
from app.reading.readable import Readability, page_readability, too_small_pages
from app.reading.reader import PageReader, Reading
from app.reading.structure import structure
from app.reading.words import PageWords
from app.schemas import ScanPage
from app.services.classify import ClassifyContext, classify, dart_now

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
    ``noDishesFound`` when no dish was read."""
    menu, _ = await _read_menu(pages, scan_reader, now=now)
    return menu


async def _read_menu(
    pages: Sequence[bytes], scan_reader: ScanReader, *, now: datetime
) -> tuple[Menu, Reading]:
    """:func:`read_menu`, and the :class:`Reading` the menu was made from
    (the pages Tesseract read, #567; their readability, #565)."""
    if not pages:
        raise BackendError(422, "noDishesFound")
    fetched_at = dart_now(now)

    def read() -> tuple[Reading, Menu | None]:
        reading = scan_reader.reader.read(pages)
        return reading, structure(reading.pages, now=fetched_at)

    async with scan_reader.slots:
        reading, menu = await asyncio.to_thread(read)
    dishes = 0 if menu is None else sum(len(c.dishes) for c in menu.categories)
    if menu is None and reading.needs_ocr:
        outcome = "notConfigured"
    elif menu is None:
        outcome = "noDishesFound"
    else:
        outcome = "menu"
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
    if menu is None:
        if reading.needs_ocr:
            raise BackendError(503, "notConfigured")
        raise BackendError(422, "noDishesFound")
    return menu, reading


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
        [page.content() for page in pages], scan_reader, now=moment
    )
    result = await classify(menu, options, context, now=moment)
    if result is None:  # pragma: no cover - a read menu always has a dish
        raise BackendError(422, "noDishesFound")
    unread = unread_pages(reading.pages, len(pages))
    return Scanned(
        menu=menu,
        analysis=result.analysis,
        cache=result.cache,
        ocr_pages=frozenset(page.page for page in reading.pages if not page.styled),
        readability=ocr_readability(reading.pages),
        too_small_pages=tuple(
            page for page in too_small_pages(reading.pages) if page not in unread
        ),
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


def unread_pages(read: Sequence[PageWords], count: int) -> tuple[int, ...]:
    """The scan pages, from 1 to ``count``, that no word was read from:
    none of ``read`` is numbered with them, or every one that is holds no
    word. A PDF counts as read when any of its pages gave a word."""
    with_words = {page.page for page in read if page.words}
    return tuple(number for number in range(1, count + 1) if number not in with_words)
