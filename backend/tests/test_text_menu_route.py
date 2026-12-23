"""Tests for ``POST /v1/text-menu`` (D18, D25, #333, #557).

The menu side is pinned by the golden paste corpus (``text_menu.json``,
exported from the Dart ``TextMenuSource``). No language model is behind the
route (#557): Gemini's old host is a respx route nested inside the autouse
network block from ``conftest``, and no test may reach it.
"""

import logging
import threading
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.keto import text_menu
from app.keto.fingerprint import fingerprint_hex
from app.keto.models import Menu, to_json
from app.models import StoredMenu
from app.schemas import ScannedMenuResponse
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    INSTALL_ID,
    client,
    database_text,
    golden,
    keton_settings,
    settings,
)

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}


def _pastes() -> list[dict[str, Any]]:
    return [
        e for e in golden("text_menu.json") if e["uncategorisedName"] == "Pasted menu"
    ]


def _paste(text_prefix: str) -> dict[str, Any]:
    entry: dict[str, Any] = next(
        e for e in _pastes() if e["text"].startswith(text_prefix)
    )
    return entry


@pytest.fixture
def google() -> Iterator[respx.Route]:
    """Gemini's old host: no test may reach it (#557)."""
    with respx.mock(assert_all_called=False) as router:
        yield router.route(host=GOOGLE_HOST).respond(500)


@pytest.fixture
def app_client() -> Iterator[TestClient]:
    with client(settings()) as test_client:
        yield test_client


def _post(
    test_client: TestClient, text: str, options: Any = None, **headers: str
) -> httpx.Response:
    return test_client.post(
        "/v1/text-menu",
        json={"text": text, "options": options or _OPTIONS},
        headers={**HEADERS, **headers},
    )


def _without_fetched_at(menu: dict[str, Any]) -> dict[str, Any]:
    return {key: value for key, value in menu.items() if key != "fetchedAt"}


@pytest.mark.parametrize(
    "entry",
    [e for e in _pastes() if e["menu"] is not None],
    ids=lambda e: e["text"][:24],
)
def test_the_menu_is_the_dart_paste_readers(
    google: respx.Route, entry: dict[str, Any]
) -> None:
    with client(settings()) as test_client:
        response = _post(test_client, entry["text"])

    assert response.status_code == 200
    body = response.json()
    assert to_json(ScannedMenuResponse.model_validate(body)) == body
    assert _without_fetched_at(body["menu"]) == _without_fetched_at(entry["menu"])
    menu = Menu.model_validate(body["menu"])
    assert body["menu"]["venueRef"] == {
        "source": "scan",
        "platformId": fingerprint_hex(menu),
    }
    assert body["menu"]["fetchedAt"] == body["analysis"]["analysedAt"]
    assert body["analysis"]["engine"] == {"kind": "rules", "reason": "notConfigured"}
    assert body["analysis"]["schemaVersion"] == 1
    assert body["analysis"]["options"] == _OPTIONS
    assert not google.called


def test_a_keton_analysis_is_cached_by_dish_text(
    keton_bundle: Path, google: respx.Route
) -> None:
    entry = _paste("Grilled salmon\nCaesar salad")
    app_settings = keton_settings(keton_bundle, KETON_SOURCES="scan")
    with client(app_settings) as test_client:
        first = _post(test_client, entry["text"])
        # The same dishes pasted with other spacing: one menu, one analysis.
        second = _post(test_client, entry["text"].replace("\n", "\r\n") + "\n\n")

    assert first.status_code == 200
    assert first.headers["X-KetoClub-Cache"] == "miss"
    analysis = first.json()["analysis"]
    assert analysis["engine"] == {"kind": "model", "model": "keton", "version": "0.4"}
    assert analysis["options"] == _OPTIONS
    assert second.headers["X-KetoClub-Cache"] == "hit"
    assert second.json()["menu"]["venueRef"] == first.json()["menu"]["venueRef"]
    assert second.json()["analysis"] == analysis
    assert not google.called


@pytest.mark.parametrize(
    "text", [e["text"] for e in _pastes() if e["menu"] is None and e["text"]]
)
def test_text_with_no_dish_is_422_and_spends_nothing(
    keton_bundle: Path, google: respx.Route, text: str
) -> None:
    app_settings = keton_settings(
        keton_bundle, KETON_SOURCES="scan", KETON_RATE_LIMIT_PER_MINUTE=0
    )
    with client(app_settings) as test_client:
        response = _post(test_client, text)
    assert response.status_code == 422
    assert response.json() == {"reason": "noDishesFound", "status_code": 422}
    assert not google.called


def test_the_text_is_read_off_the_event_loop(
    app_client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    """#808: the longest text allowed takes seconds to read, and the server
    answers others meanwhile."""
    readers: list[str] = []
    parse = text_menu.parse

    def recorded(*args: Any, **kwargs: Any) -> Menu | None:
        readers.append(threading.current_thread().name)
        return parse(*args, **kwargs)

    monkeypatch.setattr(text_menu, "parse", recorded)

    assert _post(app_client, "Grilled salmon 68\nGreek salad 48").status_code == 200
    assert len(readers) == 1
    assert readers[0].startswith("asyncio_")


def test_an_empty_keton_bucket_is_the_rules_rate_limited(
    keton_bundle: Path, google: respx.Route
) -> None:
    """Not a 429 (#557): a pasted menu is always answered."""
    app_settings = keton_settings(
        keton_bundle, KETON_SOURCES="scan", KETON_RATE_LIMIT_PER_MINUTE=0
    )
    with client(app_settings) as test_client:
        response = _post(test_client, "Steak\nPasta carbonara")
    assert response.status_code == 200
    assert response.headers["X-KetoClub-Cache"] == "bypass"
    analysis = response.json()["analysis"]
    assert analysis["engine"] == {"kind": "rules", "reason": "rateLimited"}
    assert [d["verdict"] for d in analysis["dishes"]] == ["orderAsIs", "nonKeto"]
    assert not google.called


def test_with_keton_off_a_paste_is_the_rules_not_configured(
    app_client: TestClient, google: respx.Route
) -> None:
    response = _post(app_client, "Steak\nPasta carbonara")
    assert response.status_code == 200
    assert response.headers["X-KetoClub-Cache"] == "bypass"
    analysis = response.json()["analysis"]
    assert analysis["engine"] == {"kind": "rules", "reason": "notConfigured"}
    assert [d["verdict"] for d in analysis["dishes"]] == ["orderAsIs", "nonKeto"]
    assert not google.called


@pytest.mark.parametrize(
    "body",
    [
        {"text": "", "options": _OPTIONS},
        {"text": "x" * 100_001, "options": _OPTIONS},
        {
            "text": "Steak",
            "options": {"netCarbLimitGrams": 6, "dietaryConstraints": ["?"]},
        },
        {"text": "Steak"},
    ],
)
def test_a_body_outside_the_contract_is_422(
    app_client: TestClient, body: dict[str, Any]
) -> None:
    response = app_client.post("/v1/text-menu", json=body, headers=HEADERS)
    assert response.status_code == 422
    assert "detail" in response.json()


def test_credentials_are_refused(app_client: TestClient) -> None:
    with_auth = _post(app_client, "Steak", Authorization="Bearer x")
    assert with_auth.status_code == 400
    missing = app_client.post(
        "/v1/text-menu", json={"text": "Steak", "options": _OPTIONS}
    )
    assert missing.status_code == 400
    assert missing.json()["reason"] == "badResponse"


def test_the_install_id_is_in_no_row_and_no_log_line(
    keton_bundle: Path,
    google: respx.Route,
    caplog: pytest.LogCaptureFixture,
) -> None:
    entry = _paste("Grilled salmon\nCaesar salad")
    app_settings = keton_settings(keton_bundle, KETON_SOURCES="scan")
    with client(app_settings) as test_client, caplog.at_level(logging.DEBUG):
        assert _post(test_client, entry["text"]).status_code == 200
        engine = test_client.app.state.engine  # type: ignore[attr-defined]
        dumped = database_text(engine)
        with Session(engine) as session:
            stored = session.scalar(select(func.count()).select_from(StoredMenu))

    assert INSTALL_ID[:8] not in caplog.text
    assert dumped
    assert INSTALL_ID not in dumped and INSTALL_ID[:8] not in dumped
    # /v1/text-menu never writes the shared menu store.
    assert stored == 0
    assert not google.called


def test_with_scan_unlisted_a_paste_is_the_rules(
    keton_bundle: Path, google: respx.Route
) -> None:
    """A paste is ``scan``; unlisted in ``KETON_SOURCES``, the rules (#536)."""
    entry = _paste("Grilled salmon\nCaesar salad")
    with client(keton_settings(keton_bundle, KETON_SOURCES="wolt")) as test_client:
        response = _post(test_client, entry["text"])

    assert response.status_code == 200
    assert response.headers["X-KetoClub-Cache"] == "bypass"
    assert response.json()["analysis"]["engine"] == {
        "kind": "rules",
        "reason": "notConfigured",
    }
    assert not google.called


def test_a_paste_is_answered_by_keton_by_default(
    keton_bundle: Path, google: respx.Route
) -> None:
    """#546's allow-list step: listed, a pasted menu reaches Keton, and
    ``scan`` is on the default list since the owner's decision on #504."""
    entry = _paste("Grilled salmon\nCaesar salad")
    with client(keton_settings(keton_bundle)) as test_client:
        first = _post(test_client, entry["text"])
        second = _post(test_client, entry["text"])

    assert first.status_code == 200
    assert first.headers["X-KetoClub-Cache"] == "miss"
    body = first.json()
    assert to_json(ScannedMenuResponse.model_validate(body)) == body
    assert body["menu"]["venueRef"]["source"] == "scan"
    analysis = body["analysis"]
    assert analysis["engine"] == {"kind": "model", "model": "keton", "version": "0.4"}
    assert analysis["options"] == _OPTIONS
    menu = Menu.model_validate(body["menu"])
    assert {d["dishId"] for d in analysis["dishes"]} <= {
        d.id for d in menu.all_dishes()
    }
    assert second.headers["X-KetoClub-Cache"] == "hit"
    assert not google.called
