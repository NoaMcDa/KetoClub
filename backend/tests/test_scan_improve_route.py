"""Tests for the improvement field of ``POST /v1/scan`` and for
``GET /v1/scan/improvements/{id}`` (#567).

The first reading is the stand-in Tesseract of ``tests/reading_support.py``
over tiny invented PNGs; the improver is the held fake of
``tests/scan_improve_support.py``. Nothing reads a real page.
"""

import base64
import logging
import time
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from typing import Any

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.keto.models import Menu
from app.main import create_app
from app.reading.reader import PageReader
from app.reading.tesseract import Tesseract
from app.schemas import ScannedMenuResponse
from app.services.scan_improve import ImprovedScan, ImprovementQueue
from tests.analysis_support import HEADERS, INSTALL_ID, settings
from tests.reading_support import (
    FakeTesseract,
    TextLine,
    ocr_line,
    png,
    text_pdf,
    tsv,
)
from tests.scan_improve_support import HeldImprover, improved_of

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_SCAN = "/v1/scan"
_STATUS = "/v1/scan/improvements/"
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}


def _b64(data: bytes) -> str:
    return base64.b64encode(data).decode("ascii")


_PHOTOS = [
    {"mimeType": "image/png", "data": _b64(png(300, 420))},
    {"mimeType": "image/png", "data": _b64(png(300, 420, value=250))},
]
_TEXT_PDF = [
    {
        "mimeType": "application/pdf",
        "data": _b64(
            text_pdf(
                [
                    [
                        TextLine("Grilled salmon", 72, 100, bold=True),
                        TextLine("Lemon butter, green beans", 72, 116),
                    ]
                ]
            )
        ),
    }
]
_PAGE_ONE = tsv(
    [
        *ocr_line("Grilled salmon", 60, 120, 1),
        *ocr_line("Lemon butter, green beans", 60, 160, 2),
    ]
)
_PAGE_TWO = tsv([*ocr_line("Smash burger", 60, 120, 1)])

# The first reading has one dish with a description: this has two.
_BETTER = improved_of(
    ("Grilled salmon", "Lemon butter, green beans"),
    ("Smash burger", "Brioche bun, fries"),
)
_WORSE = improved_of(("Grilled salmon", ""), ("Smash burger", ""))


@contextmanager
def _client(improver: HeldImprover | None, **overrides: object) -> Iterator[TestClient]:
    """The app over a fake Tesseract reading the two photographs, with
    ``improver`` as its improver (``None``: the default, none)."""
    if overrides.get("SCAN_PHOTO_READER") == "surya":
        # surya refuses to start without a server URL (#564); the Surya
        # reader built from it is never called here: the improver is a fake.
        overrides.setdefault("SURYA_SERVER_URL", "http://127.0.0.1:8094")
    app_settings: Settings = settings(**overrides)
    app = create_app(settings=app_settings)
    if improver is not None:
        app.state.scan_improvements = ImprovementQueue.from_settings(
            app_settings, improver, app.state.metrics
        )
    app.state.page_reader = PageReader(
        tesseract=Tesseract("tesseract"),
        runner=FakeTesseract([_PAGE_ONE, _PAGE_TWO] * 4),
    )
    with TestClient(app) as test_client:
        yield test_client
    if improver is not None:
        improver.release_page(10)


def _scan(test_client: TestClient, pages: list[dict[str, str]] | None = None) -> Any:
    response = test_client.post(
        _SCAN,
        json={"pages": _PHOTOS if pages is None else pages, "options": _OPTIONS},
        headers=HEADERS,
    )
    assert response.status_code == 200
    return response.json()


def _status(
    test_client: TestClient, job_id: str, headers: dict[str, str] | None = None
) -> httpx.Response:
    return test_client.get(
        _STATUS + job_id, headers=HEADERS if headers is None else headers
    )


def _until(condition: Callable[[], bool], timeout: float = 10.0) -> None:
    deadline = time.monotonic() + timeout
    while not condition():
        assert time.monotonic() < deadline, "condition never held"
        time.sleep(0.01)


def _state(test_client: TestClient, job_id: str) -> str:
    state: str = _status(test_client, job_id).json()["state"]
    return state


# --- off ----------------------------------------------------------------------------


def test_with_the_default_setting_the_answer_is_as_before() -> None:
    improver = HeldImprover(_BETTER)
    with _client(improver) as test_client:
        body = _scan(test_client)
    # Its pages are small photos, so #565 may add tooSmallPages.
    assert "improvement" not in body
    assert improver.calls == []


def test_surya_with_no_improver_configured_adds_no_field() -> None:
    app_settings = settings(
        SCAN_PHOTO_READER="surya", SURYA_SERVER_URL="http://127.0.0.1:8094"
    )
    app = create_app(settings=app_settings)
    app.state.scan_improvements = ImprovementQueue.from_settings(
        app_settings, None, app.state.metrics
    )
    app.state.page_reader = PageReader(
        tesseract=Tesseract("tesseract"),
        runner=FakeTesseract([_PAGE_ONE, _PAGE_TWO]),
    )
    with TestClient(app) as test_client:
        body = _scan(test_client)
    # Its pages are small photos, so #565 may add tooSmallPages.
    assert "improvement" not in body


def test_a_pdf_read_from_its_text_layer_gets_no_improvement() -> None:
    improver = HeldImprover(_BETTER)
    with _client(improver, SCAN_PHOTO_READER="surya") as test_client:
        body = _scan(test_client, _TEXT_PDF)
    # Its pages are small photos, so #565 may add tooSmallPages.
    assert "improvement" not in body
    assert improver.calls == []


def test_a_full_queue_adds_no_field() -> None:
    improver = HeldImprover(_BETTER)
    with _client(
        improver, SCAN_PHOTO_READER="surya", SCAN_IMPROVE_MAX_QUEUE=0
    ) as test_client:
        body = _scan(test_client)
        metrics = test_client.app.state.metrics.snapshot()  # type: ignore[attr-defined]
    # Its pages are small photos, so #565 may add tooSmallPages.
    assert "improvement" not in body
    assert metrics["scan_improvements"]["queue_full"] == 1


# --- on -----------------------------------------------------------------------------


def test_a_photo_scan_answers_at_once_and_the_job_moves_to_done() -> None:
    improver = HeldImprover(_BETTER)
    with _client(improver, SCAN_PHOTO_READER="surya") as test_client:
        body = _scan(test_client)
        # Answered with Tesseract's reading while the improver is held.
        names = [d.name for d in Menu.model_validate(body["menu"]).all_dishes()]
        assert names == ["Grilled salmon", "Smash burger"]
        improvement = body["improvement"]
        assert set(improvement) == {"id", "state"}
        assert improvement["state"] == "queued"
        job_id = improvement["id"]

        _until(lambda: improver.started.is_set())
        running = _status(test_client, job_id)
        assert running.status_code == 200
        assert running.json() == {"state": "running", "pagesDone": 0, "pagesTotal": 2}

        improver.release_page()
        _until(lambda: _status(test_client, job_id).json()["pagesDone"] == 1)
        improver.release_page()
        _until(lambda: _state(test_client, job_id) == "done")
        done = _status(test_client, job_id).json()

    assert set(done) == {"state", "pagesDone", "pagesTotal", "keptFirst", "result"}
    assert (done["pagesDone"], done["pagesTotal"], done["keptFirst"]) == (2, 2, False)
    assert set(done["result"]) == {"menu", "analysis"}
    result = ScannedMenuResponse.model_validate(done["result"])
    assert result.menu == _BETTER.menu
    assert result.analysis == _BETTER.analysis
    # The improver had both pages, marked to improve, and the scan's options.
    pages = improver.calls[0]
    assert [(page.number, page.improve) for page in pages] == [(1, True), (2, True)]
    assert pages[0].data == base64.b64decode(_PHOTOS[0]["data"])
    assert improver.options[0].net_carb_limit_grams == 6


def test_a_queued_job_reads_queued() -> None:
    improver = HeldImprover(_BETTER)
    with _client(improver, SCAN_PHOTO_READER="surya") as test_client:
        first = _scan(test_client)["improvement"]["id"]
        _until(lambda: improver.started.is_set())
        second = _scan(test_client)["improvement"]["id"]
        assert _status(test_client, second).json() == {
            "state": "queued",
            "pagesDone": 0,
            "pagesTotal": 2,
        }
        assert _state(test_client, first) == "running"


def test_a_worse_reading_is_done_with_the_first_kept() -> None:
    improver = HeldImprover(_WORSE)
    with _client(improver, SCAN_PHOTO_READER="surya") as test_client:
        job_id = _scan(test_client)["improvement"]["id"]
        improver.release_page(2)
        _until(lambda: _state(test_client, job_id) == "done")
        done = _status(test_client, job_id).json()
    assert done == {"state": "done", "pagesDone": 2, "pagesTotal": 2, "keptFirst": True}


def test_a_failing_improver_reads_failed() -> None:
    improver = HeldImprover(RuntimeError("no"))
    with _client(improver, SCAN_PHOTO_READER="surya") as test_client:
        job_id = _scan(test_client)["improvement"]["id"]
        improver.release_page(2)
        _until(lambda: _state(test_client, job_id) == "failed")
        failed = _status(test_client, job_id).json()
    assert failed == {"state": "failed", "pagesDone": 2, "pagesTotal": 2}


# --- the status route ---------------------------------------------------------------


def test_an_unknown_id_is_404() -> None:
    with _client(HeldImprover(_BETTER), SCAN_PHOTO_READER="surya") as test_client:
        response = _status(test_client, "not-a-job")
    assert response.status_code == 404
    assert response.json() == {"reason": "notFound", "status_code": 404}


def test_with_the_feature_off_every_id_is_404() -> None:
    with _client(None) as test_client:
        response = _status(test_client, "anything")
    assert response.status_code == 404


def test_a_missing_install_id_is_400() -> None:
    with _client(HeldImprover(_BETTER), SCAN_PHOTO_READER="surya") as test_client:
        response = _status(test_client, "not-a-job", headers={})
    assert response.status_code == 400
    assert response.json() == {"reason": "badResponse", "status_code": 400}


def test_a_poll_every_twenty_seconds_is_never_refused() -> None:
    # The default allows 30 a minute; the app polls 3 a minute.
    assert Settings().SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE >= 3 * 5
    with _client(HeldImprover(_BETTER), SCAN_PHOTO_READER="surya") as test_client:
        codes = {_status(test_client, "not-a-job").status_code for _ in range(15)}
    assert codes == {404}


def test_past_the_minute_bucket_a_poll_is_429() -> None:
    with _client(
        HeldImprover(_BETTER),
        SCAN_PHOTO_READER="surya",
        SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE=2,
    ) as test_client:
        codes = [_status(test_client, "not-a-job").status_code for _ in range(3)]
        refused = _status(test_client, "not-a-job")
    assert codes == [404, 404, 429]
    assert refused.json() == {"reason": "rateLimited", "status_code": 429}


# --- what is kept --------------------------------------------------------------------


def test_no_install_id_reaches_the_job_store_or_the_logs(
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.DEBUG)
    improver = HeldImprover(_BETTER)
    with _client(improver, SCAN_PHOTO_READER="surya") as test_client:
        job_id = _scan(test_client)["improvement"]["id"]
        queue: ImprovementQueue = test_client.app.state.scan_improvements  # type: ignore[attr-defined]
        assert queue.held_pages() == 1
        stored_while_queued = repr(queue._jobs)
        improver.release_page(2)
        _until(lambda: _state(test_client, job_id) == "done")
        stored_when_done = repr(queue._jobs)
        assert queue.held_pages() == 0
        result = queue._jobs[job_id].result

    assert isinstance(result, ImprovedScan)
    for stored in (stored_while_queued, stored_when_done):
        assert INSTALL_ID not in stored
        assert INSTALL_ID[:8] not in stored
    assert INSTALL_ID[:8] not in caplog.text
    assert _PHOTOS[0]["data"] not in caplog.text
    assert "salmon" not in caplog.text
    assert "scan improvement queued pages=2" in caplog.text
    assert "scan improvement done pages=2 keptFirst=False" in caplog.text
