"""A scan read again in the background, and the better reading kept (#567).

``POST /v1/scan`` answers at once with Tesseract's reading (D33). When
``SCAN_PHOTO_READER`` is ``surya`` and a :class:`PageImprover` is
configured, the same pages are queued here and read again, slowly, by the
improver: the readability gate (#565), Surya (#564), the loop guard (#566),
the structurer (#569) and Keton, page by page. The app polls
``GET /v1/scan/improvements/{id}`` and replaces its menu when the job is
``done`` with a result.

**The seam.** This module defines :class:`PageImprover` and nothing that
reads a page: the real improver is composed from the reader modules where
the app is built (:func:`configured_improver`,
:mod:`app.services.surya_improver`). With ``SCAN_PHOTO_READER=tesseract``
(the default) ``configured_improver`` answers ``None`` and the feature is
inert: every scan answers exactly as before, with no ``improvement`` key.

**Storage: this process's memory.** :class:`ImprovementQueue` keeps every
job in a dict, keyed by an id from :func:`secrets.token_urlsafe` (the only
key; unguessable). A restart loses every job: its id then answers 404 and
the app keeps the first reading. The bounds keep memory safe: at most
``SCAN_IMPROVE_MAX_QUEUE`` jobs wait (each holding its pages), at most
``SCAN_IMPROVE_WORKERS`` run, and a finished job keeps only its result
(a menu and an analysis, no page) for ``SCAN_IMPROVE_RESULT_TTL_SECONDS``.

**What a job holds.** Its pages' bytes and the first reading only while it
is queued or running: both are dropped the moment it ends, whatever the
outcome. Never the install id, nor anything derived from it (D24's rule):
:meth:`ImprovementQueue.submit` takes none. Nothing here logs a page, a
word read from one, or a job id; a log line carries counts and a state.

**Concurrency.** Every method of :class:`ImprovementQueue` runs on the
event loop. The improver runs in a worker thread and reports progress
through :class:`ImproveProgress`, whose counter it alone writes.
"""

import asyncio
import contextlib
import logging
import secrets
import threading
import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from typing import TYPE_CHECKING, Final, Literal, Protocol

from app.keto.models import AnalysisOptionsSnapshot, Menu, MenuAnalysed
from app.keto.vocabulary import vocabulary
from app.reading.readable import Readability
from app.reading.structure import ReadDish
from app.schemas import ScanPage
from app.services.metrics import Metrics
from app.services.scan import Scanned

if TYPE_CHECKING:
    from app.config import Settings
    from app.reading.surya import SuryaReader
    from app.services.surya_improver import BackgroundClassifier

logger = logging.getLogger("ketoclub.scan_improve")

JobState = Literal["queued", "running", "done", "failed"]
"""Where a job is: waiting for a worker, being read, ended with an answer,
or ended without one (the improver raised or ran out of time)."""

_ID_BYTES: Final = 24
"""Random bytes in a job id: 32 URL-safe characters."""


# --- the seam -------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class ScanPageInput:
    """One page of the scan, as ``POST /v1/scan`` received it.

    ``number`` is its 1-based place in the request (``Dish.page``, D22).
    ``improve`` is true for a page Tesseract read words from (a photograph,
    or a PDF page with no text layer): the pages the improver reads again.
    A page with ``improve`` false (a PDF read from its text layer, #561's
    first lane) is read as the first reading read it, so the improved menu
    still holds its dishes.

    ``readability`` is the gate's answer (#565) from the first reading's
    words: a page marked ``improve`` that is not ``readable`` is never sent
    to a model reader. ``first`` is what the first reading read on this
    page, in order: the dishes kept when the page is not read again.
    """

    number: int
    data: bytes
    improve: bool
    readability: Readability = Readability.READABLE
    first: tuple[ReadDish, ...] = ()

    @property
    def to_read(self) -> bool:
        """Whether the improver may send this page to a model reader."""
        return self.improve and self.readability is Readability.READABLE


@dataclass(frozen=True, slots=True)
class ImprovedScan:
    """The improver's reading: the menu, addressed ``scan/<fingerprint>``
    with every dish's ``page``, and its analysis, as the scan service builds
    them (:class:`app.services.scan.Scanned` without the cache header)."""

    menu: Menu
    analysis: MenuAnalysed


class ImproveProgress:
    """What the improver tells the job, and what the job tells it.

    The improver calls :meth:`page_done` after each page it read again, and
    checks :attr:`stop_requested` between pages: it is set once the job ran
    past ``SCAN_IMPROVE_JOB_TIMEOUT_SECONDS`` (or the server is stopping),
    and the improver should then return ``None`` at once.
    """

    def __init__(self, clock: Callable[[], float] = time.monotonic) -> None:
        self._clock = clock
        self._stop = threading.Event()
        self._last = clock()
        self.pages_done = 0
        """Pages read again so far; written by the improver's thread only."""
        self.page_seconds: list[float] = []
        """How long each page read took, in order."""

    def page_done(self) -> None:
        """One more page read again."""
        now = self._clock()
        self.page_seconds.append(now - self._last)
        self._last = now
        self.pages_done += 1

    @property
    def stop_requested(self) -> bool:
        """True once the improver should give up."""
        return self._stop.is_set()

    def request_stop(self) -> None:
        """Ask the improver to give up at its next page."""
        self._stop.set()


class PageImprover(Protocol):
    """Reads a scan's pages again, slowly and better (#567).

    Synchronous: :class:`ImprovementQueue` runs it in a worker thread, at
    most ``SCAN_IMPROVE_WORKERS`` at once. It returns the improved menu and
    its analysis under ``options``, or ``None`` when it could not do better
    (no page passed the gate, nothing was read, or it was asked to stop). It
    may raise: the job then ends ``failed``.
    """

    def improve(
        self,
        pages: Sequence[ScanPageInput],
        options: AnalysisOptionsSnapshot,
        progress: ImproveProgress,
    ) -> ImprovedScan | None:
        """``pages`` read again; see the class docstring."""
        ...


def configured_improver(
    settings: "Settings",
    reader: "SuryaReader | None",
    classifier: "BackgroundClassifier",
) -> PageImprover | None:
    """The server's improver, or ``None`` when there is none.

    The merge point of #561: with ``SCAN_PHOTO_READER=surya`` and a Surya
    ``reader``, the improver of :mod:`app.services.surya_improver` (the
    gate's answer, Surya, the loop guard, the word fix when
    ``SCAN_WORD_FIX`` is on, the structurer by position, then
    ``classifier``); else ``None``, and the feature is off.
    """
    if not settings.surya_selected or reader is None:
        return None
    # Imported here: that module imports this one.
    from app.services.surya_improver import SuryaImprover

    return SuryaImprover(reader, classifier, word_fix=settings.SCAN_WORD_FIX)


def first_dishes(menu: Menu) -> dict[int, list[ReadDish]]:
    """``menu``'s dishes (a scan menu, each with its ``page``) as the
    structurer's values, by page, in menu order: a dish under the scan's
    default category has no heading, as the structurer read it."""
    default_id = vocabulary().scanned.scanned_category_id
    pages: dict[int, list[ReadDish]] = {}
    for category in menu.categories:
        heading = None if category.id == default_id else category.name
        for dish in category.dishes:
            number = dish.page or 1
            pages.setdefault(number, []).append(
                ReadDish(heading, dish.name, dish.description, number)
            )
    return pages


# --- the replace rule ------------------------------------------------------------


def _informative_dishes(menu: Menu) -> int:
    """Dishes of ``menu`` with a price or a description."""
    return sum(
        1 for dish in menu.all_dishes() if dish.price > 0 or dish.description.strip()
    )


def replaces_first(first: Menu, improved: Menu) -> bool:
    """Whether ``improved`` replaces the first reading (#567, task 5).

    The rule: it found at least as many dishes with a price or a
    description as the first reading did. A dish's name alone says little
    (a misread line reads as a name too); one with a description or a price
    was read as a dish. Equal counts replace: the improver reads better on
    the whole (#561's bake-off), so a tie goes to it.
    """
    return _informative_dishes(improved) >= _informative_dishes(first)


# --- the queue -------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class JobStatus:
    """What ``GET /v1/scan/improvements/{id}`` answers. ``kept_first`` is
    set only when ``state`` is ``done``, and ``result`` only when it is
    false."""

    state: JobState
    pages_done: int
    pages_total: int
    kept_first: bool | None = None
    result: ImprovedScan | None = None


@dataclass(slots=True)
class _Job:
    """One job. ``pages``, ``options`` and ``first`` are ``None`` once it
    has ended; ``finished_at`` is set then (the clock's reading)."""

    pages: tuple[ScanPageInput, ...] | None
    options: AnalysisOptionsSnapshot | None
    first: Menu | None
    pages_total: int
    state: JobState = "queued"
    progress: ImproveProgress | None = None
    kept_first: bool | None = None
    result: ImprovedScan | None = None
    finished_at: float | None = None

    def end(self, state: JobState, now: float) -> None:
        """Ends the job as ``state`` and drops what it held."""
        self.state = state
        self.pages = None
        self.options = None
        self.first = None
        self.finished_at = now


class ImprovementQueue:
    """The in-memory job queue and its workers (see the module docstring).

    ``improver`` ``None`` or ``enabled`` false: :meth:`submit` always answers
    ``None`` and no worker starts.
    """

    def __init__(
        self,
        improver: PageImprover | None,
        metrics: Metrics,
        *,
        enabled: bool,
        workers: int = 1,
        max_queue: int = 5,
        job_timeout_seconds: float = 3600.0,
        keep_seconds: float = 86400.0,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._improver = improver
        self._metrics = metrics
        self._enabled = enabled and improver is not None
        self._workers = workers
        self._max_queue = max_queue
        self._timeout = job_timeout_seconds
        self._keep = keep_seconds
        self._clock = clock
        self._jobs: dict[str, _Job] = {}
        self._waiting: asyncio.Queue[str] | None = None
        self._tasks: list[asyncio.Task[None]] = []

    @classmethod
    def from_settings(
        cls, settings: "Settings", improver: PageImprover | None, metrics: Metrics
    ) -> "ImprovementQueue":
        """A queue bounded by ``settings``, on only when
        ``SCAN_PHOTO_READER`` is ``surya`` and ``improver`` is set."""
        return cls(
            improver,
            metrics,
            enabled=settings.SCAN_PHOTO_READER == "surya",
            workers=settings.SCAN_IMPROVE_WORKERS,
            max_queue=settings.SCAN_IMPROVE_MAX_QUEUE,
            job_timeout_seconds=settings.SCAN_IMPROVE_JOB_TIMEOUT_SECONDS,
            keep_seconds=settings.SCAN_IMPROVE_RESULT_TTL_SECONDS,
        )

    @property
    def enabled(self) -> bool:
        """Whether a scan may be offered an improvement."""
        return self._enabled

    def start(self) -> None:
        """Starts the workers on the running loop (the app's lifespan)."""
        if not self._enabled or self._tasks:
            return
        self._waiting = asyncio.Queue()
        self._tasks = [asyncio.create_task(self._work()) for _ in range(self._workers)]

    async def aclose(self) -> None:
        """Stops the workers; a running improver is asked to stop. Every
        job is forgotten, as a restart forgets it."""
        for job in self._jobs.values():
            if job.progress is not None:
                job.progress.request_stop()
        for task in self._tasks:
            task.cancel()
        for task in self._tasks:
            with contextlib.suppress(asyncio.CancelledError):
                await task
        self._tasks = []
        self._jobs.clear()

    def submit(
        self,
        pages: Sequence[ScanPageInput],
        options: AnalysisOptionsSnapshot,
        first: Menu,
    ) -> str | None:
        """Queues ``pages`` to be read again, and answers the job's id.

        ``None`` (and nothing kept) when the feature is off, no page is to
        be improved, or ``SCAN_IMPROVE_MAX_QUEUE`` jobs already wait.
        ``first`` is the first reading, kept only to compare against.
        """
        waiting = self._waiting
        if not self._enabled or waiting is None:
            return None
        pages_total = sum(1 for page in pages if page.improve)
        if not any(page.to_read for page in pages):
            # Nothing to read again: every page is a text layer, or every
            # photograph failed the readability gate (#565).
            return None
        self._sweep()
        if waiting.qsize() >= self._max_queue:
            self._metrics.count_improvement("queue_full")
            logger.info("scan improvement not queued: queue full")
            return None
        job_id = secrets.token_urlsafe(_ID_BYTES)
        self._jobs[job_id] = _Job(
            pages=tuple(pages), options=options, first=first, pages_total=pages_total
        )
        waiting.put_nowait(job_id)
        self._metrics.count_improvement("queued")
        logger.info("scan improvement queued pages=%d", pages_total)
        return job_id

    def offer(
        self,
        pages: Sequence[ScanPage],
        scanned: Scanned,
        options: AnalysisOptionsSnapshot,
    ) -> str | None:
        """:meth:`submit` for a ``POST /v1/scan``: its ``pages``, the pages
        Tesseract read marked to improve, and ``scanned`` as the first
        reading. Decodes nothing when the feature is off or no page was
        read by Tesseract."""
        if not self._enabled or not scanned.ocr_pages:
            return None
        first = first_dishes(scanned.menu)
        inputs = [
            ScanPageInput(
                number,
                page.content(),
                number in scanned.ocr_pages,
                scanned.readability.get(number, Readability.READABLE),
                tuple(first.get(number, ())),
            )
            for number, page in enumerate(pages, start=1)
        ]
        return self.submit(inputs, options, scanned.menu)

    def status(self, job_id: str) -> JobStatus | None:
        """Where the job ``job_id`` is, or ``None`` when no such job is
        known (never queued, expired, or lost to a restart)."""
        self._sweep()
        job = self._jobs.get(job_id)
        if job is None:
            return None
        done = job.progress.pages_done if job.progress is not None else 0
        if job.state == "done":
            done = job.pages_total
        return JobStatus(
            state=job.state,
            pages_done=min(done, job.pages_total),
            pages_total=job.pages_total,
            kept_first=job.kept_first,
            result=job.result,
        )

    def held_pages(self) -> int:
        """How many jobs hold page bytes right now (queued or running)."""
        return sum(1 for job in self._jobs.values() if job.pages is not None)

    def _sweep(self) -> None:
        """Forgets every finished job older than ``keep_seconds``."""
        now = self._clock()
        expired = [
            job_id
            for job_id, job in self._jobs.items()
            if job.finished_at is not None and now - job.finished_at >= self._keep
        ]
        for job_id in expired:
            del self._jobs[job_id]

    async def _work(self) -> None:
        """One worker: takes the oldest waiting job, runs it, repeats."""
        waiting = self._waiting
        assert waiting is not None
        while True:
            job_id = await waiting.get()
            job = self._jobs.get(job_id)
            if job is not None and job.state == "queued":
                await self._run(job)

    async def _run(self, job: _Job) -> None:
        """Runs ``job`` to its end; never raises but for cancellation."""
        improver = self._improver
        pages, options, first = job.pages, job.options, job.first
        assert improver is not None and pages is not None
        assert options is not None and first is not None
        progress = ImproveProgress(self._clock)
        job.progress = progress
        job.state = "running"
        started = time.monotonic()
        reading = asyncio.ensure_future(
            asyncio.to_thread(improver.improve, pages, options, progress)
        )
        del pages, options
        try:
            improved = await asyncio.wait_for(asyncio.shield(reading), self._timeout)
        except TimeoutError:
            progress.request_stop()
            # The thread cannot be killed: wait for it to give up, so no
            # more than SCAN_IMPROVE_WORKERS improvers ever run at once.
            with contextlib.suppress(Exception):
                await reading
            self._fail(job, progress, "timeout")
            return
        except asyncio.CancelledError:
            progress.request_stop()
            raise
        except Exception as error:  # noqa: BLE001 - any improver failure fails the job
            self._fail(job, progress, type(error).__name__)
            return
        for seconds in progress.page_seconds:
            self._metrics.observe_improved_page(seconds)
        if improved is None or not replaces_first(first, improved.menu):
            job.kept_first = True
            self._metrics.count_improvement("kept_first")
        else:
            job.kept_first = False
            job.result = improved
        job.end("done", self._clock())
        self._metrics.count_improvement("finished")
        logger.info(
            "scan improvement done pages=%d keptFirst=%s seconds=%.1f",
            job.pages_total,
            job.kept_first,
            time.monotonic() - started,
        )

    def _fail(self, job: _Job, progress: ImproveProgress, cause: str) -> None:
        """Ends ``job`` as ``failed`` for ``cause`` (a class name, or
        ``timeout``)."""
        for seconds in progress.page_seconds:
            self._metrics.observe_improved_page(seconds)
        job.end("failed", self._clock())
        self._metrics.count_improvement("failed")
        logger.warning(
            "scan improvement failed pages=%d done=%d cause=%s",
            job.pages_total,
            progress.pages_done,
            cause,
        )
