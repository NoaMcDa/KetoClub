"""A scan's place in line and its time (#764, #769): how many wait, how
long, and what a client that has gone leaves behind."""

import asyncio
import json
import random
import threading
import time
import tracemalloc
from collections.abc import AsyncIterator
from typing import Any, cast

import httpx
import pytest

from app.errors import BackendError
from app.main import create_app
from app.reading.budget import ReadBudget
from app.reading.reader import Reading
from app.services import scan
from app.services.scan import ClientGone, ScanReader, ScanSlots
from tests.analysis_support import HEADERS, settings
from tests.reading_support import png
from tests.test_scan_route import _MENU_PDF, _b64

_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}


class _HeldReader:
    """A page reader that reads until it is let go or its budget is spent."""

    def __init__(self) -> None:
        self.go = threading.Event()
        self.reads = 0
        self.stopped = 0

    def read(self, pages: Any, budget: ReadBudget) -> Reading:
        self.reads += 1
        while not self.go.wait(0.01):
            if budget.spent():
                self.stopped += 1
                return Reading((), timed_out=len(pages))
        return Reading(())


def _reader(held: Any, slots: ScanSlots, **fields: Any) -> ScanReader:
    values: dict[str, Any] = {"max_wait_seconds": 30.0, "deadline_seconds": 60.0}
    return ScanReader(reader=held, slots=slots, **(values | fields))


def _read(reader: ScanReader) -> "asyncio.Task[Any]":
    return asyncio.ensure_future(
        reader.read([b"page"], fetched_at="2026-12-22T10:00:00.000Z")
    )


@pytest.fixture(autouse=True)
def _quick(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(scan, "GONE_POLL_SECONDS", 0.02)
    monkeypatch.setattr(scan, "ROOM_SECONDS", 0.1)
    monkeypatch.setattr(scan, "ROOM_POLL_SECONDS", 0.01)


def test_one_scan_too_many_is_busy_and_the_rest_are_read() -> None:
    async def run() -> None:
        held, slots = _HeldReader(), ScanSlots(reads=1, waiting=2)
        three = [_read(_reader(held, slots)) for _ in range(3)]
        await asyncio.sleep(0.05)
        with pytest.raises(BackendError) as raised:
            await _read(_reader(held, slots))
        assert (raised.value.status_code, raised.value.reason) == (503, "busy")
        assert held.reads == 1
        held.go.set()
        await asyncio.gather(*three)
        assert held.reads == 3
        await _read(_reader(held, slots))  # Every place was given back.

    asyncio.run(run())


def test_a_scan_that_waited_long_enough_is_busy() -> None:
    async def run() -> None:
        held, slots = _HeldReader(), ScanSlots(reads=1, waiting=2)
        first = _read(_reader(held, slots))
        await asyncio.sleep(0.05)
        with pytest.raises(BackendError) as raised:
            await _read(_reader(held, slots, max_wait_seconds=0.1))
        assert raised.value.reason == "busy"
        held.go.set()
        await first

    asyncio.run(run())


def test_a_client_that_has_gone_is_not_read_and_a_running_read_stops() -> None:
    async def run() -> None:
        held, slots = _HeldReader(), ScanSlots(reads=1, waiting=2)
        left = False

        async def gone() -> bool:
            return left

        running = _read(_reader(held, slots, gone=gone))
        waiting = _read(_reader(held, slots, gone=gone))
        await asyncio.sleep(0.05)
        left = True
        results = await asyncio.gather(running, waiting, return_exceptions=True)
        assert [type(result) for result in results] == [ClientGone, ClientGone]
        assert (held.reads, held.stopped) == (1, 1)
        held.go.set()
        await _read(_reader(held, slots))

    asyncio.run(run())


def test_the_model_is_let_go_too_when_the_client_has_gone() -> None:
    """A photograph being copied (D107) does not hold the reader's place."""

    class Photos:
        ended = ""

        async def copy(self, *_: Any) -> Any:
            try:
                await asyncio.sleep(30)
            except asyncio.CancelledError:
                self.ended = "cancelled"
                raise

    async def run() -> None:
        held, slots, photos = _HeldReader(), ScanSlots(reads=1, waiting=0), Photos()
        held.go.set()  # Tesseract is done at once.
        left = False

        async def gone() -> bool:
            return left

        async def read(reader: ScanReader) -> Any:
            return await reader.read(
                [b"page"],
                fetched_at="2026-12-22T10:00:00.000Z",
                photos=cast(Any, photos),
            )

        running = asyncio.ensure_future(read(_reader(held, slots, gone=gone)))
        await asyncio.sleep(0.05)
        left = True
        with pytest.raises(ClientGone):
            await running
        assert photos.ended == "cancelled"

        # And when the request itself is cancelled.
        photos.ended, left = "", False
        running = asyncio.ensure_future(read(_reader(held, slots, gone=gone)))
        await asyncio.sleep(0.05)
        running.cancel()
        with pytest.raises(asyncio.CancelledError):
            await running
        assert photos.ended == "cancelled"
        await _read(_reader(held, slots))

    asyncio.run(run())


def test_the_reader_is_free_while_a_model_copies() -> None:
    """The next scan is read meanwhile (D107)."""

    class Photos:
        def __init__(self) -> None:
            self.asked, self.answer = asyncio.Event(), asyncio.Event()

        async def copy(self, *_: Any) -> Any:
            self.asked.set()
            await self.answer.wait()
            return {}

    async def run() -> None:
        held, slots, photos = _HeldReader(), ScanSlots(reads=1, waiting=1), Photos()
        held.go.set()
        copying = asyncio.ensure_future(
            _reader(held, slots).read(
                [b"page"],
                fetched_at="2026-12-22T10:00:00.000Z",
                photos=cast(Any, photos),
            )
        )
        await asyncio.wait_for(photos.asked.wait(), 5)
        await asyncio.wait_for(_read(_reader(held, slots)), 5)
        assert not copying.done()
        photos.answer.set()
        await copying

    asyncio.run(run())


def test_the_deadline_counts_the_wait() -> None:
    async def run() -> None:
        held, slots = _HeldReader(), ScanSlots(reads=1, waiting=1)
        first = _read(_reader(held, slots, deadline_seconds=0.3))
        second = _read(_reader(held, slots, deadline_seconds=0.6))
        started = time.monotonic()
        read = await second
        assert time.monotonic() - started < 5
        assert (read.reading.timed_out, read.menu) == (1, None)
        await first
        assert held.stopped == 2

    asyncio.run(run())


def _body(*pages: tuple[str, bytes]) -> bytes:
    return json.dumps(
        {
            "pages": [{"mimeType": mime, "data": _b64(data)} for mime, data in pages],
            "options": _OPTIONS,
        }
    ).encode()


def test_the_route_sees_that_its_client_has_gone() -> None:
    """The whole app, middlewares included: ``BaseHTTPMiddleware`` hid the
    disconnect from the route."""
    held = _HeldReader()
    app = create_app(settings=settings())
    app.state.page_reader = held
    body = _body(("application/pdf", _MENU_PDF))
    statuses: list[int] = []

    async def run() -> None:
        left = asyncio.Event()
        messages = [{"type": "http.request", "body": body, "more_body": False}]

        async def receive() -> dict[str, Any]:
            if messages:
                return messages.pop()
            await left.wait()
            return {"type": "http.disconnect"}

        async def send(message: Any) -> None:
            if message["type"] == "http.response.start":
                statuses.append(message["status"])

        headers = {**HEADERS, "host": "testserver", "content-type": "application/json"}
        scope = {
            "type": "http",
            "asgi": {"version": "3.0"},
            "http_version": "1.1",
            "method": "POST",
            "scheme": "http",
            "path": "/v1/scan",
            "raw_path": b"/v1/scan",
            "query_string": b"",
            "root_path": "",
            "headers": [
                (name.lower().encode(), value.encode())
                for name, value in headers.items()
            ],
            "client": ("203.0.113.7", 1),
            "server": ("testserver", 80),
        }
        async with app.router.lifespan_context(app):
            call = asyncio.ensure_future(app(scope, receive, send))
            while not held.reads:
                await asyncio.sleep(0.01)
            left.set()
            await asyncio.wait_for(call, 10)

    asyncio.run(run())

    assert held.stopped == 1
    assert statuses == [499]


def test_a_scan_out_of_time_with_no_dish_is_a_timeout() -> None:
    async def run() -> httpx.Response:
        app = create_app(settings=settings(SCAN_DEADLINE_SECONDS=0.1))
        app.state.page_reader = _HeldReader()
        transport = httpx.ASGITransport(app)
        async with (
            app.router.lifespan_context(app),
            httpx.AsyncClient(transport=transport, base_url="http://testserver") as c,
        ):
            page = ("image/png", png(300, 420))
            headers = {**HEADERS, "content-type": "application/json"}
            return await c.post("/v1/scan", content=_body(page), headers=headers)

    response = asyncio.run(run())

    assert response.status_code == 504
    assert response.json() == {"reason": "timeout", "status_code": 504}


def test_a_scan_being_read_holds_its_decoded_pages_alone() -> None:
    """Neither the body nor its base64, each a third larger again (#769)."""
    page = b"\x89PNG\r\n\x1a\n" + random.Random(1).randbytes(2 * 1024 * 1024)
    body = _body(("image/png", page))
    held: list[int] = []

    class Reader:
        def read(self, pages: Any, budget: ReadBudget) -> Reading:
            held.append(tracemalloc.get_traced_memory()[0])
            return Reading(())

    async def chunks() -> AsyncIterator[bytes]:
        for start in range(0, len(body), 65536):
            yield body[start : start + 65536]

    async def run() -> None:
        app = create_app(settings=settings())
        app.state.page_reader = Reader()
        transport = httpx.ASGITransport(app)
        async with (
            app.router.lifespan_context(app),
            httpx.AsyncClient(transport=transport, base_url="http://testserver") as c,
        ):
            headers = {**HEADERS, "content-type": "application/json"}
            tracemalloc.start()
            try:
                await c.post("/v1/scan", content=chunks(), headers=headers)
            finally:
                tracemalloc.stop()

    asyncio.run(run())

    assert len(held) == 1
    assert held[0] < 1.5 * len(page)
