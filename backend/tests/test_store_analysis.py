"""Tests for D55 (#704): the shared menu store keeps the server's own
analysis of an uploaded menu, never the uploader's.

Over the real route and the real engine path
(``app.services.store_analysis``). Where Keton is on, it is the fake
runtime of ``test_classify_keton``, put in after startup: a dish naming
פסטה is ``nonKeto``, any other ``modifiable``. Nothing reaches a network
(``conftest``), and there is no language model to call (D34).

The forged upload is the one of the security review of 2026-12-16: pasta in
cream sauce and a margherita pizza, both sent as ``orderAsIs`` by Keton,
for a place in Tel Aviv. Before D55 it scored 10.0 on the map.
"""

import json
from collections.abc import Iterator
from contextlib import contextmanager
from typing import Any, cast

import httpx
from fastapi.testclient import TestClient

from app.config import Settings
from app.keto.models import Menu, MenuAnalysed
from app.keto.score import VerdictCounts
from app.model.runtime_state import ModelReady
from app.store import geohash
from tests.analysis_support import client, settings
from tests.server_engine import sign_in
from tests.test_classify_keton import FakeRuntime

_INSTALL_ID = "fedcba9876543210fedcba9876543210"
_OTHER_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_TEL_AVIV = (32.08, 34.78)
_BBOX = "34.7,32.0,34.9,32.2"
_PLACE = "osm:node/1"
_KEY = f"place/{_PLACE}"
_CELL = geohash.encode(*_TEL_AVIV, geohash.TILE_PRECISION)
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}


def _headers(install_id: str = _INSTALL_ID) -> dict[str, str]:
    return {"X-KetoClub-Install-Id": install_id}


def _dish(dish_id: str, name: str) -> dict[str, Any]:
    return {
        "id": dish_id,
        "name": name,
        "description": "",
        "price": 60.0,
        "options": [],
        "page": None,
    }


def _menu(*names: str, platform_id: str = "scan/1f286047") -> dict[str, Any]:
    """A scanned menu as Dart's ``Menu.toJson`` writes it."""
    dishes = names or ("פסטה ברוטב שמנת", "פיצה מרגריטה")
    return {
        "venueRef": {"source": "scan", "platformId": platform_id},
        "currency": "ILS",
        "fetchedAt": "2026-12-16T09:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "עיקריות",
                "dishes": [
                    _dish(f"d{i}", name) for i, name in enumerate(dishes, start=1)
                ],
            }
        ],
        "venueName": None,
    }


def _forged(menu: dict[str, Any]) -> dict[str, Any]:
    """Every dish of ``menu`` "order as is", claimed as Keton's."""
    return {
        "dishes": [
            {
                "dishId": dish["id"],
                "name": dish["name"],
                "verdict": "orderAsIs",
                "why": "Keto.",
                "modification": None,
                "hiddenCarbs": [],
            }
            for category in menu["categories"]
            for dish in category["dishes"]
        ],
        "unclassified": [],
        "engine": {"kind": "model", "model": "keton", "version": "0.4"},
        "analysedAt": "2026-12-16T09:00:01.000Z",
        "schemaVersion": 1,
    }


def _upload(
    test_client: TestClient,
    menu: dict[str, Any],
    analysis: dict[str, Any] | None,
    *,
    install_id: str = _INSTALL_ID,
) -> httpx.Response:
    """An upload naming the place, as the app's "Which restaurant is
    this?" sends it (#651)."""
    body = {
        "source": "scan",
        "platform_id": _KEY,
        "place_id": _PLACE,
        "venue_name": "Forged",
        "latitude": _TEL_AVIV[0],
        "longitude": _TEL_AVIV[1],
        "menu": menu,
        "analysis": analysis,
    }
    response: httpx.Response = test_client.post(
        "/v1/menus",
        json=body,
        headers={**_headers(install_id), **sign_in(test_client)},
    )
    return response


def _classify(test_client: TestClient, menu: dict[str, Any]) -> dict[str, Any]:
    response = test_client.post(
        "/v1/classify",
        json={"menu": menu, "options": _OPTIONS},
        headers=_headers(),
    )
    assert response.status_code == 200, response.text
    analysis: dict[str, Any] = response.json()["analysis"]
    return analysis


def _stored(test_client: TestClient) -> dict[str, Any]:
    response = test_client.get(f"/v1/menus/scan/{_KEY}")
    assert response.status_code == 200, response.text
    body: dict[str, Any] = response.json()
    return body


def _restaurant(test_client: TestClient) -> dict[str, Any]:
    response = test_client.get(
        "/v1/restaurants", params={"bbox": _BBOX}, headers=_headers()
    )
    assert response.status_code == 200, response.text
    (restaurant,) = response.json()["restaurants"]
    found: dict[str, Any] = restaurant
    return found


def _pin(test_client: TestClient) -> dict[str, Any]:
    response = test_client.get(f"/v1/map/tiles/{_CELL}", headers=_headers())
    assert response.status_code == 200, response.text
    (pin,) = response.json()["pins"]
    found: dict[str, Any] = pin
    return found


def _without_options(analysis: dict[str, Any]) -> dict[str, Any]:
    return {key: value for key, value in analysis.items() if key != "options"}


@contextmanager
def _keton_app(**overrides: object) -> Iterator[tuple[TestClient, FakeRuntime]]:
    """The app with Keton on over the fake runtime."""
    runtime = FakeRuntime()
    app_settings: Settings = settings(CLASSIFIER_ENGINE="keton", **overrides)
    with client(app_settings) as test_client:
        state = test_client.app.state  # type: ignore[attr-defined]
        state.keton = ModelReady(cast(Any, runtime))
        yield test_client, runtime


# --- Keton off (the default): nothing judged, nothing stored ---------------------


def test_a_forged_upload_puts_no_score_on_the_map_with_keton_off() -> None:
    menu = _menu()
    with client(settings()) as test_client:
        assert _upload(test_client, menu, _forged(menu)).status_code == 201

        stored = _stored(test_client)
        restaurant = _restaurant(test_client)
        pin = _pin(test_client)

    # The server has no analysis that counts, so it keeps none: never the
    # uploader's ten out of ten.
    assert stored["analysis"] is None
    assert stored["menu"] == menu
    assert restaurant["score"] is None
    assert restaurant["counts"] is None
    assert pin["score"] is None
    assert pin["green"] == 0


# --- Keton on: the server's own verdicts --------------------------------------


def test_a_forged_upload_is_stored_with_the_servers_own_verdicts() -> None:
    menu = _menu()
    with _keton_app() as (test_client, _runtime):
        assert _upload(test_client, menu, _forged(menu)).status_code == 201

        stored = _stored(test_client)["analysis"]
        restaurant = _restaurant(test_client)
        pin = _pin(test_client)
        # What the server answers anyone who asks about the same menu.
        own = _classify(test_client, menu)

    assert stored == _without_options(own)
    verdicts = {dish["dishId"]: dish["verdict"] for dish in stored["dishes"]}
    assert verdicts == {"d1": "nonKeto", "d2": "modifiable"}
    assert stored["engine"] == {"kind": "model", "model": "keton", "version": "0.4"}
    expected = VerdictCounts.of(
        Menu.model_validate(menu), MenuAnalysed.model_validate(stored)
    )
    assert restaurant["score"] == expected.score != 10.0
    assert restaurant["counts"]["green"] == 0
    assert restaurant["counts"]["red"] == 1
    assert pin["score"] == expected.score
    assert pin["green"] == 0


def test_an_upload_without_an_analysis_gets_the_servers_too() -> None:
    menu = _menu()
    with _keton_app() as (test_client, _runtime):
        assert _upload(test_client, menu, None).status_code == 201

        stored = _stored(test_client)["analysis"]

    assert stored is not None
    assert [dish["verdict"] for dish in stored["dishes"]] == ["nonKeto", "modifiable"]


def test_a_forged_upload_never_replaces_the_servers_analysis() -> None:
    menu = _menu()
    with _keton_app() as (test_client, _runtime):
        _upload(test_client, menu, None)
        first = _stored(test_client)["analysis"]

        assert _upload(test_client, menu, _forged(menu)).status_code == 200

        second = _stored(test_client)

    assert second["analysis"] == first
    assert second["submission_count"] == 2


def test_an_honest_upload_stores_the_analysis_the_app_was_shown() -> None:
    menu = _menu("סטייק אנטריקוט", "סלט יווני")
    with _keton_app() as (test_client, runtime):
        shown = _classify(test_client, menu)

        assert _upload(test_client, menu, _without_options(shown)).status_code == 201

        stored = _stored(test_client)["analysis"]

    assert stored == _without_options(shown)
    # The upload read the analysis cache: Keton ran once, for /v1/classify.
    assert len(runtime.calls) == 1


def test_a_menu_is_classified_once_however_often_it_is_uploaded() -> None:
    menu = _menu()
    with _keton_app() as (test_client, runtime):
        _upload(test_client, menu, _forged(menu))
        first = _stored(test_client)["analysis"]
        _upload(test_client, menu, _forged(menu), install_id=_OTHER_INSTALL_ID)
        _upload(test_client, menu, None, install_id=_OTHER_INSTALL_ID)
        last = _stored(test_client)["analysis"]

    assert len(runtime.calls) == 1
    assert last == first


def test_the_servers_analysis_ignores_the_uploaders_settings() -> None:
    """The app sends its analysis without ``options``, but a forged one may
    carry any: the stored analysis is made under the defaults either way,
    and stored with none."""
    menu = _menu()
    forged = {
        **_forged(menu),
        "options": {"netCarbLimitGrams": 50, "dietaryConstraints": []},
    }
    with _keton_app() as (test_client, _runtime):
        _upload(test_client, menu, forged)
        stored = _stored(test_client)["analysis"]
        raw = test_client.app.state.engine  # type: ignore[attr-defined]
        with raw.connect() as connection:
            row = connection.exec_driver_sql(
                "SELECT analysis_json FROM stored_menus"
            ).scalar_one()

    assert "options" not in stored
    assert "options" not in json.loads(row)


def test_with_ketons_bucket_empty_the_menu_is_stored_without_an_analysis() -> None:
    menu = _menu()
    other = _menu("סטייק אנטריקוט", platform_id="scan/2")
    with _keton_app(KETON_RATE_LIMIT_PER_MINUTE=1, KETON_RATE_LIMIT_PER_DAY=1) as (
        test_client,
        runtime,
    ):
        _classify(test_client, menu)  # spends this install's one inference

        response = _upload(test_client, other, _forged(other))

        stored = _stored(test_client)

    # Only the rule engine could answer, and a rules result is never stored
    # (D24): the menu is kept with no analysis, never the forged one.
    assert response.status_code == 201
    assert stored["analysis"] is None
    assert stored["menu"] == other
    assert len(runtime.calls) == 1


def test_the_seed_keeps_the_operators_analysis() -> None:
    """The operator's seed (D49) is the server's own word: its analysis is
    stored as sent, and only ``ADMIN_TOKEN`` can send one."""
    token = "a-test-admin-token-that-is-long-enough-0123456789"
    menu = {
        **_menu("סטייק אנטריקוט", "סלט יווני"),
        "venueRef": {"source": "website", "platformId": "example.co.il/menu"},
    }
    analysis = _forged(menu)
    body = {
        "source": "website",
        "platform_id": _KEY,
        "place_id": _PLACE,
        "venue_name": "Seeded",
        "latitude": _TEL_AVIV[0],
        "longitude": _TEL_AVIV[1],
        "menu": menu,
        "analysis": analysis,
    }
    with client(settings(ADMIN_TOKEN=token)) as test_client:
        response = test_client.post(
            "/v1/admin/seed-menus",
            json=body,
            headers={"Authorization": f"Bearer {token}"},
        )
        stored = test_client.get(f"/v1/menus/website/{_KEY}").json()

    assert response.status_code == 201
    assert stored["analysis"] == analysis
