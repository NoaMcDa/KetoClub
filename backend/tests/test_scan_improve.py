"""Tests for the second pass's job queue
(:class:`app.services.scan_improve.MenuImprovementQueue`, D38).

The finisher is a stand-in that answers only when the test releases it, so
every state can be seen. Nothing is inferred; every dish is invented.
"""

import asyncio
import logging
import threading
from collections.abc import AsyncIterator, Callable
from datetime import UTC, datetime

import pytest

from app.keto.models import AnalysisOptionsSnapshot, Menu, MenuAnalysed
from app.reading.structure import ReadDish, to_menu
from app.services.classify import rules_analysis
from app.services.keton_classify import KetonTail
from app.services.metrics import Metrics
from app.services.scan_improve import (
    ImprovedScan,
    ImproveProgress,
    MenuImprovementQueue,
)

_NOW = datetime(2026, 12, 7, 12, 0, tzinfo=UTC)


def _menu() -> Menu:
    menu = to_menu(
        [ReadDish(None, name, "", 1) for name in ("Grilled salmon", "Ribeye")],
        now=_NOW,
    )
    assert menu is not None
    return menu


_MENU = _menu()
_ANALYSIS = rules_analysis(
    _MENU,
    AnalysisOptionsSnapshot(net_carb_limit_grams=6),
    "notConfigured",
    now=_NOW,
)
_JUDGED = _ANALYSIS.model_copy(update={"unclassified": []})


def _tail(key: str = "menu-one") -> KetonTail:
    return KetonTail(
        menu=_MENU,
        analysis=_ANALYSIS,
        indexes=(1,),
        inputs=(),
        key=key,
        version="0.5.1",
    )


class _HeldFinisher:
    """Answers ``answer`` (or raises it) once :attr:`release` is set, and
    ``None`` as soon as it is asked to stop."""

    def __init__(self, answer: MenuAnalysed | BaseException | None) -> None:
        self.answer = answer
        self.calls: list[KetonTail] = []
        self.started = threading.Event()
        self.release = threading.Event()
        self.stopped = threading.Event()

    def finish_tail(
        self, tail: KetonTail, progress: ImproveProgress
    ) -> MenuAnalysed | None:
        self.calls.append(tail)
        self.started.set()
        while not self.release.wait(timeout=0.01):
            if progress.stop_requested:
                self.stopped.set()
                return None
        if isinstance(self.answer, BaseException):
            raise self.answer
        return self.answer


class _Clock:
    """A clock the test moves by hand."""

    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


async def _until(condition: Callable[[], bool], timeout: float = 5.0) -> None:
    """Waits on the loop until ``condition()`` holds."""
    deadline = asyncio.get_running_loop().time() + timeout
    while not condition():
        assert asyncio.get_running_loop().time() < deadline, "condition never held"
        await asyncio.sleep(0.005)


def _state(queue: MenuImprovementQueue, job_id: str) -> str | None:
    status = queue.status(job_id)
    return None if status is None else status.state


def _queue(
    finisher: _HeldFinisher, metrics: Metrics | None = None, **overrides: object
) -> MenuImprovementQueue:
    fields: dict[str, object] = {"enabled": True, **overrides}
    return MenuImprovementQueue(finisher, metrics or Metrics(), **fields)  # type: ignore[arg-type]


type _Held = tuple[MenuImprovementQueue, _HeldFinisher, Metrics]


@pytest.fixture
async def held() -> AsyncIterator[_Held]:
    finisher = _HeldFinisher(_JUDGED)
    metrics = Metrics()
    queue = _queue(finisher, metrics)
    queue.start()
    yield queue, finisher, metrics
    finisher.release.set()
    await queue.aclose()


# --- what is queued --------------------------------------------------------------


async def test_an_off_queue_takes_nothing_and_starts_no_worker() -> None:
    finisher = _HeldFinisher(_JUDGED)
    queue = _queue(finisher, enabled=False)
    queue.start()
    assert queue.offer(_tail()) is None
    assert queue.held() == 0
    await queue.aclose()
    assert finisher.calls == []


async def test_a_queue_not_started_takes_nothing() -> None:
    assert _queue(_HeldFinisher(_JUDGED)).offer(_tail()) is None


async def test_no_tail_is_not_queued(held: _Held) -> None:
    queue, _, metrics = held
    assert queue.offer(None) is None
    assert metrics.snapshot()["menu_improvements"]["queued"] == 0


async def test_a_full_queue_answers_no_id(held: _Held) -> None:
    queue, finisher, metrics = held
    queue._max_queue = 1
    assert queue.offer(_tail("a")) is not None
    await _until(finisher.started.is_set)
    assert queue.offer(_tail("b")) is not None

    assert queue.offer(_tail("c")) is None
    counts = metrics.snapshot()["menu_improvements"]
    assert (counts["queue_full"], counts["queued"]) == (1, 2)
    assert queue.held() == 2


# --- the states ---------------------------------------------------------------------


async def test_a_job_moves_through_its_states_in_order(held: _Held) -> None:
    queue, finisher, metrics = held
    first = queue.offer(_tail("a"))
    second = queue.offer(_tail("b"))
    assert first is not None and second is not None

    await _until(finisher.started.is_set)
    assert _state(queue, first) == "running"
    waiting = queue.status(second)
    assert waiting is not None
    assert (waiting.state, waiting.kept_first, waiting.result) == ("queued", None, None)
    assert queue.held() == 2

    finisher.release.set()
    await _until(lambda: _state(queue, second) == "done")
    done = queue.status(first)
    assert done is not None
    assert (done.state, done.kept_first) == ("done", False)
    assert done.result == ImprovedScan(_MENU, _JUDGED)
    # The menu and the dishes to judge are dropped with the job's end.
    assert queue.held() == 0
    assert queue._jobs[first].tail is None
    counts = metrics.snapshot()["menu_improvements"]
    assert (counts["queued"], counts["finished"], counts["kept_first"]) == (2, 2, 0)


async def test_a_menu_judged_before_may_be_queued_again(held: _Held) -> None:
    queue, finisher, _ = held
    first = queue.offer(_tail())
    assert first is not None
    assert queue.offer(_tail()) == first
    finisher.release.set()
    await _until(lambda: _state(queue, first) == "done")
    assert queue.offer(_tail()) not in (None, first)


async def _finish(
    finisher: _HeldFinisher,
) -> tuple[MenuImprovementQueue, str, Metrics]:
    metrics = Metrics()
    queue = _queue(finisher, metrics)
    queue.start()
    finisher.release.set()
    job_id = queue.offer(_tail())
    assert job_id is not None
    await _until(lambda: _state(queue, job_id) in ("done", "failed"))
    return queue, job_id, metrics


async def test_dishes_that_could_not_be_judged_keep_the_first_verdicts() -> None:
    queue, job_id, metrics = await _finish(_HeldFinisher(None))
    status = queue.status(job_id)
    assert status is not None
    assert (status.state, status.kept_first, status.result) == ("done", True, None)
    counts = metrics.snapshot()["menu_improvements"]
    assert (counts["finished"], counts["kept_first"]) == (1, 1)
    await queue.aclose()


async def test_a_finisher_that_raises_fails_the_job_and_drops_the_menu(
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.DEBUG, logger="ketoclub")
    queue, job_id, metrics = await _finish(_HeldFinisher(RuntimeError("boom dish")))
    status = queue.status(job_id)
    assert status is not None
    assert (status.state, status.kept_first, status.result) == ("failed", None, None)
    assert queue.held() == 0
    assert metrics.snapshot()["menu_improvements"]["failed"] == 1
    assert "cause=RuntimeError" in caplog.text
    assert "boom dish" not in caplog.text
    assert job_id not in caplog.text
    await queue.aclose()


async def test_a_job_past_its_time_is_failed_and_asked_to_stop() -> None:
    finisher = _HeldFinisher(_JUDGED)
    metrics = Metrics()
    queue = _queue(finisher, metrics, job_timeout_seconds=0.05)
    queue.start()
    job_id = queue.offer(_tail())
    assert job_id is not None
    await _until(lambda: _state(queue, job_id) == "failed")
    assert finisher.stopped.is_set()
    assert queue.held() == 0
    assert metrics.snapshot()["menu_improvements"]["failed"] == 1
    await queue.aclose()


async def test_closing_the_queue_stops_a_running_job() -> None:
    finisher = _HeldFinisher(_JUDGED)
    queue = _queue(finisher)
    queue.start()
    job_id = queue.offer(_tail())
    assert job_id is not None
    await _until(finisher.started.is_set)
    await queue.aclose()
    await _until(finisher.stopped.is_set)
    assert queue.status(job_id) is None


# --- ids and expiry ------------------------------------------------------------


async def test_ids_are_long_random_and_distinct(held: _Held) -> None:
    queue, _, _ = held
    ids = {queue.offer(_tail(str(n))) for n in range(5)}
    assert len(ids) == 5
    assert all(job_id is not None and len(job_id) >= 32 for job_id in ids)
    assert queue.status("no-such-job") is None


async def test_a_finished_job_expires_after_the_keep_time() -> None:
    clock = _Clock()
    finisher = _HeldFinisher(_JUDGED)
    finisher.release.set()
    queue = _queue(finisher, keep_seconds=100.0, clock=clock)
    queue.start()
    job_id = queue.offer(_tail())
    assert job_id is not None
    await _until(lambda: _state(queue, job_id) == "done")

    clock.now += 99.0
    assert _state(queue, job_id) == "done"
    clock.now += 1.0
    assert queue.status(job_id) is None
    assert queue._jobs == {}
    await queue.aclose()


async def test_a_queued_or_running_job_never_expires(held: _Held) -> None:
    queue, finisher, _ = held
    clock = _Clock()
    queue._clock = clock
    running, waiting = queue.offer(_tail("a")), queue.offer(_tail("b"))
    assert running is not None and waiting is not None
    await _until(finisher.started.is_set)
    clock.now += 1_000_000.0
    assert _state(queue, running) == "running"
    assert _state(queue, waiting) == "queued"


def test_an_unknown_outcome_adds_no_key() -> None:
    metrics = Metrics()
    metrics.count_improvement("someone's install id")
    assert set(metrics.snapshot()["menu_improvements"]) == {
        "queued",
        "queue_full",
        "finished",
        "failed",
        "kept_first",
    }
