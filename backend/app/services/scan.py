"""Server-side menu scanning: photographed or PDF pages of one menu, read
with no tokens and classified (D15, D22, D25, D33; #506).

:func:`scan` is the path ``POST /v1/scan`` takes; :func:`read_menu` is its
first half, which a website's PDF menu (``POST /v1/website-menu``) takes too
before it is classified under its own ref. Since D33 the pages are read on
this server:

1. :class:`app.reading.reader.PageReader` reads each page the cheapest way
   that works: a PDF's text layer (pypdfium2), else Tesseract on the page's
   pixels. At most ``SCAN_MAX_CONCURRENT_READS`` scans are read at once, in
   a worker thread, and at most ``SCAN_MAX_WAITING`` wait for their turn
   (:class:`ScanSlots`); see "One scan's time" below.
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
was read and none held writing (a blank page, a photo of the food, a page
too blurred). A text that is no menu, such as a notice (#931, D111,
:mod:`app.reading.no_menu`), is 422 ``noDishesFound`` with ``notAMenu``. A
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
(:func:`page_marks`). Of the other pages it names those that show a sign that
a dish is missing (:func:`app.reading.structure.doubtful_pages`, D106).

**One scan's time** (#764). A scan has ``SCAN_DEADLINE_SECONDS`` from when
it starts to wait until it is read. It waits for the reader at most
``SCAN_MAX_WAIT_SECONDS`` of them: past that, or when ``SCAN_MAX_WAITING``
scans wait already, it is 503 ``busy`` (the app reads it as the server
being unavailable, and the user may try again). A read still going at the
deadline is stopped: the pages read by then are the answer, the others are
in ``unread_pages``, and with no dish read it is 504 ``timeout``. A scan
whose client has gone gives up its place, or its read, within about a
second.

**A photograph Tesseract struggled with may be copied by a paid model**
(D107), only while ``FACTS_ENGINE`` says so. It is off, and then nothing above
changes and no photograph leaves this server. :mod:`app.services.photo_copy`
says how it works. The model has what is left of the scan's time after the
reading, and Tesseract's reading is the answer wherever it gives none. The
reader is free for the next scan meanwhile; the scan keeps its place in line,
because its pages are still in memory. A website's PDF never takes that path.

Pages are dropped: nothing here stores or logs them, nor any word read from
them; the read is logged as counts only.
"""

import asyncio
import logging
import time
from collections import Counter
from collections.abc import AsyncIterator, Awaitable, Callable, Mapping, Sequence
from contextlib import asynccontextmanager
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import TYPE_CHECKING, Final, Literal

from fastapi import Request

from app.errors import BackendError
from app.keto.models import AnalysisOptionsSnapshot, Menu, MenuAnalysed
from app.reading.budget import ReadBudget
from app.reading.copied import CopiedPage, merged
from app.reading.no_menu import is_no_menu
from app.reading.readable import (
    Readability,
    page_readability,
    small_and_blank,
    too_small_pages,
)
from app.reading.reader import PageReader, Reading
from app.reading.structure import ReadDish, doubtful_pages, read_dishes, to_menu
from app.reading.struggled import struggled
from app.reading.words import PageWords, letter_counts, other_letter_count
from app.services.classify import (
    ClassifyContext,
    UnsupportedLanguage,
    classify,
    dart_now,
)

if TYPE_CHECKING:
    from app.services.keton_classify import KetonTail
    from app.services.photo_copy import PhotoCopier

logger = logging.getLogger("ketoclub.scan")


@dataclass(frozen=True, slots=True)
class Scanned:
    """The menu read from the pages, its analysis, where the analysis came
    from (the route's ``X-KetoClub-Cache``), and the scan pages (1-based) to
    take again. ``tail`` is the classification's second pass, when it left
    dishes past ``KETON_MAX_DISHES`` to the rule engine (D38)."""

    menu: Menu
    analysis: MenuAnalysed
    cache: Literal["hit", "miss", "bypass"]
    too_small_pages: tuple[int, ...] = ()
    unread_pages: tuple[int, ...] = ()
    doubtful_pages: tuple[int, ...] = ()
    tail: "KetonTail | None" = None


SCAN_MAX_PAGES: Final = 6
"""The most pages of one scan. With :data:`SCAN_MAX_PAGE_BYTES`, in base64, a
request is about 24 MiB, under the 32 MiB Cloud Run carries (D35). The app
keeps to the same two numbers (``lib/utils/constants.dart``, pinned by
``tests/test_scan_limits.py``)."""

SCAN_MAX_PAGE_BYTES: Final = 3 * 1024 * 1024
"""The largest page, decoded."""

SCAN_MAX_CONCURRENT_READS: Final = 1
"""Scans read at once across the server: a photographed page keeps one core
busy for five to twenty seconds (#571)."""

SCAN_MAX_WAITING: Final = 2
"""Scans that may wait for their turn; one more is 503 ``busy`` (#769). A
waiting scan holds its decoded pages, at most 18 MiB."""

SCAN_MAX_WAIT_SECONDS: Final = 30.0
"""The longest a scan waits for its turn (#764)."""

SCAN_DEADLINE_SECONDS: Final = 75.0
"""One scan's time, its wait included (#764): the app waits 120 s, and Keton
may need 40 of them."""

GONE_POLL_SECONDS: Final = 0.5
"""How often a waiting or running scan asks whether its client is there."""

ROOM_SECONDS: Final = 1.5
"""How long a scan that finds the line full waits for a place: long enough
that scans whose clients have just gone (a person trying again) have left
it."""

ROOM_POLL_SECONDS: Final = 0.1
"""How often that scan looks for its place."""


class ClientGone(BackendError):
    """The client closed the connection before its scan was read (#764): 499
    ``clientGone``, which nobody receives; it is what the request log
    shows."""

    def __init__(self) -> None:
        super().__init__(499, "clientGone")


class ScanSlots:
    """The reader's places: ``reads`` scans read at once
    (``SCAN_MAX_CONCURRENT_READS``) and ``waiting`` more in line
    (``SCAN_MAX_WAITING``), so that the pages held in memory are bounded
    (#769). Belongs to one event loop."""

    def __init__(self, reads: int, waiting: int) -> None:
        self._reads = asyncio.Semaphore(reads)
        self._places = reads + waiting
        self._taken = 0

    @asynccontextmanager
    async def taken(
        self, *, seconds: float, gone: Callable[[], Awaitable[bool]]
    ) -> AsyncIterator[Callable[[], None]]:
        """A turn at the reader, for as long as the block runs or until it
        calls what it is given; its place is kept to the end. Raises 503
        ``busy`` when there is no place in line, or no turn within
        ``seconds``, and :class:`ClientGone` as soon as ``gone()`` is
        true."""
        until = time.monotonic() + min(seconds, ROOM_SECONDS)
        while self._taken >= self._places:
            if time.monotonic() >= until:
                raise busy()
            await asyncio.sleep(ROOM_POLL_SECONDS)
        self._taken += 1
        try:
            await self._turn(seconds, gone)
            reading = True

            def done_reading() -> None:
                nonlocal reading
                if reading:
                    reading = False
                    self._reads.release()

            try:
                yield done_reading
            finally:
                done_reading()
        finally:
            self._taken -= 1

    async def _turn(self, seconds: float, gone: Callable[[], Awaitable[bool]]) -> None:
        until = time.monotonic() + seconds
        # One waiter for the whole wait, so that it keeps its place in line.
        turn = asyncio.ensure_future(self._reads.acquire())
        try:
            while True:
                left = until - time.monotonic()
                await asyncio.wait(
                    {turn}, timeout=max(0.0, min(left, GONE_POLL_SECONDS))
                )
                if turn.done():
                    return
                if await gone():
                    raise ClientGone
                if left <= 0:
                    raise busy()
        except BaseException:
            if turn.done():
                self._reads.release()  # Its turn came just as it gave up.
            else:
                turn.cancel()
            raise


def busy() -> BackendError:
    """503 ``busy``: too many scans wait for the reader."""
    logger.info("scan outcome=busy")
    return BackendError(503, "busy")


async def _never_gone() -> bool:
    return False


@dataclass(frozen=True, slots=True)
class ScanReader:
    """The server's page reader, its places, and one scan's time (see the
    module docstring). ``gone`` says whether the scan's client has closed
    the connection."""

    reader: PageReader
    slots: ScanSlots
    max_wait_seconds: float
    deadline_seconds: float
    gone: Callable[[], Awaitable[bool]] = _never_gone

    @classmethod
    def of(cls, request: Request) -> "ScanReader":
        """The app's reader and places, for ``request``."""
        state = request.app.state
        return cls(
            reader=state.page_reader,
            slots=state.scan_slots,
            max_wait_seconds=SCAN_MAX_WAIT_SECONDS,
            deadline_seconds=SCAN_DEADLINE_SECONDS,
            gone=request.is_disconnected,
        )

    async def read(
        self,
        pages: Sequence[bytes],
        *,
        fetched_at: str,
        photos: "PhotoCopier | None" = None,
    ) -> "MenuRead":
        """``pages`` read and structured in a worker thread, in turn and in
        time. The turn is given back only once the thread has ended. Then
        ``photos``, when given, has a model copy the pages Tesseract
        struggled with."""
        budget = ReadBudget(time.monotonic() + self.deadline_seconds)

        def read() -> tuple[Reading, list[ReadDish], bool]:
            reading = self.reader.read(pages, budget)
            return reading, read_dishes(reading.pages), is_no_menu(reading.pages)

        wait = min(self.max_wait_seconds, self.deadline_seconds)
        async with self.slots.taken(seconds=wait, gone=self.gone) as done_reading:
            work = asyncio.ensure_future(asyncio.to_thread(read))
            reading, dishes, no_menu = await self._until_gone(work, budget.stop)
            done_reading()
            copies: dict[int, CopiedPage] = {}
            hard = {} if no_menu else _hard_pages(pages, reading, dishes)
            if photos is not None and hard:
                turns = {page.page: page.turned for page in reading.pages}
                copying = asyncio.ensure_future(_copies(photos, hard, turns, budget))
                copies = await self._until_gone(copying, copying.cancel)
        if not copies:
            return MenuRead(reading, to_menu(dishes, now=fetched_at), no_menu=no_menu)
        found = await asyncio.to_thread(merged, reading.pages, dishes, copies)
        logger.info(
            "scan photos copied=%d used=%d doubtful=%d",
            len(copies),
            len(found.copied),
            len(found.doubtful),
        )
        return MenuRead(
            reading,
            to_menu(found.dishes, now=fetched_at),
            copied=found.copied,
            doubtful=found.doubtful,
        )

    async def _until_gone[T](
        self, work: asyncio.Future[T], stop: Callable[[], object]
    ) -> T:
        """What ``work`` gives. When the client has gone, or the request is
        cancelled, ``stop`` is called, ``work`` waited for, and its result
        dropped."""
        left = False
        try:
            while not work.done():
                await asyncio.wait({work}, timeout=GONE_POLL_SECONDS)
                if not left and not work.done() and await self.gone():
                    left = True
                    stop()
        except asyncio.CancelledError:
            stop()
            await asyncio.wait({work})
            raise
        if left:
            raise ClientGone
        return work.result()


@dataclass(frozen=True, slots=True)
class MenuRead:
    """What a scan's pages gave: the server's own reading, the menu, if any,
    the pages whose dishes a model copied (D107), those of them on which a
    dish may be missing or wrong, and whether the pages are a text that is no menu
    (D111)."""

    reading: Reading
    menu: Menu | None
    copied: frozenset[int] = frozenset()
    doubtful: frozenset[int] = frozenset()
    no_menu: bool = False


def _hard_pages(
    pages: Sequence[bytes], reading: Reading, dishes: Sequence[ReadDish]
) -> dict[int, bytes]:
    """The pages Tesseract struggled with (:mod:`app.reading.struggled`), by
    number: the only ones a model may be asked about. A page that lay on its side
    is judged as it was read once it was turned (D111)."""
    read = {page.page: page for page in reading.pages}
    found = Counter(dish.page for dish in dishes)
    return {
        number: page
        for number, page in enumerate(pages, start=1)
        if struggled(read.get(number), found[number])
    }


async def _copies(
    photos: "PhotoCopier",
    pages: Mapping[int, bytes],
    turns: Mapping[int, int],
    budget: ReadBudget,
) -> dict[int, CopiedPage]:
    """The model's copies of ``pages``; none when that fails, because
    Tesseract has read them."""
    try:
        return await photos.copy(pages, budget, turns)
    except Exception as error:  # noqa: BLE001 - a scan never fails for it
        logger.warning("scan photos failed error=%s", type(error).__name__)
        return {}


async def read_menu(
    pages: Sequence[bytes], scan_reader: ScanReader, *, now: datetime
) -> Menu:
    """The scan ``Menu`` ``pages`` show (each a JPEG, PNG, WebP or PDF's
    bytes, in order), stamped ``now``. Raises 503 ``notConfigured`` when
    nothing was read because no Tesseract is configured, and 422
    ``noDishesFound`` when no dish was read, or ``otherLanguage`` when the
    pages are written in another script (:func:`in_other_script`); and what
    a full or slow reader answers ("One scan's time")."""
    menu, _ = await _read_menu(pages, scan_reader, now=now, explain=False)
    return menu


async def _read_menu(
    pages: Sequence[bytes],
    scan_reader: ScanReader,
    *,
    now: datetime,
    explain: bool,
    photos: "PhotoCopier | None" = None,
) -> tuple[Menu, MenuRead]:
    """:func:`read_menu`, and the :class:`MenuRead` the menu came from (how
    well each page could be read, #565). With
    ``explain``, a reading with no dish raises :func:`no_dish_error`'s
    answer rather than a bare ``noDishesFound``."""
    if not pages:
        raise BackendError(422, "noDishesFound")
    read = await scan_reader.read(pages, fetched_at=dart_now(now), photos=photos)
    reading, menu = read.reading, read.menu
    if explain and read.no_menu:
        menu = None
    if menu is None:
        if reading.needs_ocr:
            error = BackendError(503, "notConfigured")
        elif reading.timed_out:
            error = BackendError(504, "timeout")
        elif in_other_script(reading.pages):
            error = UnsupportedLanguage("other")
        elif explain:
            error = no_dish_error(reading, len(pages), no_menu=read.no_menu)
        else:
            error = BackendError(422, "noDishesFound")
        _log_read(pages, reading, dishes=0, outcome=error.reason)
        raise error
    dishes = sum(len(category.dishes) for category in menu.categories)
    _log_read(pages, reading, dishes=dishes, outcome="menu")
    return menu, read


def _log_read(
    pages: Sequence[bytes], reading: Reading, *, dishes: int, outcome: str
) -> None:
    """One line of counts for a scan read: never a word or a page."""
    logger.info(
        "scan pages=%d read=%d needsOcr=%d unreadable=%d skipped=%d "
        "timedOut=%d dishes=%d outcome=%s",
        len(pages),
        len(reading.pages),
        reading.needs_ocr,
        reading.unreadable,
        reading.skipped,
        reading.timed_out,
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


def no_dish_error(
    reading: Reading, count: int, *, no_menu: bool = False
) -> BackendError:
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
    * 422 ``noDishesFound`` with ``notAMenu`` when what was read is a text and
      ``no_menu``, and no page was left out: a page nobody read may be the menu.
      An app that does not know the field says that no dish was found.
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
    complete = not (unread or reading.unreadable or reading.skipped)
    return BackendError(422, "noDishesFound", not_a_menu=no_menu and complete)


async def scan(
    pages: Sequence[bytes],
    options: AnalysisOptionsSnapshot,
    context: ClassifyContext,
    scan_reader: ScanReader,
    *,
    photos: "PhotoCopier | None" = None,
    now: datetime | None = None,
) -> Scanned:
    """``pages`` (their decoded bytes, not the request's base64, #769)
    read (:func:`read_menu`) and classified under ``options`` (see the
    module docstring). ``photos`` is given only when a model may copy the
    photographs (D107). The caller bounds the pages
    (``SCAN_MAX_PAGES``, ``SCAN_MAX_PAGE_BYTES``)."""
    moment = now or datetime.now(UTC)
    menu, read = await _read_menu(
        pages, scan_reader, now=moment, explain=True, photos=photos
    )
    result = await classify(menu, options, context, now=moment)
    if result is None:  # pragma: no cover - a read menu always has a dish
        raise BackendError(422, "noDishesFound")
    # On a page whose dishes a model copied, Tesseract's own gaps say nothing.
    small, unread = (
        tuple(page for page in marked if page not in read.copied)
        for marked in page_marks(read.reading.pages, len(pages))
    )
    doubtful = read.doubtful | {
        page
        for page in await asyncio.to_thread(doubtful_pages, read.reading.pages)
        if page not in read.copied
    }
    return Scanned(
        menu=menu,
        analysis=result.analysis,
        cache=result.cache,
        too_small_pages=small,
        unread_pages=unread,
        doubtful_pages=tuple(sorted(doubtful - set(small))),
        tail=result.tail,
    )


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
