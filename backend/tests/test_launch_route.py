"""The whole contributor's route over HTTP (#830): sign in, share a menu, see
it on the map, report it, and the owner's approval.

One test per half, on every store: SQL, Firestore's rules in memory, and
Google's Firestore emulator (CI's emulator job names this file; skipped where
no emulator runs). Each step alone has its own suite; this one holds the
steps together, in one app over one store. Firebase is a stand-in
(``tests.server_engine.sign_in``) and so is Keton: no request leaves the
machine.
"""

from collections.abc import Iterator
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.store import geohash
from app.store.documents import InMemoryDocuments
from app.store.firestore_store import FirestoreStore
from tests.server_engine import judge_honestly, sign_in, stand_in_engine
from tests.store_support import (
    ALL_GREEN,
    MIXED,
    STORE_KINDS,
    TEL_AVIV,
    emulator_documents,
    menu,
    require_emulator,
    store_settings,
)

_ADMIN_TOKEN = "a-test-admin-token-of-at-least-32-characters"
_ADMIN = {"Authorization": f"Bearer {_ADMIN_TOKEN}"}
_DINER = {"X-KetoClub-Install-Id": "0123456789abcdef0123456789abcdef"}
_OTHER_DINER = {"X-KetoClub-Install-Id": "fedcba9876543210fedcba9876543210"}
_PLACE = {"source": "scan", "platform_id": "place/osm:node/42"}
_CELL = geohash.encode(*TEL_AVIV, geohash.TILE_PRECISION)


def _settings() -> Settings:
    return store_settings(ADMIN_TOKEN=_ADMIN_TOKEN, FIREBASE_PROJECT_ID="ketoclub-test")


@pytest.fixture(params=STORE_KINDS)
def client(request: pytest.FixtureRequest) -> Iterator[TestClient]:
    settings = _settings()
    app = create_app(settings=settings)
    if request.param == "firestore-memory":
        app.state.store = FirestoreStore(InMemoryDocuments(), settings)
    elif request.param == "firestore-emulator":
        require_emulator()
        app.state.store = FirestoreStore(emulator_documents(), settings)
    with TestClient(app) as test_client:
        stand_in_engine(test_client)
        yield test_client


def _share(
    client: TestClient, analysis: dict[str, Any], first_dish: str | None = None
) -> Any:
    """The signed-in diner's upload of a scanned menu, named and placed."""
    shared = menu()
    shared["venueRef"]["platformId"] = _PLACE["platform_id"]
    if first_dish is not None:
        shared["categories"][0]["dishes"][0]["name"] = first_dish
    body = {
        **_PLACE,
        "venue_name": "Hamosad",
        "city": "Tel Aviv",
        "address": "Herzl 5",
        "place_id": "osm:node/42",
        "latitude": TEL_AVIV[0],
        "longitude": TEL_AVIV[1],
        "menu": shared,
        "analysis": analysis,
    }
    judge_honestly(client, body)
    return client.post("/v1/menus", json=body, headers={**_DINER, **sign_in(client)})


def _pins(client: TestClient) -> list[dict[str, Any]]:
    """What another diner's map shows of central Tel Aviv."""
    answer = client.get(f"/v1/map/tiles/{_CELL}", headers=_OTHER_DINER)
    assert answer.status_code == 200, answer.text
    pins: list[dict[str, Any]] = answer.json()["pins"]
    return pins


def _bubbles(client: TestClient) -> list[int]:
    answer = client.get(f"/v1/map/clusters/{_CELL[:4]}", headers=_OTHER_DINER)
    assert answer.status_code == 200, answer.text
    return [cluster["count"] for cluster in answer.json()["clusters"]]


def _page(client: TestClient) -> Any:
    return client.get(
        f"/v1/restaurants/{_PLACE['source']}/{_PLACE['platform_id']}",
        headers=_OTHER_DINER,
    )


def _queue(client: TestClient) -> list[dict[str, Any]]:
    answer = client.get("/v1/admin/queue", headers=_ADMIN)
    assert answer.status_code == 200, answer.text
    items: list[dict[str, Any]] = answer.json()["items"]
    return items


def _approve(client: TestClient, item: dict[str, Any]) -> None:
    answer = client.post(
        f"/v1/admin/contributions/{item['id']}/review",
        json={"action": "approve"},
        headers=_ADMIN,
    )
    assert answer.status_code == 200, answer.text
    assert answer.json()["status"] == "approved"


def _sign_in_and_share(client: TestClient) -> None:
    """The first steps of both halves, checked: an empty map, a sign-in, a
    share, and the restaurant on every diner's map."""
    # Browsing needs no account, and reading the empty map first keeps its
    # answer in memory: the share must replace it.
    assert _pins(client) == []
    assert _bubbles(client) == []
    refused = client.post("/v1/menus", json={}, headers=_DINER)
    assert refused.status_code == 401

    account = {**_DINER, **sign_in(client)}
    assert client.get("/v1/me", headers=account).status_code == 200

    shared = _share(client, MIXED)

    assert shared.status_code == 201, shared.text
    [pin] = _pins(client)
    assert (pin["name"], pin["score"], pin["green"]) == ("Hamosad", 5.0, 1)
    assert _bubbles(client) == [1]
    page = _page(client)
    assert page.status_code == 200, page.text
    assert page.json()["analysis"]["engine"]["model"] == "keton"
    assert _queue(client) == []


def test_a_shared_menu_is_on_the_map_until_an_approved_report_takes_it_off(
    client: TestClient,
) -> None:
    _sign_in_and_share(client)

    # Another diner reports it, with no account. It waits, and stays shown.
    reported = client.post(
        "/v1/reports",
        json={"restaurant": _PLACE, "reason": "closed"},
        headers=_OTHER_DINER,
    )
    assert reported.status_code == 202, reported.text
    assert len(_pins(client)) == 1
    [item] = _queue(client)
    assert (item["kind"], item["report_reasons"]) == (
        "restaurantReport",
        {"closed": 1},
    )

    _approve(client, item)

    assert _queue(client) == []
    assert _pins(client) == []
    assert _bubbles(client) == []
    assert _page(client).status_code == 404


def test_a_shared_change_waits_until_the_owner_approves_it(
    client: TestClient,
) -> None:
    _sign_in_and_share(client)

    # Another menu of the same place would change what everyone sees.
    second = _share(client, ALL_GREEN, first_dish="סטייק פילה")

    assert second.status_code == 202, second.text
    assert second.json()["queued"] is True
    [pin] = _pins(client)
    assert pin["score"] == 5.0
    [item] = _queue(client)
    assert item["kind"] == "menuReplacement"
    assert item["from_account"] is True

    _approve(client, item)

    assert _queue(client) == []
    [pin] = _pins(client)
    assert (pin["score"], pin["green"]) == (10.0, 3)
    dishes = _page(client).json()["menu"]["categories"][0]["dishes"]
    assert dishes[0]["name"] == "סטייק פילה"
