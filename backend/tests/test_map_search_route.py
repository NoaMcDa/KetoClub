"""Tests for ``GET /v1/map/search`` (D101): a restaurant by name, from a list
of pins kept in memory. The matching cases are shared with the app
(``test/fixtures/map/name_search.json``)."""

import json
import logging
import time
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from app.services.map_search import (
    SEARCH_MAX_RESULTS,
    NamedPin,
    find,
    query_words,
)
from app.services.tile_cache import TileCache
from app.store import geohash
from app.store.base import Pin
from app.store.documents import CountingDocuments, InMemoryDocuments
from app.store.firestore_store import FirestoreStore
from tests.constants import settings_with
from tests.server_engine import judge_honestly, sign_in, stand_in_engine, trust_uploader
from tests.store_support import HAIFA, MIXED, TEL_AVIV, menu

_CASES = json.loads(
    (
        Path(__file__).parents[2] / "test" / "fixtures" / "map" / "name_search.json"
    ).read_text(encoding="utf-8")
)
_SEARCH = "/v1/map/search"


@pytest.fixture
def client() -> Iterator[TestClient]:
    app = create_app(settings=settings_with(DATABASE_URL="sqlite:///:memory:"))
    with TestClient(app) as test_client:
        stand_in_engine(test_client)
        yield test_client


def _store(
    client: TestClient,
    key: str,
    name: str,
    at: tuple[float, float] = TEL_AVIV,
) -> None:
    body: dict[str, Any] = {
        "source": "scan",
        "platform_id": key,
        "venue_name": name,
        "city": "תל אביב",
        "menu": {**menu(), "venueRef": {"source": "scan", "platformId": key}},
        "analysis": MIXED,
        "latitude": at[0],
        "longitude": at[1],
    }
    judge_honestly(client, body)
    response = client.post("/v1/menus", json=body, headers=sign_in(client))
    assert response.status_code in (200, 201), response.text


def _search(client: TestClient, name: str) -> httpx.Response:
    response: httpx.Response = client.get(_SEARCH, params={"name": name})
    return response


def _names(client: TestClient, name: str) -> list[str]:
    response = _search(client, name)
    assert response.status_code == 200, response.text
    return [pin["name"] for pin in response.json()["pins"]]


def _pin(id_: str, name: str) -> Pin:
    return Pin(id=id_, name=name, lat=32, lng=34, score=None, green=0, source="scan")


# --- the matching ---------------------------------------------------------------


@pytest.mark.parametrize("case", _CASES["cases"], ids=lambda case: case["why"])
def test_the_cases_the_app_answers_alike(case: dict[str, Any]) -> None:
    pins = [
        NamedPin.of(_pin(entry["id"], entry["name"])) for entry in _CASES["restaurants"]
    ]

    words = query_words(case["typed"])

    found = None if words is None else [pin.id for pin in find(pins, words)]
    assert found == case["ids"]


# --- the route -------------------------------------------------------------------


def test_a_restaurant_anywhere_is_answered_as_its_tile_answers_it(
    client: TestClient,
) -> None:
    _store(client, "place/a", "Example Grill", HAIFA)
    _store(client, "place/b", "Made up sushi")

    response = _search(client, "grill")

    cell = geohash.encode(*HAIFA, geohash.TILE_PRECISION)
    tile = client.get(f"/v1/map/tiles/{cell}").json()["pins"]
    assert response.status_code == 200
    assert response.json() == {"pins": tile, "more": False}
    assert response.headers["cache-control"] == "no-store"


def test_nothing_by_that_name_is_200_with_no_pins(client: TestClient) -> None:
    assert _search(client, "nowhere").json() == {"pins": [], "more": False}


def test_it_answers_the_first_ten_and_says_there_are_more(client: TestClient) -> None:
    for number in range(SEARCH_MAX_RESULTS + 1):
        _store(client, f"place/{number}", f"Chain {number:02d}")

    body = _search(client, "chain").json()

    assert [pin["name"] for pin in body["pins"]] == [
        f"Chain {number:02d}" for number in range(SEARCH_MAX_RESULTS)
    ]
    assert body["more"] is True


@pytest.mark.parametrize("name", ["", "a", " ' ", "x" * 81])
def test_a_text_too_short_or_too_long_is_400(client: TestClient, name: str) -> None:
    response = _search(client, name)

    assert response.status_code == 400
    assert response.json()["reason"] == "badResponse"


def test_an_authorization_header_is_refused(client: TestClient) -> None:
    response = client.get(
        _SEARCH, params={"name": "grill"}, headers={"Authorization": "Bearer x"}
    )

    assert response.status_code == 400


def test_neither_the_typed_text_nor_a_name_is_logged(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    _store(client, "place/a", "Zanzibarium Grill")
    with caplog.at_level(logging.DEBUG, logger="ketoclub"):
        assert _names(client, "zanzibar") == ["Zanzibarium Grill"]
        _search(client, "z")

    lines = [
        record.getMessage()
        for record in caplog.records
        if record.name.startswith("ketoclub")
    ]
    assert any("map search pins=1 found=1" in line for line in lines)
    assert not any("zan" in line.lower() for line in lines)
    for record in caplog.records:
        if record.name.startswith("ketoclub"):
            assert "zan" not in str(record.__dict__).lower()


def test_uvicorns_line_loses_the_typed_text() -> None:
    record = logging.LogRecord(
        "uvicorn.access",
        logging.INFO,
        "",
        0,
        '%s - "%s %s HTTP/%s" %d',
        ("203.0.113.1:1", "GET", f"{_SEARCH}?name=zanzibar", "1.1", 200),
        None,
    )

    assert logging.getLogger("uvicorn.access").filter(record)

    assert "zanzibar" not in record.getMessage()


# --- the list in memory ------------------------------------------------------------


def test_what_an_upload_changed_is_found_at_once(client: TestClient) -> None:
    _store(client, "place/a", "Old Grill")
    assert _names(client, "grill") == ["Old Grill"]

    _store(client, "place/b", "New Grill")
    assert _names(client, "grill") == ["New Grill", "Old Grill"]

    # A replacement goes live only from a trusted sender (D62).
    trust_uploader(client)
    _store(client, "place/a", "Renamed Bistro")
    assert _names(client, "grill") == ["New Grill"]


def test_the_list_is_kept_as_long_as_a_cell(client: TestClient) -> None:
    now = [1000.0]
    cache: TileCache = client.app.state.map_tile_cache  # type: ignore[attr-defined]
    cache.names._clock = lambda: now[0]
    store = client.app.state.store  # type: ignore[attr-defined]
    every_pin, reads = store.tiles.every_pin, []

    async def counted() -> list[Pin]:
        reads.append(1)
        pins: list[Pin] = await every_pin()
        return pins

    store.tiles.every_pin = counted

    for seconds, expected in ((0, 1), (599, 1), (2, 2)):
        now[0] += seconds
        _search(client, "grill")
        assert len(reads) == expected


def test_a_search_reads_the_store_once_and_then_not_at_all() -> None:
    """On the document store: one read a tile that holds a restaurant."""
    app = create_app(settings=settings_with(DATABASE_URL="sqlite:///:memory:"))
    documents = CountingDocuments(InMemoryDocuments())
    store = FirestoreStore(documents)
    app.state.store = store
    with TestClient(app) as client:
        # The startup refresh is a background task: let it finish first.
        deadline = time.monotonic() + 5
        while store._refresh is not None and not store._refresh.done():
            assert time.monotonic() < deadline
            time.sleep(0.01)
        stand_in_engine(client)
        _store(client, "place/a", "Example Grill")
        _store(client, "place/b", "Second Grill")
        _store(client, "place/c", "Far Grill", HAIFA)

        before = documents.count.reads
        assert len(_names(client, "grill")) == 3
        assert documents.count.reads - before == 2

        before = documents.count.reads
        _names(client, "second")
        assert documents.count.reads == before


async def test_forgetting_a_cell_while_the_names_are_read_keeps_neither() -> None:
    cache = TileCache(600)
    held = [_pin("a", "Old")]

    async def read() -> list[Pin]:
        pins = list(held)
        cache.forget(["sv8wr"])
        return pins

    assert [entry.name for entry in await cache.names.pins(read)] == ["old"]
    assert len(cache.names) == 0
