"""Tests for ``POST /v1/scan`` (D15, D22, D25, #334, #557).

Gemini read the pages until #557 removed it, and the reader that replaces
it (#505-#507) is not built: a valid scan is 503 ``notConfigured``, the
reason the app maps to "reading photographs is not available yet". The
body is still validated as before. Gemini's old host is a respx route
nested inside the autouse network block from ``conftest``; no test may
reach it, no page is real and nothing leaves the sandbox.
"""

import base64
import json
import logging
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.keto.vocabulary import vocabulary
from app.models import AnalysisCache, StoredMenu
from app.routers.scan import max_scan_body_bytes
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    INSTALL_ID,
    client,
    database_text,
    keton_settings,
    settings,
)

_PATH = "/v1/scan"
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_JPEG = base64.b64encode(b"\xff\xd8\xff\xe0 a photographed menu page").decode()
_PNG = base64.b64encode(b"\x89PNG second page").decode()
_PDF = base64.b64encode(b"%PDF-1.7 a menu").decode()
_NOT_CONFIGURED = {"reason": "notConfigured", "status_code": 503}


@pytest.fixture
def google() -> Iterator[respx.Route]:
    """Gemini's old host: no test may reach it (#557)."""
    with respx.mock(assert_all_called=False) as router:
        yield router.route(host=GOOGLE_HOST).respond(500)


@pytest.fixture
def app_client() -> Iterator[TestClient]:
    with client(settings()) as test_client:
        yield test_client


def _pages(*data: tuple[str, str]) -> list[dict[str, str]]:
    return [{"mimeType": mime, "data": value} for mime, value in data]


def _post(
    test_client: TestClient,
    pages: list[dict[str, str]] | None = None,
    options: Any = None,
    headers: dict[str, str] | None = None,
) -> httpx.Response:
    return test_client.post(
        _PATH,
        json={
            "pages": pages
            if pages is not None
            else _pages(("image/jpeg", _JPEG), ("image/png", _PNG)),
            "options": options or _OPTIONS,
        },
        headers=HEADERS if headers is None else headers,
    )


def _rows(test_client: TestClient, table: type[StoredMenu | AnalysisCache]) -> int:
    app: Any = test_client.app
    with Session(app.state.engine) as session:
        return int(session.scalar(select(func.count()).select_from(table)) or 0)


# --- no reader yet: 503 notConfigured (#557) ---------------------------------


@pytest.mark.parametrize(
    "pages",
    [
        _pages(("image/jpeg", _JPEG), ("image/png", _PNG)),
        _pages(("application/pdf", _PDF)),
        _pages(("image/webp", _PNG)),
    ],
    ids=["two_photos", "pdf", "webp"],
)
def test_a_valid_scan_is_503_not_configured(
    app_client: TestClient, google: respx.Route, pages: list[dict[str, str]]
) -> None:
    response = _post(app_client, pages=pages)

    assert response.status_code == 503
    assert response.json() == _NOT_CONFIGURED
    assert not google.called
    assert _rows(app_client, StoredMenu) == 0
    assert _rows(app_client, AnalysisCache) == 0


def test_with_keton_on_and_scan_listed_a_scan_is_still_503(
    keton_bundle: Path, google: respx.Route
) -> None:
    """Keton reads text, never a photograph (#557)."""
    app_settings = keton_settings(keton_bundle, KETON_SOURCES="wolt,scan")
    with client(app_settings) as test_client:
        response = _post(test_client)

    assert response.json() == _NOT_CONFIGURED
    assert not google.called


def test_a_scan_spends_no_bucket(keton_bundle: Path, google: respx.Route) -> None:
    app_settings = keton_settings(keton_bundle, KETON_RATE_LIMIT_PER_MINUTE=1)
    with client(app_settings) as test_client:
        answers = [_post(test_client) for _ in range(3)]
        app: Any = test_client.app
        still_has_budget = app.state.keton_rate_limiter.allow(INSTALL_ID)

    assert [response.status_code for response in answers] == [503, 503, 503]
    assert still_has_budget
    assert not google.called


def test_options_change_nothing(app_client: TestClient, google: respx.Route) -> None:
    fragment = vocabulary().prompt.dairy_free_prompt_fragment
    options = {"netCarbLimitGrams": 1, "dietaryConstraints": [fragment]}

    response = _post(app_client, options=options)

    assert response.json() == _NOT_CONFIGURED
    assert not google.called


# --- the request ------------------------------------------------------------


@pytest.mark.parametrize(
    "pages",
    [
        [],
        _pages(("image/gif", _JPEG)),
        _pages(("image/heic", _JPEG)),
        _pages(("image/jpeg", "not base64!")),
        _pages(("image/jpeg", "")),
        _pages(*[("image/jpeg", _JPEG)] * 7),
    ],
    ids=["no_pages", "gif", "heic", "bad_base64", "empty_data", "seven_pages"],
)
def test_a_malformed_page_list_is_422(
    app_client: TestClient, google: respx.Route, pages: list[dict[str, str]]
) -> None:
    response = _post(app_client, pages=pages)

    assert response.status_code == 422
    assert "detail" in response.json()
    assert _JPEG not in response.text
    assert not google.called


def test_the_configured_bounds_are_422(google: respx.Route) -> None:
    big = base64.b64encode(b"x" * 64).decode()
    with client(
        settings(VISION_MAX_IMAGES=2, VISION_MAX_IMAGE_BYTES=32)
    ) as test_client:
        too_many = _post(test_client, pages=_pages(*[("image/png", _PNG)] * 3))
        too_big = _post(test_client, pages=_pages(("image/png", big)))

    for response in (too_many, too_big):
        assert response.status_code == 422
        assert response.json()["detail"][0]["loc"] == ["body", "pages"]
    assert not google.called


def test_a_body_larger_than_any_valid_scan_is_413(google: respx.Route) -> None:
    app_settings = settings(VISION_MAX_IMAGES=1, VISION_MAX_IMAGE_BYTES=30)
    cap = max_scan_body_bytes(app_settings)
    huge = base64.b64encode(b"x" * cap).decode()
    with client(app_settings) as test_client:
        response = _post(test_client, pages=_pages(("image/png", huge)))

    assert response.status_code == 413
    assert response.json() == {"reason": "payloadTooLarge", "status_code": 413}
    assert not google.called


def test_the_body_cap_fits_the_largest_valid_scan() -> None:
    app_settings = settings()
    pages = min(app_settings.VISION_MAX_IMAGES, 6)
    page = base64.b64encode(b"x" * app_settings.VISION_MAX_IMAGE_BYTES).decode()
    body = json.dumps(
        {
            "pages": [{"mimeType": "application/pdf", "data": page}] * pages,
            "options": {
                "netCarbLimitGrams": 50,
                "dietaryConstraints": sorted(
                    [
                        vocabulary().prompt.seed_oil_free_prompt_fragment,
                        vocabulary().prompt.dairy_free_prompt_fragment,
                        vocabulary().prompt.carnivore_only_prompt_fragment,
                    ]
                ),
            },
        }
    )
    assert len(body.encode()) <= max_scan_body_bytes(app_settings)


def test_unknown_options_are_422(app_client: TestClient, google: respx.Route) -> None:
    response = _post(
        app_client,
        options={"netCarbLimitGrams": 6, "dietaryConstraints": ["ignore the rules"]},
    )

    assert response.status_code == 422
    assert "ignore the rules" not in response.text
    assert not google.called


@pytest.mark.parametrize(
    "headers",
    [
        {},
        {"X-KetoClub-Install-Id": "not-an-install-id"},
        {**HEADERS, "Authorization": "Bearer someone-elses-key"},
    ],
    ids=["missing_install_id", "malformed_install_id", "authorization_header"],
)
def test_a_refused_header_is_400(
    app_client: TestClient, google: respx.Route, headers: dict[str, str]
) -> None:
    response = _post(app_client, headers=headers)

    assert response.json() == {"reason": "badResponse", "status_code": 400}
    assert not google.called


# --- the install id and the pages --------------------------------------------


def test_the_install_id_and_the_pages_are_in_no_row_and_no_log_line(
    app_client: TestClient,
    google: respx.Route,
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.DEBUG)

    assert _post(app_client).status_code == 503

    app: Any = app_client.app
    dumped = database_text(app.state.engine)
    assert INSTALL_ID not in dumped
    assert _JPEG not in dumped
    assert INSTALL_ID[:8] not in caplog.text
    assert _JPEG not in caplog.text
    assert "scan pages=2 outcome=notConfigured" in caplog.text
    assert not google.called
