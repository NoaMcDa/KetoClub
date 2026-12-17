"""The read budget (D47): what one screen costs in Firestore document reads.

The app runs on the Firestore store over ``InMemoryDocuments`` wrapped in
``CountingDocuments``, which counts reads the way Firestore bills them
(one per document asked for, found or not; one per query result, at least
one per query). The budget, from the owner-approved spec:

- opening the map, a 3 x 3 block of tiles around the user: at most 9 reads,
  and none again within the 10-minute cache;
- a cluster cell (zoomed out): 1 read;
- a restaurant page: at most 2 reads.
"""

import time
from collections.abc import Iterator
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.store import geohash
from app.store.documents import CountingDocuments, InMemoryDocuments
from app.store.firestore_store import FirestoreStore
from tests.server_engine import sign_in
from tests.store_support import JAFFA, MIXED, TEL_AVIV, menu

_HEADERS = {"X-KetoClub-Install-Id": "0123456789abcdef0123456789abcdef"}


def _settings() -> Settings:
    return Settings(  # type: ignore[call-arg]
        DATABASE_URL="sqlite:///:memory:",
        RATE_LIMIT_PER_MINUTE=1000,
        RATE_LIMIT_PER_DAY=10000,
        MAP_TILES_RATE_LIMIT_PER_MINUTE=1000,
        RESTAURANTS_RATE_LIMIT_PER_MINUTE=1000,
    )


@pytest.fixture
def counted() -> Iterator[tuple[TestClient, CountingDocuments]]:
    settings = _settings()
    app = create_app(settings=settings)
    documents = CountingDocuments(InMemoryDocuments())
    store = FirestoreStore(documents, settings)
    app.state.store = store
    with TestClient(app) as client:
        # The startup refresh is a background task: let it finish first.
        deadline = time.monotonic() + 5
        while store._refresh is not None and not store._refresh.done():
            assert time.monotonic() < deadline
            time.sleep(0.01)
        yield client, documents


def _store(client: TestClient, platform_id: str, at: tuple[float, float]) -> None:
    body: dict[str, Any] = {
        "source": "scan",
        "platform_id": platform_id,
        "venue_name": platform_id,
        "city": "תל אביב",
        # The menu is this venue's, as the app sends it (#688).
        "menu": {
            **menu(),
            "venueRef": {"source": "scan", "platformId": platform_id},
        },
        "analysis": MIXED,
        "latitude": at[0],
        "longitude": at[1],
    }
    response = client.post(
        "/v1/menus", json=body, headers={**_HEADERS, **sign_in(client)}
    )
    assert response.status_code == 201, response.text


def _block(centre: tuple[float, float]) -> list[str]:
    """The 3 x 3 geohash5 cells around ``centre``."""
    cell = geohash.encode(*centre, geohash.TILE_PRECISION)
    west, south, east, north = geohash.bounds(cell)
    middle_lat, middle_lng = (south + north) / 2, (west + east) / 2
    height, width = north - south, east - west
    return [
        geohash.encode(
            middle_lat + row * height,
            middle_lng + column * width,
            geohash.TILE_PRECISION,
        )
        for row in (-1, 0, 1)
        for column in (-1, 0, 1)
    ]


def test_opening_the_map_reads_one_document_a_tile_at_most_nine(
    counted: tuple[TestClient, CountingDocuments],
) -> None:
    client, documents = counted
    _store(client, "place/a", TEL_AVIV)
    _store(client, "place/b", JAFFA)
    cells = _block(TEL_AVIV)
    assert len(set(cells)) == 9

    before = documents.count.reads
    answers = [client.get(f"/v1/map/tiles/{cell}", headers=_HEADERS) for cell in cells]
    first_open = documents.count.reads - before

    assert all(answer.status_code == 200 for answer in answers)
    assert sum(len(answer.json()["pins"]) for answer in answers) >= 1
    assert first_open <= 9

    before = documents.count.reads
    for cell in cells:
        client.get(f"/v1/map/tiles/{cell}", headers=_HEADERS)
    assert documents.count.reads - before == 0


def test_a_cluster_cell_is_one_read(
    counted: tuple[TestClient, CountingDocuments],
) -> None:
    client, documents = counted
    _store(client, "place/a", TEL_AVIV)
    _store(client, "place/b", JAFFA)
    cell4 = geohash.encode(*TEL_AVIV, geohash.CLUSTER_PRECISION)

    before = documents.count.reads
    response = client.get(f"/v1/map/clusters/{cell4}", headers=_HEADERS)

    assert response.status_code == 200
    assert response.json()["clusters"]
    assert documents.count.reads - before == 1


def test_a_restaurant_page_is_at_most_two_reads(
    counted: tuple[TestClient, CountingDocuments],
) -> None:
    client, documents = counted
    _store(client, "place/a", TEL_AVIV)

    before = documents.count.reads
    response = client.get("/v1/restaurants/scan/place%2Fa", headers=_HEADERS)

    assert response.status_code == 200, response.text
    assert documents.count.reads - before <= 2


def test_a_stored_menu_is_one_read(
    counted: tuple[TestClient, CountingDocuments],
) -> None:
    client, documents = counted
    _store(client, "place/a", TEL_AVIV)

    before = documents.count.reads
    response = client.get("/v1/menus/scan/place%2Fa", headers=_HEADERS)

    assert response.status_code == 200, response.text
    assert documents.count.reads - before == 1


def test_an_upload_reads_and_writes_a_bounded_set(
    counted: tuple[TestClient, CountingDocuments],
) -> None:
    client, documents = counted
    reads, writes = documents.count.reads, documents.count.writes

    _store(client, "place/a", TEL_AVIV)

    # Whether the place is already on the map (D62: a replacement waits
    # for review): its menu and restaurant. Then the upsert's own:
    # restaurant and menu, then one tile and one cluster cell.
    assert documents.count.reads - reads == 6
    # The menu, the restaurant, the tile and the cluster cell.
    assert documents.count.writes - writes == 4
