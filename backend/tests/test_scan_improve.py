"""Tests for the scan improvement queue and its replace rule (#567).

The improver is :class:`tests.scan_improve_support.HeldImprover`, which
reads a page only when the test releases it, so every state can be seen.
No page is read: the pages are invented bytes.
"""

import asyncio
import logging
from collections.abc import AsyncIterator, Callable

import pytest
from pydantic import ValidationError

from app.config import Settings
from app.services.metrics import Metrics
from app.services.scan_improve import (
    ImprovementQueue,
    ImproveProgress,
    ScanPageInput,
    configured_improver,
    replaces_first,
)
from app.services.surya_improver import BackgroundClassifier, SuryaImprover
from app.services.surya_server import surya_reader
from tests.scan_improve_support import (
    OPTIONS,
    HeldImprover,
    improved_of,
    menu_of,
)

_FIRST = menu_of(("Grilled salmon", "Lemon butter"), ("Ribeye", ""))
_BETTER = improved_of(
    ("Grilled salmon", "Lemon butter"), ("Ribeye", "Chimichurri, greens")
)
_WORSE = improved_of(("Grilled salmon", ""), ("Ribeye", ""))
_PAGES = (
    ScanPageInput(1, b"photo-one", improve=True),
    ScanPageInput(2, b"text-layer-pdf", improve=False),
    ScanPageInput(3, b"photo-two", improve=True),
)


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


_SURYA_URL = "http://127.0.0.1:8094"
"""Where the settings say a Surya server answers; surya refuses to start
without one (#564). No test here sends it a request."""


def _queue(
    improver: HeldImprover | None,
    metrics: Metrics | None = None,
    **overrides: object,
) -> ImprovementQueue:
    fields: dict[str, object] = {
        "enabled": True,
        "workers": 1,
        "max_queue": 5,
        "job_timeout_seconds": 30.0,
        "keep_seconds": 86400.0,
    }
    fields.update(overrides)
    return ImprovementQueue(improver, metrics or Metrics(), **fields)  # type: ignore[arg-type]


@pytest.fixture
async def held() -> AsyncIterator[tuple[ImprovementQueue, HeldImprover, Metrics]]:
    improver = HeldImprover(_BETTER)
    metrics = Metrics()
    queue = _queue(improver, metrics)
    queue.start()
    yield queue, improver, metrics
    improver.release_page(10)
    await queue.aclose()


# --- the replace rule ------------------------------------------------------------


def test_more_dishes_with_a_description_replace_the_first() -> None:
    assert replaces_first(_FIRST, _BETTER.menu)


def test_as_many_dishes_with_a_description_replace_the_first() -> None:
    same = menu_of(("Salmon", "Butter"), ("Steak", ""), ("Salad", ""))
    assert replaces_first(_FIRST, same)


def test_fewer_dishes_with_a_description_keep_the_first() -> None:
    assert not replaces_first(_FIRST, _WORSE.menu)


def test_names_alone_count_for_nothing() -> None:
    many_names = menu_of(*((f"Dish {n}", "") for n in range(10)))
    assert not replaces_first(_FIRST, many_names)


def test_a_price_counts_as_a_description_does() -> None:
    category = _WORSE.menu.categories[0]
    dish = category.dishes[0].model_copy(update={"price": 68.0})
    priced = _WORSE.menu.model_copy(
        update={
            "categories": [
                category.model_copy(update={"dishes": [dish, *category.dishes[1:]]})
            ]
        }
    )
    assert replaces_first(_FIRST, priced)


def test_a_blank_description_counts_for_nothing() -> None:
    blank = menu_of(("Salmon", "   "), ("Steak", ""))
    assert not replaces_first(_FIRST, blank)


# --- on and off -------------------------------------------------------------------


def test_the_default_settings_are_off() -> None:
    settings = Settings(DATABASE_URL="sqlite:///:memory:")
    assert settings.SCAN_PHOTO_READER == "tesseract"
    assert settings.SCAN_IMPROVE_WORKERS == 1
    assert settings.SCAN_IMPROVE_RESULT_TTL_SECONDS == 86400
    queue = ImprovementQueue.from_settings(settings, HeldImprover(None), Metrics())
    assert not queue.enabled


def test_surya_with_an_improver_is_on_and_without_one_is_off() -> None:
    settings = Settings(
        DATABASE_URL="sqlite:///:memory:",
        SCAN_PHOTO_READER="surya",
        SURYA_SERVER_URL=_SURYA_URL,
    )
    assert ImprovementQueue.from_settings(
        settings, HeldImprover(None), Metrics()
    ).enabled
    assert not ImprovementQueue.from_settings(settings, None, Metrics()).enabled


def test_the_default_configures_no_improver() -> None:
    settings = Settings(DATABASE_URL="sqlite:///:memory:")
    reader = surya_reader(
        Settings(
            DATABASE_URL="sqlite:///:memory:",
            SCAN_PHOTO_READER="surya",
            SURYA_SERVER_URL=_SURYA_URL,
        ),
        None,
    )
    classifier = BackgroundClassifier(object())
    # Off: no improver, even with a reader at hand.
    assert configured_improver(settings, reader, classifier) is None


def test_surya_configures_the_surya_improver() -> None:
    settings = Settings(
        DATABASE_URL="sqlite:///:memory:",
        SCAN_PHOTO_READER="surya",
        SURYA_SERVER_URL=_SURYA_URL,
        SCAN_WORD_FIX=True,
    )
    reader = surya_reader(settings, None)
    classifier = BackgroundClassifier(object())
    improver = configured_improver(settings, reader, classifier)
    assert isinstance(improver, SuryaImprover)
    assert improver.reader is reader
    assert improver.classifier is classifier
    assert improver.word_fix
    # No reader: nothing to improve with.
    assert configured_improver(settings, None, classifier) is None


def test_an_unknown_photo_reader_fails_at_startup() -> None:
    with pytest.raises(ValidationError, match="SCAN_PHOTO_READER"):
        Settings(DATABASE_URL="sqlite:///:memory:", SCAN_PHOTO_READER="chandra")


async def test_an_off_queue_takes_nothing_and_starts_no_worker() -> None:
    improver = HeldImprover(_BETTER)
    queue = _queue(improver, enabled=False)
    queue.start()
    assert queue.submit(_PAGES, OPTIONS, _FIRST) is None
    assert queue.held_pages() == 0
    await queue.aclose()
    assert improver.calls == []


async def test_a_queue_not_started_takes_nothing() -> None:
    queue = _queue(HeldImprover(_BETTER))
    assert queue.submit(_PAGES, OPTIONS, _FIRST) is None


async def test_a_scan_with_no_page_to_improve_is_not_queued(
    held: tuple[ImprovementQueue, HeldImprover, Metrics],
) -> None:
    queue, _, metrics = held
    text_only = [ScanPageInput(1, b"pdf", improve=False)]
    assert queue.submit(text_only, OPTIONS, _FIRST) is None
    assert metrics.snapshot()["scan_improvements"]["queued"] == 0


# --- the states ---------------------------------------------------------------------


async def test_a_job_moves_through_its_states_in_order(
    held: tuple[ImprovementQueue, HeldImprover, Metrics],
) -> None:
    queue, improver, metrics = held
    first = queue.submit(_PAGES, OPTIONS, _FIRST)
    second = queue.submit(_PAGES, OPTIONS, _FIRST)
    assert first is not None and second is not None

    await _until(lambda: improver.started.is_set())
    running = queue.status(first)
    assert running is not None
    assert (running.state, running.pages_done, running.pages_total) == (
        "running",
        0,
        2,
    )
    waiting = queue.status(second)
    assert waiting is not None
    assert (waiting.state, waiting.pages_done, waiting.pages_total) == (
        "queued",
        0,
        2,
    )
    assert waiting.kept_first is None and waiting.result is None

    improver.release_page()
    await _until(lambda: _done(queue, first) == 1)
    still = queue.status(first)
    assert still is not None and still.state == "running"

    improver.release_page()
    await _until(lambda: _state(queue, first) == "done")
    done = queue.status(first)
    assert done is not None
    assert (done.pages_done, done.pages_total, done.kept_first) == (2, 2, False)
    assert done.result == _BETTER
    # The improver was given every page, the text-layer one marked as such.
    assert improver.calls[0] == _PAGES
    assert improver.options[0] == OPTIONS

    await _until(lambda: _state(queue, second) == "running")
    snapshot = metrics.snapshot()["scan_improvements"]
    assert snapshot["queued"] == 2
    assert snapshot["finished"] == 1
    assert snapshot["kept_first"] == 0
    assert snapshot["page_seconds"]["count"] == 2


def _state(queue: ImprovementQueue, job_id: str) -> str | None:
    status = queue.status(job_id)
    return None if status is None else status.state


def _done(queue: ImprovementQueue, job_id: str) -> int:
    status = queue.status(job_id)
    return -1 if status is None else status.pages_done


async def test_page_bytes_are_held_only_while_a_job_is_queued_or_running(
    held: tuple[ImprovementQueue, HeldImprover, Metrics],
) -> None:
    queue, improver, _ = held
    job_id = queue.submit(_PAGES, OPTIONS, _FIRST)
    assert job_id is not None
    assert queue.held_pages() == 1
    await _until(lambda: improver.started.is_set())
    assert queue.held_pages() == 1

    improver.release_page(2)
    await _until(lambda: _state(queue, job_id) == "done")
    assert queue.held_pages() == 0
    job = queue._jobs[job_id]
    # The work and the replace rule held the pages and the first reading.
    assert job.work is None and job.replaces is None


async def test_a_full_queue_answers_no_id(
    held: tuple[ImprovementQueue, HeldImprover, Metrics],
) -> None:
    queue, improver, metrics = held
    queue._max_queue = 1
    running = queue.submit(_PAGES, OPTIONS, _FIRST)
    await _until(lambda: improver.started.is_set())
    waiting = queue.submit(_PAGES, OPTIONS, _FIRST)
    assert running is not None and waiting is not None

    assert queue.submit(_PAGES, OPTIONS, _FIRST) is None
    snapshot = metrics.snapshot()["scan_improvements"]
    assert snapshot["queue_full"] == 1
    assert snapshot["queued"] == 2
    assert queue.held_pages() == 2


async def test_no_queue_at_all_answers_no_id() -> None:
    queue = _queue(HeldImprover(_BETTER), max_queue=0)
    queue.start()
    assert queue.submit(_PAGES, OPTIONS, _FIRST) is None
    await queue.aclose()


# --- how a job ends ------------------------------------------------------------------


async def _finish(
    improver: HeldImprover, **overrides: object
) -> tuple[ImprovementQueue, str, Metrics]:
    metrics = Metrics()
    queue = _queue(improver, metrics, **overrides)
    queue.start()
    job_id = queue.submit(_PAGES, OPTIONS, _FIRST)
    assert job_id is not None
    improver.release_page(2)
    await _until(lambda: _state(queue, job_id) in ("done", "failed"))
    return queue, job_id, metrics


async def test_a_worse_reading_keeps_the_first() -> None:
    queue, job_id, metrics = await _finish(HeldImprover(_WORSE))
    status = queue.status(job_id)
    assert status is not None
    assert (status.state, status.kept_first, status.result) == ("done", True, None)
    snapshot = metrics.snapshot()["scan_improvements"]
    assert (snapshot["finished"], snapshot["kept_first"]) == (1, 1)
    await queue.aclose()


async def test_no_better_reading_keeps_the_first() -> None:
    queue, job_id, _ = await _finish(HeldImprover(None))
    status = queue.status(job_id)
    assert status is not None
    assert (status.state, status.kept_first, status.result) == ("done", True, None)
    await queue.aclose()


async def test_an_improver_that_raises_fails_the_job_and_drops_the_pages(
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.DEBUG, logger="ketoclub")
    queue, job_id, metrics = await _finish(HeldImprover(RuntimeError("boom page")))
    status = queue.status(job_id)
    assert status is not None
    assert (status.state, status.pages_done, status.kept_first) == ("failed", 2, None)
    assert queue.held_pages() == 0
    assert metrics.snapshot()["scan_improvements"]["failed"] == 1
    assert "cause=RuntimeError" in caplog.text
    assert "boom page" not in caplog.text
    assert job_id not in caplog.text
    await queue.aclose()


async def test_a_job_past_its_time_is_failed_and_the_improver_asked_to_stop() -> None:
    improver = HeldImprover(_BETTER)
    metrics = Metrics()
    queue = _queue(improver, metrics, job_timeout_seconds=0.05)
    queue.start()
    job_id = queue.submit(_PAGES, OPTIONS, _FIRST)
    assert job_id is not None
    await _until(lambda: _state(queue, job_id) == "failed")
    assert improver.stopped.is_set()
    assert queue.held_pages() == 0
    assert metrics.snapshot()["scan_improvements"]["failed"] == 1
    await queue.aclose()


async def test_closing_the_queue_stops_a_running_improver() -> None:
    improver = HeldImprover(_BETTER)
    queue = _queue(improver)
    queue.start()
    job_id = queue.submit(_PAGES, OPTIONS, _FIRST)
    assert job_id is not None
    await _until(lambda: improver.started.is_set())
    await queue.aclose()
    await _until(lambda: improver.stopped.is_set())
    assert queue.status(job_id) is None


# --- ids and expiry ------------------------------------------------------------


async def test_an_unknown_id_is_none(
    held: tuple[ImprovementQueue, HeldImprover, Metrics],
) -> None:
    queue, _, _ = held
    assert queue.status("no-such-job") is None


async def test_ids_are_long_random_and_distinct(
    held: tuple[ImprovementQueue, HeldImprover, Metrics],
) -> None:
    queue, _, _ = held
    ids = {queue.submit(_PAGES, OPTIONS, _FIRST) for _ in range(5)}
    assert None not in ids
    assert len(ids) == 5
    for job_id in ids:
        assert job_id is not None and len(job_id) >= 32


async def test_a_finished_job_expires_after_the_keep_time() -> None:
    clock = _Clock()
    improver = HeldImprover(_BETTER)
    queue = ImprovementQueue(
        improver, Metrics(), enabled=True, keep_seconds=100.0, clock=clock
    )
    queue.start()
    job_id = queue.submit(_PAGES, OPTIONS, _FIRST)
    assert job_id is not None
    improver.release_page(2)
    await _until(lambda: _state(queue, job_id) == "done")

    clock.now += 99.0
    assert _state(queue, job_id) == "done"
    clock.now += 1.0
    assert queue.status(job_id) is None
    assert queue._jobs == {}
    await queue.aclose()


async def test_a_queued_job_never_expires() -> None:
    clock = _Clock()
    improver = HeldImprover(_BETTER)
    queue = ImprovementQueue(
        improver, Metrics(), enabled=True, keep_seconds=1.0, clock=clock
    )
    queue.start()
    running = queue.submit(_PAGES, OPTIONS, _FIRST)
    waiting = queue.submit(_PAGES, OPTIONS, _FIRST)
    assert running is not None and waiting is not None
    await _until(lambda: improver.started.is_set())
    clock.now += 10_000.0
    assert _state(queue, running) == "running"
    assert _state(queue, waiting) == "queued"
    improver.release_page(10)
    await queue.aclose()


# --- progress ------------------------------------------------------------------


def test_progress_times_each_page() -> None:
    clock = _Clock()
    progress = ImproveProgress(clock)
    clock.now += 200.0
    progress.page_done()
    clock.now += 350.0
    progress.page_done()
    assert progress.pages_done == 2
    assert progress.page_seconds == [200.0, 350.0]
    assert not progress.stop_requested
    progress.request_stop()
    assert progress.stop_requested


def test_page_seconds_land_in_their_buckets() -> None:
    metrics = Metrics()
    for seconds in (9.0, 200.0, 490.0, 900.0, float("nan"), -1.0):
        metrics.observe_improved_page(seconds)
    histogram = metrics.snapshot()["scan_improvements"]["page_seconds"]
    assert histogram["count"] == 4
    assert histogram["sum"] == 9.0 + 200.0 + 490.0 + 900.0
    assert histogram["buckets"]["10"] == 1
    assert histogram["buckets"]["300"] == 1
    assert histogram["buckets"]["600"] == 1
    assert histogram["buckets"]["+Inf"] == 1


def test_an_unknown_outcome_adds_no_key() -> None:
    metrics = Metrics()
    metrics.count_improvement("someone's install id")
    assert set(metrics.snapshot()["scan_improvements"]) == {
        "queued",
        "queue_full",
        "finished",
        "failed",
        "kept_first",
        "page_seconds",
    }
