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

**Menu jobs (the second pass, D38).** The same machinery, in a queue of
its own (:class:`MenuImprovementQueue`, ``app.state.menu_improvements``),
judges the dishes a live Keton answer left to the rule engine because they
came after the first ``KETON_MAX_DISHES``
(:class:`app.services.keton_classify.KetonTail`). A job holds that menu,
the answer given and the dishes to judge, never an install id, and ends
with the whole menu judged, written to the analysis cache. Its own queue so
a menu job never waits hours behind a Surya job, and Surya's queue stays
off when Surya is. Both share :class:`_JobQueue` and the status route.
"""

import asyncio
import contextlib
import logging
import secrets
import threading
import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from typing import TYPE_CHECKING, ClassVar, Final, Literal, Protocol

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
    from app.services.keton_classify import KetonTail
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
    them (:class:`app.services.scan.Scanned` without the cache header).
    For a menu job (D38): the menu as it was classified, under its own ref,
    and its analysis with every dish judged."""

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
    false. A menu job reads no page: both page counts are 0."""

    state: JobState
    pages_done: int
    pages_total: int
    kept_first: bool | None = None
    result: ImprovedScan | None = None


JobWork = Callable[[ImproveProgress], ImprovedScan | None]
"""What a job runs, in a worker thread: its answer, or ``None`` when it
could not do better. It may raise: the job then ends ``failed``."""


@dataclass(slots=True)
class _Job:
    """One job. ``work`` and ``replaces`` hold its input (the pages and the
    first reading, or a menu and the answer it was given) and are ``None``
    once it has ended; ``finished_at`` is set then (the clock's reading).
    ``units`` is what a log line counts: pages, or dishes to judge. ``key``
    is a menu job's analysis cache key, which names no install."""

    work: JobWork | None
    replaces: Callable[[ImprovedScan], bool] | None
    pages_total: int
    units: int
    key: str | None = None
    state: JobState = "queued"
    progress: ImproveProgress | None = None
    kept_first: bool | None = None
    result: ImprovedScan | None = None
    finished_at: float | None = None

    def end(self, state: JobState, now: float) -> None:
        """Ends the job as ``state`` and drops what it held."""
        self.state = state
        self.work = None
        self.replaces = None
        self.finished_at = now


class _JobQueue:
    """The in-memory job queue and its workers (see the module docstring),
    whatever its jobs run. ``enabled`` false: :meth:`_queue` always answers
    ``None`` and no worker starts."""

    _kind: ClassVar[Literal["scan", "menu"]] = "scan"
    """The counters' family (``Metrics.count_improvement``)."""
    _name: ClassVar[str] = "scan improvement"
    """How a log line names a job."""
    _unit: ClassVar[str] = "pages"
    """What a log line counts."""

    def __init__(
        self,
        metrics: Metrics,
        *,
        enabled: bool,
        workers: int,
        max_queue: int,
        job_timeout_seconds: float,
        keep_seconds: float,
        clock: Callable[[], float],
    ) -> None:
        self._metrics = metrics
        self._enabled = enabled
        self._workers = workers
        self._max_queue = max_queue
        self._timeout = job_timeout_seconds
        self._keep = keep_seconds
        self._clock = clock
        self._jobs: dict[str, _Job] = {}
        # A queued or running job's id by its key, so the same menu opened
        # twice while it is judged is one job.
        self._pending: dict[str, str] = {}
        self._waiting: asyncio.Queue[str] | None = None
        self._tasks: list[asyncio.Task[None]] = []

    @property
    def enabled(self) -> bool:
        """Whether a job may be queued."""
        return self._enabled

    def start(self) -> None:
        """Starts the workers on the running loop (the app's lifespan)."""
        if not self._enabled or self._tasks:
            return
        self._waiting = asyncio.Queue()
        self._tasks = [asyncio.create_task(self._work()) for _ in range(self._workers)]

    async def aclose(self) -> None:
        """Stops the workers; a running job is asked to stop. Every job is
        forgotten, as a restart forgets it."""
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
        self._pending.clear()

    def _queue(
        self,
        work: JobWork,
        replaces: Callable[[ImprovedScan], bool],
        *,
        pages_total: int,
        units: int,
        key: str | None = None,
    ) -> str | None:
        """Queues ``work`` and answers the job's id; ``None`` (and nothing
        kept) when the queue is off or ``max_queue`` jobs already wait. A
        ``key`` already queued or running answers that job's id."""
        waiting = self._waiting
        if not self._enabled or waiting is None:
            return None
        self._sweep()
        if key is not None and (pending := self._pending.get(key)) is not None:
            return pending
        if waiting.qsize() >= self._max_queue:
            self._metrics.count_improvement("queue_full", kind=self._kind)
            logger.info("%s not queued: queue full", self._name)
            return None
        job_id = secrets.token_urlsafe(_ID_BYTES)
        self._jobs[job_id] = _Job(
            work=work, replaces=replaces, pages_total=pages_total, units=units, key=key
        )
        if key is not None:
            self._pending[key] = job_id
        waiting.put_nowait(job_id)
        self._metrics.count_improvement("queued", kind=self._kind)
        logger.info("%s queued %s=%d", self._name, self._unit, units)
        return job_id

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
        """How many jobs hold their input right now (queued or running):
        page bytes for a scan, a menu for a menu job."""
        return sum(1 for job in self._jobs.values() if job.work is not None)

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
        work, replaces = job.work, job.replaces
        assert work is not None and replaces is not None
        progress = ImproveProgress(self._clock)
        job.progress = progress
        job.state = "running"
        started = time.monotonic()
        reading = asyncio.ensure_future(asyncio.to_thread(work, progress))
        del work
        try:
            improved = await asyncio.wait_for(asyncio.shield(reading), self._timeout)
        except TimeoutError:
            progress.request_stop()
            # The thread cannot be killed: wait for it to give up, so no
            # more than ``workers`` jobs ever run at once.
            with contextlib.suppress(Exception):
                await reading
            self._fail(job, progress, "timeout")
            return
        except asyncio.CancelledError:
            progress.request_stop()
            raise
        except Exception as error:  # noqa: BLE001 - any job failure fails the job
            self._fail(job, progress, type(error).__name__)
            return
        for seconds in progress.page_seconds:
            self._metrics.observe_improved_page(seconds)
        if improved is None or not replaces(improved):
            job.kept_first = True
            self._metrics.count_improvement("kept_first", kind=self._kind)
        else:
            job.kept_first = False
            job.result = improved
        self._end(job, "done")
        self._metrics.count_improvement("finished", kind=self._kind)
        logger.info(
            "%s done %s=%d keptFirst=%s seconds=%.1f",
            self._name,
            self._unit,
            job.units,
            job.kept_first,
            time.monotonic() - started,
        )

    def _end(self, job: _Job, state: JobState) -> None:
        """Ends ``job`` as ``state``; its key is free again."""
        if job.key is not None:
            self._pending.pop(job.key, None)
        job.end(state, self._clock())

    def _fail(self, job: _Job, progress: ImproveProgress, cause: str) -> None:
        """Ends ``job`` as ``failed`` for ``cause`` (a class name, or
        ``timeout``)."""
        for seconds in progress.page_seconds:
            self._metrics.observe_improved_page(seconds)
        self._end(job, "failed")
        self._metrics.count_improvement("failed", kind=self._kind)
        logger.warning(
            "%s failed %s=%d done=%d cause=%s",
            self._name,
            self._unit,
            job.units,
            progress.pages_done,
            cause,
        )


class ImprovementQueue(_JobQueue):
    """Scans read again (#567). ``improver`` ``None`` or ``enabled`` false:
    :meth:`submit` always answers ``None`` and no worker starts."""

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
        super().__init__(
            metrics,
            enabled=enabled and improver is not None,
            workers=workers,
            max_queue=max_queue,
            job_timeout_seconds=job_timeout_seconds,
            keep_seconds=keep_seconds,
            clock=clock,
        )
        self._improver = improver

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
        improver = self._improver
        if not self._enabled or improver is None:
            return None
        if not any(page.to_read for page in pages):
            # Nothing to read again: every page is a text layer, or every
            # photograph failed the readability gate (#565).
            return None
        held = tuple(pages)
        pages_total = sum(1 for page in held if page.improve)

        def work(progress: ImproveProgress) -> ImprovedScan | None:
            return improver.improve(held, options, progress)

        def replaces(improved: ImprovedScan) -> bool:
            return replaces_first(first, improved.menu)

        return self._queue(work, replaces, pages_total=pages_total, units=pages_total)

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


class TailFinisher(Protocol):
    """Judges a Keton answer's dishes past ``KETON_MAX_DISHES`` (D38):
    :meth:`app.services.surya_improver.BackgroundClassifier.finish_tail`."""

    def finish_tail(
        self, tail: "KetonTail", progress: ImproveProgress
    ) -> MenuAnalysed | None:
        """The whole menu's analysis, or ``None`` when Keton could not
        judge the rest (or ``progress`` asked to stop). Blocks: runs in a
        worker thread."""
        ...


class MenuImprovementQueue(_JobQueue):
    """Menu jobs: the second pass over a Keton answer's dishes past
    ``KETON_MAX_DISHES`` (D38). On unless ``KETON_BACKGROUND_TAIL`` is
    off; jobs are keyed by the analysis cache key, so a menu opened again
    while it is judged is the same job."""

    _kind = "menu"
    _name = "menu improvement"
    _unit = "dishes"

    def __init__(
        self,
        finisher: TailFinisher,
        metrics: Metrics,
        *,
        enabled: bool,
        workers: int = 1,
        max_queue: int = 20,
        job_timeout_seconds: float = 1800.0,
        keep_seconds: float = 3600.0,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        super().__init__(
            metrics,
            enabled=enabled,
            workers=workers,
            max_queue=max_queue,
            job_timeout_seconds=job_timeout_seconds,
            keep_seconds=keep_seconds,
            clock=clock,
        )
        self._finisher = finisher

    @classmethod
    def from_settings(
        cls, settings: "Settings", finisher: TailFinisher, metrics: Metrics
    ) -> "MenuImprovementQueue":
        """A queue bounded by ``settings``: on when ``KETON_BACKGROUND_TAIL``
        is (the default) and ``CLASSIFIER_ENGINE`` is ``keton``."""
        return cls(
            finisher,
            metrics,
            enabled=settings.KETON_BACKGROUND_TAIL and settings.keton_selected,
            max_queue=settings.KETON_TAIL_MAX_QUEUE,
            job_timeout_seconds=settings.KETON_TAIL_JOB_TIMEOUT_SECONDS,
            keep_seconds=settings.KETON_TAIL_RESULT_TTL_SECONDS,
        )

    def offer(self, tail: "KetonTail | None") -> str | None:
        """Queues ``tail`` to be judged and answers the job's id; ``None``
        when there is no tail, the queue is off or full."""
        if tail is None:
            return None
        finisher = self._finisher

        def work(progress: ImproveProgress) -> ImprovedScan | None:
            analysis = finisher.finish_tail(tail, progress)
            if analysis is None:
                return None
            # The menu as it was shown, its English copies unclassified (#725).
            return ImprovedScan(*tail.shown_answer(analysis))

        return self._queue(
            work,
            lambda _improved: True,
            pages_total=0,
            units=len(tail.indexes),
            key=tail.key,
        )
