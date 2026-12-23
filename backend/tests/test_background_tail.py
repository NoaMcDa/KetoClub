"""Tests for the second pass run from a worker thread
(:mod:`app.services.background_tail`, D38), and for keeping its job's id out
of every log line."""

import asyncio
import logging
from typing import Any

import pytest

from app.services import keton_classify
from app.services.background_tail import BackgroundTail
from app.services.request_logging import _ACCESS_REDACTOR, redacted_path
from app.services.scan_improve import ImproveProgress
from tests.analysis_support import HEADERS, client, settings


async def test_an_idle_slot_is_never_taken_from_a_waiting_live_request() -> None:
    slots = asyncio.Semaphore(1)
    order: list[str] = []
    await slots.acquire()  # a live inference running

    async def live() -> None:
        await slots.acquire()
        order.append("live")
        await asyncio.sleep(0.05)
        slots.release()

    async def background() -> None:
        await keton_classify.slot_when_idle(slots, poll_seconds=0.001)
        order.append("background")
        slots.release()

    waiting_background = asyncio.create_task(background())
    await asyncio.sleep(0.01)  # the background job waits first...
    waiting_live = asyncio.create_task(live())
    await asyncio.sleep(0.01)  # ...then a live request comes
    slots.release()
    await asyncio.gather(waiting_background, waiting_live)
    assert order == ["live", "background"]


async def test_judging_is_cancelled_when_the_job_stops(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    cancelled = asyncio.Event()

    async def never(self: BackgroundTail, tail: Any) -> None:
        try:
            await asyncio.Event().wait()
        finally:
            cancelled.set()

    monkeypatch.setattr(BackgroundTail, "_finish_tail", never)
    judge = BackgroundTail(object())
    judge.bind(asyncio.get_running_loop())
    progress = ImproveProgress()
    answer = asyncio.create_task(asyncio.to_thread(judge.finish_tail, Any, progress))
    await asyncio.sleep(0.05)
    assert not answer.done()
    progress.request_stop()
    assert await answer is None
    await asyncio.wait_for(cancelled.wait(), 5)


def test_judging_with_no_loop_bound_raises() -> None:
    tail: Any = object()
    with pytest.raises(RuntimeError):
        BackgroundTail(object()).finish_tail(tail, ImproveProgress())


# --- the job id is never logged ----------------------------------------------------


def test_the_job_id_is_redacted_from_paths() -> None:
    assert redacted_path("/v1/scan/improvements/abcDEF_123") == (
        "/v1/scan/improvements/{id}"
    )
    assert redacted_path("/v1/scan/improvements/") == "/v1/scan/improvements/"
    assert redacted_path("/v1/scan") == "/v1/scan"


def test_uvicorn_s_access_line_is_redacted() -> None:
    record = logging.LogRecord(
        "uvicorn.access",
        logging.INFO,
        __file__,
        1,
        '%s - "%s %s HTTP/%s" %d',
        ("127.0.0.1:5000", "GET", "/v1/scan/improvements/secret-id", "1.1", 200),
        None,
    )
    assert _ACCESS_REDACTOR.filter(record)
    assert "secret-id" not in record.getMessage()
    assert "/v1/scan/improvements/{id}" in record.getMessage()
    # Nor the client's address (D52).
    assert "127.0.0.1" not in record.getMessage()
    assert record.getMessage().startswith('- - "GET')


def test_uvicorn_s_access_line_has_no_query() -> None:
    record = logging.LogRecord(
        "uvicorn.access",
        logging.INFO,
        __file__,
        1,
        '%s - "%s %s HTTP/%s" %d',
        ("10.0.0.1:1", "GET", "/v1/restaurants?bbox=34.7,32.0,34.9,32.2", "1.1", 200),
        None,
    )
    assert _ACCESS_REDACTOR.filter(record)
    assert record.getMessage() == '- - "GET /v1/restaurants HTTP/1.1" 200'


def test_a_status_poll_logs_no_job_id(caplog: pytest.LogCaptureFixture) -> None:
    caplog.set_level(logging.INFO)
    with client(settings()) as test_client:
        test_client.get("/v1/scan/improvements/a-secret-job-id", headers=HEADERS)
    server = "\n".join(
        record.getMessage()
        for record in caplog.records
        if record.name.startswith("ketoclub")
    )
    assert "a-secret-job-id" not in server
    assert "route=/v1/scan/improvements/{id}" in server
