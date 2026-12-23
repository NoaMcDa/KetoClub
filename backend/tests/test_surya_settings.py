"""Tests for the Surya reader's settings, its wiring and ``GET /v1/health``'s
report of it (#564). The default runs no Surya code; nothing here reaches a
real server."""

from collections.abc import Iterator
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app import __version__
from app.config import Settings
from app.main import create_app
from app.reading import surya
from app.reading.surya import SuryaReader
from app.services.surya_server import HttpSuryaServer, server_root

SERVER = "http://surya.test:8094"


@pytest.fixture
def server() -> Iterator[respx.MockRouter]:
    """The fake Surya server: routes added by each test."""
    with respx.mock(assert_all_called=False) as router:
        yield router


def _surya_settings(**overrides: Any) -> Settings:
    return Settings(  # type: ignore[call-arg]
        DATABASE_URL="sqlite:///:memory:",
        SCAN_PHOTO_READER="surya",
        **{"SURYA_SERVER_URL": SERVER, **overrides},
    )


def test_the_default_is_tesseract() -> None:
    settings = Settings(DATABASE_URL="sqlite:///:memory:")

    assert settings.SCAN_PHOTO_READER == "tesseract"
    assert settings.surya_selected is False
    assert settings.SURYA_PAGE_TIMEOUT_SECONDS == 600


@pytest.mark.parametrize("url", ["", "  ", "surya.test:8094", "ftp://x"])
def test_surya_without_an_http_server_url_is_refused_at_startup(url: str) -> None:
    with pytest.raises(ValidationError, match="SURYA_SERVER_URL"):
        Settings(  # type: ignore[call-arg]
            DATABASE_URL="sqlite:///:memory:",
            SCAN_PHOTO_READER="surya",
            SURYA_SERVER_URL=url,
        )


def test_an_unknown_reader_is_refused() -> None:
    with pytest.raises(ValidationError):
        Settings(DATABASE_URL="sqlite:///:memory:", SCAN_PHOTO_READER="chandra")  # type: ignore[arg-type]


def test_a_page_timeout_must_be_positive() -> None:
    with pytest.raises(ValidationError):
        _surya_settings(SURYA_PAGE_TIMEOUT_SECONDS=0)


@pytest.mark.parametrize(
    "url",
    [SERVER, SERVER + "/", SERVER + "/v1", SERVER + "/v1/", f" {SERVER}/V1 "],
)
def test_server_root(url: str) -> None:
    assert server_root(url) == SERVER


def test_the_default_runs_no_surya_code(
    monkeypatch: pytest.MonkeyPatch, server: respx.MockRouter
) -> None:
    def forbidden(*_: Any, **__: Any) -> Any:
        raise AssertionError("Surya code ran with SCAN_PHOTO_READER=tesseract")

    monkeypatch.setattr(SuryaReader, "__init__", forbidden)
    monkeypatch.setattr(SuryaReader, "read", forbidden)
    monkeypatch.setattr(HttpSuryaServer, "complete", forbidden)
    monkeypatch.setattr(surya, "prepare", forbidden)
    app = create_app(settings=Settings(DATABASE_URL="sqlite:///:memory:"))

    with TestClient(app) as client:
        body = client.get("/v1/health").json()

    assert app.state.surya_reader is None
    assert body == {
        "status": "ok",
        "version": __version__,
        "model_configured": False,
        "model_version": None,
    }
    assert server.calls.call_count == 0


def test_surya_on_builds_a_reader_that_sends_nothing_yet(
    server: respx.MockRouter,
) -> None:
    app = create_app(settings=_surya_settings(SURYA_PAGE_TIMEOUT_SECONDS=90))

    reader = app.state.surya_reader
    assert isinstance(reader, SuryaReader)
    assert reader.timeout_seconds == 90
    assert isinstance(reader.server, HttpSuryaServer)
    assert reader.server.root == SERVER
    assert reader.tesseract is None
    assert server.calls.call_count == 0


@pytest.mark.parametrize(
    ("answer", "answers"),
    [
        (httpx.Response(200, json={"status": "ok"}), True),
        (httpx.Response(503, json={"status": "loading model"}), False),
        (httpx.ConnectError("refused"), False),
        (httpx.ReadTimeout("slow"), False),
    ],
)
def test_health_reports_the_surya_reader_and_whether_its_server_answers(
    server: respx.MockRouter, answer: Any, answers: bool
) -> None:
    route = server.get(f"{SERVER}/health").mock(side_effect=[answer])
    app = create_app(settings=_surya_settings(SURYA_SERVER_URL=SERVER + "/v1"))

    with TestClient(app) as client:
        body = client.get("/v1/health").json()

    assert route.call_count == 1
    assert body == {
        "status": "ok",
        "version": __version__,
        "model_configured": False,
        "model_version": None,
        "photo_reader": "surya",
        "surya_server_answers": answers,
    }
    assert "surya.test" not in str(body)
