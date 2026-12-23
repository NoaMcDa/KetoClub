"""The second pass over a long menu's dishes, in the background (D38).

A live Keton answer leaves the dishes past ``KETON_MAX_DISHES`` to the rule
engine (:class:`app.services.keton_classify.KetonTail`).
:class:`MenuImprovementQueue` (``app.state.menu_improvements``) judges those
dishes with Keton afterwards. The answer carries the job's id, the app polls
``GET /v1/scan/improvements/{id}``, and a job that is ``done`` with a result
holds the whole menu judged, also written to the analysis cache. The module
and the route are named for the photo reader they first served (D36), which
D68 deleted.

**Storage: this process's memory.** The queue keeps every job in a dict,
keyed by an id from :func:`secrets.token_urlsafe` (the only key;
unguessable). A restart loses every job: its id then answers 404 and the app
keeps the first verdicts. The bounds keep memory safe: at most
``KETON_TAIL_MAX_QUEUE`` jobs wait, and a finished job keeps only its result
for ``KETON_TAIL_RESULT_TTL_SECONDS``.

**What a job holds.** That menu, the answer given and the dishes to judge,
only while it is queued or running: they are dropped the moment it ends,
whatever the outcome. Never the install id, nor anything derived from it
(D24's rule). Nothing here logs a dish or a job id; a log line carries
counts and a state.

**Concurrency.** Every method of the queue runs on the event loop. The
finisher runs in a worker thread and looks at :class:`ImproveProgress` to
know when to stop.
"""

import asyncio
import contextlib
import logging
import secrets
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass
from typing import TYPE_CHECKING, Final, Literal, Protocol

from app.keto.models import Menu, MenuAnalysed
from app.services.metrics import Metrics

if TYPE_CHECKING:
    from app.config import Settings
    from app.services.keton_classify import KetonTail

logger = logging.getLogger("ketoclub.scan_improve")

JobState = Literal["queued", "running", "done", "failed"]
"""Where a job is: waiting for a worker, being judged, ended with an answer,
or ended without one (Keton raised or ran out of time)."""

KETON_TAIL_MAX_QUEUE: Final = 20
"""The most jobs waiting. Each holds one menu (a body of at most 768 KiB)."""

KETON_TAIL_JOB_TIMEOUT_SECONDS: Final = 1800.0
"""The longest one job may run, waiting for idle slots included: a 1,000-dish
menu is about 6 minutes on the 1-vCPU estimate."""

KETON_TAIL_RESULT_TTL_SECONDS: Final = 3600
"""How long a finished job's answer is kept. The app follows a job for 30
minutes; the analysis cache keeps the result whatever this says."""

_ID_BYTES: Final = 24
"""Random bytes in a job id: 32 URL-safe characters."""


@dataclass(frozen=True, slots=True)
class ImprovedScan:
    """A job's result: the menu as it was classified, under its own ref, and
    its analysis with every dish judged."""

    menu: Menu
    analysis: MenuAnalysed


class ImproveProgress:
    """How a job is asked to stop: :attr:`stop_requested` is set once it ran
    past ``KETON_TAIL_JOB_TIMEOUT_SECONDS`` (or the server is stopping), and
    the finisher should then return ``None`` at once."""

    def __init__(self) -> None:
        self._stop = threading.Event()

    @property
    def stop_requested(self) -> bool:
        """True once the finisher should give up."""
        return self._stop.is_set()

    def request_stop(self) -> None:
        """Ask the finisher to give up."""
        self._stop.set()


class TailFinisher(Protocol):
    """Judges a Keton answer's dishes past ``KETON_MAX_DISHES`` (D38):
    :meth:`app.services.background_tail.BackgroundTail.finish_tail`."""

    def finish_tail(
        self, tail: "KetonTail", progress: ImproveProgress
    ) -> MenuAnalysed | None:
        """The whole menu's analysis, or ``None`` when Keton could not
        judge the rest (or ``progress`` asked to stop). Blocks: runs in a
        worker thread."""
        ...


# --- the queue -------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class JobStatus:
    """What ``GET /v1/scan/improvements/{id}`` answers. ``kept_first`` is
    set only when ``state`` is ``done``, and ``result`` only when it is
    false."""

    state: JobState
    kept_first: bool | None = None
    result: ImprovedScan | None = None


@dataclass(slots=True)
class _Job:
    """One job. ``tail`` is its input, ``None`` once it has ended;
    ``finished_at`` is set then (the clock's reading). ``dishes`` is how many
    it judges, and ``key`` the menu's analysis cache key, which names no
    install."""

    tail: "KetonTail | None"
    dishes: int
    key: str
    state: JobState = "queued"
    progress: ImproveProgress | None = None
    kept_first: bool | None = None
    result: ImprovedScan | None = None
    finished_at: float | None = None

    def end(self, state: JobState, now: float) -> None:
        """Ends the job as ``state`` and drops what it held."""
        self.state = state
        self.tail = None
        self.finished_at = now


class MenuImprovementQueue:
    """The in-memory job queue and its workers (see the module docstring).
    On unless ``KETON_BACKGROUND_TAIL`` is off. Jobs are keyed by the
    analysis cache key, so a menu opened again while it is judged is the
    same job. ``enabled`` false: :meth:`offer` always answers ``None`` and no
    worker starts."""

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
        self._finisher = finisher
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
            max_queue=KETON_TAIL_MAX_QUEUE,
            job_timeout_seconds=KETON_TAIL_JOB_TIMEOUT_SECONDS,
            keep_seconds=KETON_TAIL_RESULT_TTL_SECONDS,
        )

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

    def offer(self, tail: "KetonTail | None") -> str | None:
        """Queues ``tail`` to be judged and answers the job's id; ``None``
        (and nothing kept) when there is no tail, the queue is off, or
        ``max_queue`` jobs already wait. A menu already queued or running
        answers that job's id."""
        waiting = self._waiting
        if tail is None or not self._enabled or waiting is None:
            return None
        self._sweep()
        if (pending := self._pending.get(tail.key)) is not None:
            return pending
        if waiting.qsize() >= self._max_queue:
            self._metrics.count_improvement("queue_full")
            logger.info("menu improvement not queued: queue full")
            return None
        job_id = secrets.token_urlsafe(_ID_BYTES)
        dishes = len(tail.indexes)
        self._jobs[job_id] = _Job(tail=tail, dishes=dishes, key=tail.key)
        self._pending[tail.key] = job_id
        waiting.put_nowait(job_id)
        self._metrics.count_improvement("queued")
        logger.info("menu improvement queued dishes=%d", dishes)
        return job_id

    def status(self, job_id: str) -> JobStatus | None:
        """Where the job ``job_id`` is, or ``None`` when no such job is
        known (never queued, expired, or lost to a restart)."""
        self._sweep()
        job = self._jobs.get(job_id)
        if job is None:
            return None
        return JobStatus(
            state=job.state,
            kept_first=job.kept_first,
            result=job.result,
        )

    def held(self) -> int:
        """How many jobs hold their menu right now (queued or running)."""
        return sum(1 for job in self._jobs.values() if job.tail is not None)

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

    def _judge(
        self, tail: "KetonTail", progress: ImproveProgress
    ) -> ImprovedScan | None:
        """``tail``'s menu with every dish judged; runs in a worker thread."""
        analysis = self._finisher.finish_tail(tail, progress)
        if analysis is None:
            return None
        # The menu as it was shown, its English copies unclassified (#725).
        return ImprovedScan(*tail.shown_answer(analysis))

    async def _run(self, job: _Job) -> None:
        """Runs ``job`` to its end; never raises but for cancellation."""
        assert job.tail is not None
        progress = ImproveProgress()
        job.progress = progress
        job.state = "running"
        started = time.monotonic()
        judging = asyncio.ensure_future(
            asyncio.to_thread(self._judge, job.tail, progress)
        )
        try:
            improved = await asyncio.wait_for(asyncio.shield(judging), self._timeout)
        except TimeoutError:
            progress.request_stop()
            # The thread cannot be killed: wait for it to give up, so no
            # more than ``workers`` jobs ever run at once.
            with contextlib.suppress(Exception):
                await judging
            self._fail(job, "timeout")
            return
        except asyncio.CancelledError:
            progress.request_stop()
            raise
        except Exception as error:  # noqa: BLE001 - any job failure fails the job
            self._fail(job, type(error).__name__)
            return
        if improved is None:
            job.kept_first = True
            self._metrics.count_improvement("kept_first")
        else:
            job.kept_first = False
            job.result = improved
        self._end(job, "done")
        self._metrics.count_improvement("finished")
        logger.info(
            "menu improvement done dishes=%d keptFirst=%s seconds=%.1f",
            job.dishes,
            job.kept_first,
            time.monotonic() - started,
        )

    def _end(self, job: _Job, state: JobState) -> None:
        """Ends ``job`` as ``state``; its key is free again."""
        self._pending.pop(job.key, None)
        job.end(state, self._clock())

    def _fail(self, job: _Job, cause: str) -> None:
        """Ends ``job`` as ``failed`` for ``cause`` (a class name, or
        ``timeout``)."""
        self._end(job, "failed")
        self._metrics.count_improvement("failed")
        logger.warning("menu improvement failed dishes=%d cause=%s", job.dishes, cause)
