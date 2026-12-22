"""The photo pipeline joined (#561): ``POST /v1/scan`` answers with
Tesseract's reading, a background job reads the readable photographs again
with Surya, structures them by position (#569), classifies the menu with
Keton from the worker thread, and ``GET /v1/scan/improvements/{id}``
answers the result.

Surya is a fake server (respx, as ``test_reading_surya.py``), Tesseract the
stand-in runner of ``tests/reading_support.py`` and Keton the fake runtime
of ``test_classify_keton.py``. Every line read is invented.
"""

import asyncio
import base64
import logging
import time
from collections.abc import Iterator, Sequence
from contextlib import contextmanager
from typing import Any, cast

import httpx
import pytest
import respx
from fastapi.testclient import TestClient

from app.db import build_engine
from app.keto.models import AnalysisOptionsSnapshot, Menu
from app.main import create_app
from app.model.runtime_state import ModelReady
from app.models import Base
from app.reading.readable import Readability
from app.reading.reader import PageReader
from app.reading.structure import ReadDish
from app.reading.surya import SuryaCounters, SuryaRead
from app.reading.surya_blocks import SuryaBlock, SuryaPage
from app.reading.tesseract import Tesseract
from app.schemas import ScannedMenuResponse
from app.services import keton_classify, surya_improver
from app.services.classify import ClassifyContext, classify
from app.services.metrics import Metrics
from app.services.prediction_log import NULL_PREDICTION_LOG
from app.services.rate_limit import RateLimiter
from app.services.request_logging import _ACCESS_REDACTOR, redacted_path
from app.services.scan_improve import ImproveProgress, ScanPageInput
from app.services.surya_improver import BackgroundClassifier, SuryaImprover
from app.store.sql import SqlAnalysisCache
from tests.analysis_support import HEADERS, INSTALL_ID, settings
from tests.reading_support import FakeTesseract, TextLine, ocr_line, png, text_pdf, tsv
from tests.scan_improve_support import menu_of
from tests.test_classify_keton import FakeRuntime
from tests.test_reading_surya import completion

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_SERVER = "http://surya.test:8094"
_COMPLETIONS = f"{_SERVER}/v1/chat/completions"
_SCAN = "/v1/scan"
_STATUS = "/v1/scan/improvements/"
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}

# Tesseract's first reading. Six sure words: the gate calls it readable.
_READABLE = tsv(
    [
        *ocr_line("Grilled salmon", 60, 120, 1),
        *ocr_line("Lemon butter, green beans", 60, 160, 2),
    ]
)
# Two words on a small photo: the gate calls it too small.
_TOO_SMALL = tsv([*ocr_line("Smash burger", 60, 120, 1)])

# What the fake Surya reads on a readable page: two dishes, each a name
# block with its price, then its description block below it.
_SURYA_PAGE = (
    "<|Section-Header|><|100|><|40|><|900|><|90|><h2>Mains</h2>"
    "<|Text|><|100|><|120|><|900|><|160|><p>Grilled salmon 68</p>"
    "<|Text|><|100|><|170|><|900|><|210|><p>Lemon butter, green beans</p>"
    "<|Text|><|100|><|260|><|900|><|300|><p>Roast chicken 59</p>"
    "<|Text|><|100|><|310|><|900|><|350|><p>Garlic, thyme, roasted peppers</p>"
    "<|im_end!>"
)


def _b64(data: bytes) -> str:
    return base64.b64encode(data).decode("ascii")


_PHOTO = {"mimeType": "image/png", "data": _b64(png(300, 420))}
_OTHER_PHOTO = {"mimeType": "image/png", "data": _b64(png(300, 420, value=250))}
_TEXT_PDF = {
    "mimeType": "application/pdf",
    "data": _b64(
        text_pdf(
            [
                [
                    TextLine("Caesar salad", 72, 100, bold=True),
                    TextLine("Romaine, parmesan, anchovies", 72, 116),
                ]
            ]
        )
    ),
}


@pytest.fixture
def surya() -> Iterator[respx.MockRouter]:
    """The fake Surya server; each test adds its route."""
    with respx.mock(assert_all_called=False) as router:
        yield router


@contextmanager
def _client(
    tesseract_answers: Sequence[str], **overrides: object
) -> Iterator[TestClient]:
    """The app with Surya on, a fake Tesseract answering
    ``tesseract_answers`` in order, and Keton's fake runtime loaded."""
    fields: dict[str, object] = {
        "SCAN_PHOTO_READER": "surya",
        "SURYA_SERVER_URL": _SERVER,
        "CLASSIFIER_ENGINE": "keton",
        # The tests poll far faster than the app's every 20 s.
        "SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE": 100_000,
    }
    fields.update(overrides)
    app = create_app(settings=settings(**fields))
    app.state.page_reader = PageReader(
        tesseract=Tesseract("tesseract"), runner=FakeTesseract(list(tesseract_answers))
    )
    with TestClient(app) as test_client:
        app.state.keton = ModelReady(cast(Any, FakeRuntime()))
        yield test_client


def _scan(test_client: TestClient, pages: list[dict[str, str]]) -> Any:
    response = test_client.post(
        _SCAN, json={"pages": pages, "options": _OPTIONS}, headers=HEADERS
    )
    assert response.status_code == 200, response.text
    return response.json()


def _until_ended(test_client: TestClient, job_id: str, timeout: float = 20.0) -> Any:
    deadline = time.monotonic() + timeout
    while True:
        body = test_client.get(_STATUS + job_id, headers=HEADERS).json()
        if body["state"] in ("done", "failed"):
            return body
        assert time.monotonic() < deadline, "the job never ended"
        time.sleep(0.02)


def _server_log(caplog: pytest.LogCaptureFixture) -> str:
    """What the server logged: not the test client's own request lines."""
    return "\n".join(
        record.getMessage()
        for record in caplog.records
        if not record.name.startswith("httpx")
    )


def _dishes(menu: Menu) -> list[tuple[str, str, int | None]]:
    return [(d.name, d.description, d.page) for d in menu.all_dishes()]


def _state(test_client: TestClient) -> Any:
    return test_client.app.state  # type: ignore[attr-defined]


# --- the whole path -----------------------------------------------------------------


def test_photos_are_answered_at_once_then_improved_by_position(
    surya: respx.MockRouter, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.DEBUG)
    route = surya.post(_COMPLETIONS).mock(return_value=completion(_SURYA_PAGE))
    with _client([_READABLE, _TOO_SMALL]) as test_client:
        body = _scan(test_client, [_PHOTO, _OTHER_PHOTO])
        first = Menu.model_validate(body["menu"])
        assert body["tooSmallPages"] == [2]
        job_id = body["improvement"]["id"]
        done = _until_ended(test_client, job_id)
        state = _state(test_client)
        snapshot = state.metrics.snapshot()
        hits = dict(state.keton_rate_limiter._hits)
        jobs = repr(state.scan_improvements._jobs)

    assert _dishes(first) == [
        ("Grilled salmon", "Lemon butter, green beans", 1),
        ("Smash burger", "", 2),
    ]
    assert (done["state"], done["pagesDone"], done["pagesTotal"]) == ("done", 2, 2)
    assert done["keptFirst"] is False
    result = ScannedMenuResponse.model_validate(done["result"])
    # Page 1 by Surya, by position; page 2 (too small) as Tesseract read it.
    assert _dishes(result.menu) == [
        ("Grilled salmon", "Lemon butter, green beans", 1),
        ("Roast chicken", "Garlic, thyme, roasted peppers", 1),
        ("Smash burger", "", 2),
    ]
    assert result.menu.venue_ref.source == "scan"
    assert [c.name for c in result.menu.categories][0] == "Mains"
    # Classified by Keton, from the worker thread.
    assert result.analysis.engine.kind == "model"
    assert {d.dish_id for d in result.analysis.dishes} == {
        d.id for d in result.menu.all_dishes()
    }
    # The too-small page never reached Surya.
    assert route.call_count == 1
    assert snapshot["photo_reader"]["pages"]["surya"] == 1
    assert snapshot["photo_reader"]["skipped_too_small"] == 1
    assert snapshot["scan_improvements"]["finished"] == 1
    # The live scan spent one hit of this install's bucket; the background
    # classification none, and no install id reached the job store.
    assert {key: len(value) for key, value in hits.items()} == {INSTALL_ID: 1}
    assert INSTALL_ID not in jobs
    server_log = _server_log(caplog)
    assert INSTALL_ID[:8] not in server_log
    assert job_id not in server_log
    assert "salmon" not in server_log.lower()


def test_a_scan_of_only_too_small_photos_is_never_sent_to_surya(
    surya: respx.MockRouter,
) -> None:
    route = surya.post(_COMPLETIONS).mock(return_value=completion(_SURYA_PAGE))
    with _client([_TOO_SMALL]) as test_client:
        body = _scan(test_client, [_OTHER_PHOTO])
    assert body["tooSmallPages"] == [1]
    assert "improvement" not in body
    assert route.call_count == 0


def test_a_mixed_pdf_keeps_its_text_layer_dishes(surya: respx.MockRouter) -> None:
    surya.post(_COMPLETIONS).mock(return_value=completion(_SURYA_PAGE))
    with _client([_READABLE]) as test_client:
        body = _scan(test_client, [_TEXT_PDF, _PHOTO])
        done = _until_ended(test_client, body["improvement"]["id"])
    assert (done["pagesDone"], done["pagesTotal"], done["keptFirst"]) == (1, 1, False)
    result = ScannedMenuResponse.model_validate(done["result"])
    assert _dishes(result.menu) == [
        ("Caesar salad", "Romaine, parmesan, anchovies", 1),
        ("Grilled salmon", "Lemon butter, green beans", 2),
        ("Roast chicken", "Garlic, thyme, roasted peppers", 2),
    ]


def test_surya_failing_on_every_page_keeps_the_first_reading(
    surya: respx.MockRouter,
) -> None:
    # Rejected twice on each page, and no Tesseract to fill in: unread.
    route = surya.post(_COMPLETIONS).mock(return_value=httpx.Response(500))
    with _client([_READABLE, _READABLE]) as test_client:
        body = _scan(test_client, [_PHOTO, _OTHER_PHOTO])
        done = _until_ended(test_client, body["improvement"]["id"])
        snapshot = _state(test_client).metrics.snapshot()
    assert done == {"state": "done", "pagesDone": 2, "pagesTotal": 2, "keptFirst": True}
    assert route.call_count == 4
    assert snapshot["photo_reader"]["pages"]["unread"] == 2
    assert snapshot["scan_improvements"]["kept_first"] == 1


def test_a_job_past_its_time_stops_at_the_next_page(surya: respx.MockRouter) -> None:
    def slow(request: httpx.Request) -> httpx.Response:
        time.sleep(1.0)
        return completion(_SURYA_PAGE)

    route = surya.post(_COMPLETIONS).mock(side_effect=slow)
    with _client(
        [_READABLE, _READABLE], SCAN_IMPROVE_JOB_TIMEOUT_SECONDS=0.3
    ) as test_client:
        body = _scan(test_client, [_PHOTO, _OTHER_PHOTO])
        done = _until_ended(test_client, body["improvement"]["id"])
        snapshot = _state(test_client).metrics.snapshot()
    assert done["state"] == "failed"
    # The first page's read could not be cut short; the second never began.
    assert route.call_count == 1
    assert snapshot["scan_improvements"]["failed"] == 1


def test_the_default_answers_as_before_and_builds_no_surya(
    surya: respx.MockRouter,
) -> None:
    route = surya.post(_COMPLETIONS).mock(return_value=completion(_SURYA_PAGE))
    app = create_app(settings=settings())
    app.state.page_reader = PageReader(
        tesseract=Tesseract("tesseract"), runner=FakeTesseract([_READABLE])
    )
    assert app.state.surya_reader is None
    assert not app.state.scan_improvements.enabled
    with TestClient(app) as test_client:
        body = _scan(test_client, [_PHOTO])
        snapshot = app.state.metrics.snapshot()
    assert set(body) == {"menu", "analysis"}
    assert route.call_count == 0
    assert snapshot["photo_reader"]["pages"] == dict.fromkeys(
        ("surya", "truncated", "tesseract", "unread"), 0
    )


# --- the improver alone --------------------------------------------------------------


class _FakeReader:
    """A Surya reader answering one :class:`SuryaRead` per call, in order."""

    def __init__(self, outcomes: Sequence[str]) -> None:
        self.outcomes = list(outcomes)
        self.pages: list[int] = []
        self.counters = SuryaCounters()

    def read(self, page_number: int, image: bytes) -> SuryaRead:
        self.pages.append(page_number)
        block = SuryaBlock(("Grilled salmon 68", "Lemon butter"), 100, 100, 900, 200)
        page = SuryaPage(page_number, 1000.0, 1000.0, (block,))
        return SuryaRead(page, cast(Any, self.outcomes.pop(0)), 1)


class _FakeClassifier:
    def __init__(self) -> None:
        self.menus: list[Menu] = []

    def classify(
        self, menu: Menu, options: AnalysisOptionsSnapshot, progress: ImproveProgress
    ) -> Any:
        self.menus.append(menu)
        return "analysis"


_SNAPSHOT = AnalysisOptionsSnapshot(net_carb_limit_grams=6)


def _page(number: int, **fields: Any) -> ScanPageInput:
    first = (ReadDish(None, f"First {number}", "", number),)
    values: dict[str, Any] = {"improve": True, "first": first}
    values.update(fields)
    return ScanPageInput(number, b"\x89PNG", **values)


def _improver(reader: _FakeReader, *, word_fix: bool = False) -> SuryaImprover:
    return SuryaImprover(
        cast(Any, reader), cast(Any, _FakeClassifier()), word_fix=word_fix
    )


def test_tesseract_and_unread_outcomes_and_pdfs_count_as_not_improved() -> None:
    reader = _FakeReader(["tesseract", "unread", "truncated"])
    improver = _improver(reader)
    pages = [
        _page(1),
        _page(2),
        ScanPageInput(3, b"%PDF-1.7", True, first=(ReadDish(None, "Pdf", "", 3),)),
        _page(4, readability=Readability.NO_TEXT),
        _page(5),
    ]
    progress = ImproveProgress()
    improved = improver.improve(pages, _SNAPSHOT, progress)
    assert improved is not None
    assert reader.pages == [1, 2, 5]
    assert progress.pages_done == 5
    assert reader.counters.snapshot()["skipped_no_text"] == 1
    assert [d.name for d in improved.menu.all_dishes()] == [
        "First 1",
        "First 2",
        "Pdf",
        "First 4",
        "Grilled salmon",
    ]


def test_no_page_improved_is_none_and_nothing_is_classified() -> None:
    reader = _FakeReader(["unread"])
    classifier = _FakeClassifier()
    improver = SuryaImprover(cast(Any, reader), cast(Any, classifier))
    assert improver.improve([_page(1)], _SNAPSHOT, ImproveProgress()) is None
    assert classifier.menus == []


def test_a_stop_request_ends_the_job_before_the_next_page() -> None:
    reader = _FakeReader(["surya", "surya"])
    progress = ImproveProgress()
    progress.request_stop()
    assert _improver(reader).improve([_page(1), _page(2)], _SNAPSHOT, progress) is None
    assert reader.pages == []


def test_the_word_fix_runs_on_surya_s_lines_only_when_on(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        surya_improver, "fix_lines", lambda lines: [line.upper() for line in lines]
    )
    off = _improver(_FakeReader(["surya"])).improve(
        [_page(1)], _SNAPSHOT, ImproveProgress()
    )
    on = _improver(_FakeReader(["surya"]), word_fix=True).improve(
        [_page(1)], _SNAPSHOT, ImproveProgress()
    )
    assert off is not None and on is not None
    assert off.menu.all_dishes()[0].name == "Grilled salmon"
    assert on.menu.all_dishes()[0].name == "GRILLED SALMON"


class _OpenStore:
    """The part of ``app.state.store`` a classify context reads: the SQL
    analysis cache over ``engine``."""

    def __init__(self, engine: Any) -> None:
        self.analysis_cache = SqlAnalysisCache(lambda: engine)


class _CacheOnly:
    """A store holding only an analysis cache."""

    def __init__(self, analysis_cache: Any) -> None:
        self.analysis_cache = analysis_cache


# --- Keton from the worker thread --------------------------------------------------


def _live_and_background(
    slots: asyncio.Semaphore, limiter: RateLimiter, runtime: FakeRuntime
) -> tuple[ClassifyContext, ClassifyContext]:
    state = type("State", (), {})()
    state.settings = settings(CLASSIFIER_ENGINE="keton")
    engine = build_engine(state.settings)
    Base.metadata.create_all(engine)
    state.store = _OpenStore(engine)
    state.keton = ModelReady(cast(Any, runtime))
    state.keton_rate_limiter = limiter
    state.keton_slots = slots
    state.rules_rate_limiter = None
    state.rules_slots = asyncio.Semaphore(1)
    state.prediction_log = NULL_PREDICTION_LOG
    state.metrics = Metrics()
    live = ClassifyContext._from_state(state, INSTALL_ID)
    return live, ClassifyContext.background(state)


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


async def test_a_background_classification_waits_behind_live_ones() -> None:
    slots = asyncio.Semaphore(1)
    runtime = FakeRuntime(delay=0.05)
    spent: list[str] = []

    class Recording(RateLimiter):
        def allow(self, install_id: str) -> bool:
            spent.append(install_id)
            return True

    live, background = _live_and_background(
        slots, Recording(per_minute=10, per_day=10), runtime
    )
    await slots.acquire()  # held, as by a live inference
    behind = asyncio.create_task(
        classify(menu_of(("Background steak", "")), _SNAPSHOT, background)
    )
    await asyncio.sleep(0.02)
    first_live = asyncio.create_task(
        classify(menu_of(("Live salmon", "")), _SNAPSHOT, live)
    )
    second_live = asyncio.create_task(
        classify(menu_of(("Live eggs", "")), _SNAPSHOT, live)
    )
    await asyncio.sleep(0.02)
    slots.release()
    answers = await asyncio.gather(first_live, second_live, behind)

    assert [a.analysis.engine.kind for a in answers if a] == ["model"] * 3
    # Both live requests ran before the background one, which never waited
    # in the semaphore's queue.
    assert "steak" in runtime.calls[2][0].lower()
    assert all("live" in c[0].lower() for c in runtime.calls[:2])
    assert spent == [INSTALL_ID, INSTALL_ID]


async def test_a_background_classification_is_cancelled_when_the_job_stops() -> None:
    slots = asyncio.Semaphore(1)
    _, background = _live_and_background(
        slots, RateLimiter(per_minute=10, per_day=10), FakeRuntime()
    )
    classifier = BackgroundClassifier(_StateOf(background))
    classifier.bind(asyncio.get_running_loop())
    await slots.acquire()  # never released: no slot ever frees
    progress = ImproveProgress()
    answer = asyncio.create_task(
        asyncio.to_thread(
            classifier.classify, menu_of(("Steak", "")), _SNAPSHOT, progress
        )
    )
    await asyncio.sleep(0.2)
    progress.request_stop()
    assert await answer is None
    assert slots.locked()


class _StateOf:
    """``app.state`` as a background context reads it."""

    def __init__(self, context: ClassifyContext) -> None:
        self.settings = context.settings
        self.store = _CacheOnly(context.analysis_cache)
        self.keton = context.keton
        self.keton_rate_limiter = context.keton_limiter
        self.keton_slots = context.keton_slots
        self.rules_rate_limiter = context.rules_limiter
        self.rules_slots = context.rules_slots
        self.prediction_log = context.prediction_log
        self.metrics = context.metrics


def test_classifying_with_no_loop_bound_raises() -> None:
    with pytest.raises(RuntimeError):
        BackgroundClassifier(object()).classify(
            menu_of(("Steak", "")), _SNAPSHOT, ImproveProgress()
        )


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


def test_a_status_poll_logs_no_job_id(caplog: pytest.LogCaptureFixture) -> None:
    caplog.set_level(logging.INFO)
    with _client([]) as test_client:
        test_client.get(_STATUS + "a-secret-job-id", headers=HEADERS)
    assert "a-secret-job-id" not in _server_log(caplog)
    assert "route=/v1/scan/improvements/{id}" in _server_log(caplog)
