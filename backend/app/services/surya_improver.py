"""The real :class:`~app.services.scan_improve.PageImprover`: a scan read
again by Surya and classified in the background (#561).

:func:`app.services.scan_improve.configured_improver` builds
:class:`SuryaImprover` when ``SCAN_PHOTO_READER`` is ``surya`` and a Surya
reader exists; with the default (``tesseract``) nothing here is built but
the :class:`BackgroundClassifier`, which then is never called. The
improvement job runs :meth:`SuryaImprover.improve` in a worker thread, one
job at a time per ``SCAN_IMPROVE_WORKERS``:

1. **The gate.** Each page marked ``improve`` (Tesseract read it) is sent
   to Surya only when the readability gate (#565) called it ``readable``.
   The gate's answer comes with the page (``ScanPageInput.readability``),
   worked out from the first reading's words in ``POST /v1/scan``, so no
   page is read twice to decide. A page skipped by the gate is counted in
   the reader's counters (``skipped_too_small``, ``skipped_no_text``). A
   PDF page with no text layer is not a photograph: Surya's reader takes
   JPEG and PNG pictures only, so it keeps its first reading.
2. **Surya** (:meth:`app.reading.surya.SuryaReader.read`, #564), page by
   page; the page comes back already loop-guarded (#566). A page whose
   outcome is ``tesseract`` (Surya failed and Tesseract filled in) or
   ``unread`` counts as not improved.
3. **The word fix** (:func:`app.reading.lexicon_fix.fix_lines`, #570) on
   every line Surya read, when ``SCAN_WORD_FIX`` is on.
4. **Dishes by position** (:func:`app.reading.surya_structure.read_dishes`,
   #569), never the paste parser. The dishes of every page that was not
   improved (a text-layer page, a page the gate refused, a page Surya could
   not read) are the first reading's (``ScanPageInput.first``). All of
   them, in page order, become one scan ``Menu``
   (:func:`app.reading.structure.to_menu`).
5. **Classified** as ``POST /v1/scan`` classifies (the analysis cache,
   Keton, the rule engine), on the app's event loop, by
   :class:`BackgroundClassifier`.

Progress is reported after each page marked ``improve``, and the improver
stops (returns ``None``) at the next page, or while it waits for Keton, once
``progress.stop_requested`` is set. ``None`` too when no page was improved:
the job then keeps the first reading.

**Into Keton from a worker thread.** Keton's slots are an
``asyncio.Semaphore`` of the app's loop, and its bucket is keyed by an
install id the job must never hold (D24). So :class:`BackgroundClassifier`
schedules :func:`app.services.classify.classify` on the loop
(``asyncio.run_coroutine_threadsafe``) with
:meth:`ClassifyContext.background`: no install id, so no bucket is spent,
and a Keton slot is taken only when one is free and no live request waits
(``app.services.keton_classify.slot_when_idle``). A live ``/v1/scan`` or
``/v1/classify`` request is therefore never queued behind a background one.

Nothing here logs a page, a line read, a dish or a job id: counts only.
"""

import asyncio
import logging
from collections.abc import Callable, Coroutine, Sequence
from dataclasses import replace
from typing import TYPE_CHECKING, Any, Final

from app.keto.models import AnalysisOptionsSnapshot, Menu, MenuAnalysed
from app.keto.vocabulary import vocabulary
from app.reading.lexicon_fix import fix_lines
from app.reading.readable import Readability
from app.reading.structure import ReadDish, to_menu
from app.reading.surya import Outcome, SuryaReader
from app.reading.surya_blocks import SuryaPage
from app.reading.surya_structure import read_dishes
from app.services.classify import (
    ClassifyContext,
    UnsupportedLanguage,
    classify,
    dart_now,
)
from app.services.scan_improve import ImprovedScan, ImproveProgress, ScanPageInput

if TYPE_CHECKING:
    from app.services.keton_classify import KetonTail

logger = logging.getLogger("ketoclub.scan_improve")

IMPROVED_OUTCOMES: Final[frozenset[Outcome]] = frozenset({"surya", "truncated"})
"""The reader's outcomes that count as a page read again by Surya. A page cut
off at the token limit keeps what Surya read, as the reader itself does."""

WAIT_POLL_SECONDS: Final = 0.1
"""How often the worker thread, waiting for the classification, looks
whether it was asked to stop."""

_PDF_MAGIC: Final = b"%PDF-"


class BackgroundClassifier:
    """Classifies a menu on the app's event loop for a worker thread (#561),
    and runs a menu job's second pass there (:meth:`finish_tail`, D38).

    Built with ``app.state`` when the app is; :meth:`bind` gives it the
    loop the lifespan runs (before any job can start). The context is made
    on the loop at each call, from the state the lifespan filled (the
    database, Keton and its slots), with no install id.
    """

    def __init__(self, state: Any) -> None:
        self._state = state
        self._loop: asyncio.AbstractEventLoop | None = None

    def bind(self, loop: asyncio.AbstractEventLoop) -> None:
        """Classify on ``loop`` from now on."""
        self._loop = loop

    def classify(
        self,
        menu: Menu,
        options: AnalysisOptionsSnapshot,
        progress: ImproveProgress,
    ) -> MenuAnalysed | None:
        """``menu`` classified under ``options`` on the bound loop, waiting
        in this (worker) thread; ``None`` when it has no dish, or when
        ``progress`` asks to stop first (the classification is then
        cancelled). Raises ``RuntimeError`` when no loop is bound."""
        return self._wait(lambda: self._classify(menu, options), progress)

    def finish_tail(
        self, tail: "KetonTail", progress: ImproveProgress
    ) -> MenuAnalysed | None:
        """A menu job's work (D38): ``tail``'s dishes judged by
        :func:`app.services.keton_classify.finish_tail` on the bound loop,
        waiting in this (worker) thread, as :meth:`classify` does."""
        return self._wait(lambda: self._finish_tail(tail), progress)

    def _wait(
        self,
        coroutine: Callable[[], Coroutine[Any, Any, MenuAnalysed | None]],
        progress: ImproveProgress,
    ) -> MenuAnalysed | None:
        """The coroutine ``coroutine`` makes, run on the bound loop and
        waited for here; cancelled, and ``None``, once ``progress`` asks to
        stop."""
        loop = self._loop
        if loop is None or loop.is_closed():
            raise RuntimeError("no event loop to classify on")
        future = asyncio.run_coroutine_threadsafe(coroutine(), loop)
        while True:
            try:
                return future.result(timeout=WAIT_POLL_SECONDS)
            except TimeoutError:
                if progress.stop_requested:
                    future.cancel()
                    return None

    async def _finish_tail(self, tail: "KetonTail") -> MenuAnalysed | None:
        # Imported here: Keton's modules import numpy (#522).
        from app.services.keton_classify import finish_tail

        return await finish_tail(tail, ClassifyContext.background(self._state))

    async def _classify(
        self, menu: Menu, options: AnalysisOptionsSnapshot
    ) -> MenuAnalysed | None:
        context = ClassifyContext.background(self._state)
        try:
            result = await classify(menu, options, context)
        except UnsupportedLanguage:
            # A better reading in a language no engine answers (D40) is no
            # better: the first reading stands.
            return None
        return None if result is None else result.analysis


class SuryaImprover:
    """Reads a scan's photographs again with Surya; see the module
    docstring. ``word_fix`` is ``SCAN_WORD_FIX``."""

    def __init__(
        self,
        reader: SuryaReader,
        classifier: BackgroundClassifier,
        *,
        word_fix: bool = False,
    ) -> None:
        self.reader = reader
        self.classifier = classifier
        self.word_fix = word_fix

    def improve(
        self,
        pages: Sequence[ScanPageInput],
        options: AnalysisOptionsSnapshot,
        progress: ImproveProgress,
    ) -> ImprovedScan | None:
        """``pages`` read again and classified, or ``None`` when no page was
        improved or the job asked to stop."""
        read: list[SuryaPage] = []
        improved: set[int] = set()
        for page in pages:
            if progress.stop_requested:
                return None
            if not page.improve:
                continue
            surya_page = self._read(page)
            if surya_page is not None:
                read.append(surya_page)
                improved.add(page.number)
            progress.page_done()
        if progress.stop_requested or not read:
            logger.info("scan improvement read improved=0 pages=%d", len(pages))
            return None
        menu = improved_menu(pages, read, improved)
        logger.info(
            "scan improvement read improved=%d pages=%d dishes=%d",
            len(improved),
            len(pages),
            0 if menu is None else len(menu.all_dishes()),
        )
        if menu is None:
            return None
        analysis = self.classifier.classify(menu, options, progress)
        if analysis is None:
            return None
        return ImprovedScan(menu, analysis)

    def _read(self, page: ScanPageInput) -> SuryaPage | None:
        """``page`` as Surya read it, word-fixed when that is on, or
        ``None`` when it was not improved (see the module docstring)."""
        if page.readability is not Readability.READABLE:
            self.reader.counters.count_skipped(page.readability)
            return None
        if page.data.startswith(_PDF_MAGIC):
            return None
        result = self.reader.read(page.number, page.data)
        if result.outcome not in IMPROVED_OUTCOMES:
            return None
        return fixed_page(result.page) if self.word_fix else result.page


def fixed_page(page: SuryaPage) -> SuryaPage:
    """``page`` with every line's misread Hebrew words fixed (#570)."""
    blocks = tuple(
        replace(block, lines=tuple(fix_lines(block.lines))) for block in page.blocks
    )
    return replace(page, blocks=blocks)


def improved_menu(
    pages: Sequence[ScanPageInput], read: Sequence[SuryaPage], improved: set[int]
) -> Menu | None:
    """The scan ``Menu``: Surya's dishes, by position, for the ``improved``
    pages, the first reading's for every other page, in page order, at most
    the vocabulary's ``maxAnalysedDishes``; ``None`` with no dish."""
    kept: list[ReadDish] = [
        dish for page in pages if page.number not in improved for dish in page.first
    ]
    # A stable sort: each page's dishes come from one reading, in its order.
    dishes = sorted([*kept, *read_dishes(read)], key=lambda dish: dish.page)
    cap = vocabulary().caps.max_analysed_dishes
    return to_menu(dishes[:cap], now=dart_now())
