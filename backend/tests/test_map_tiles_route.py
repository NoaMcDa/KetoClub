"""Tests for ``GET /v1/map/tiles/{cell}`` and ``GET /v1/map/clusters/{cell4}``
(D47): the map read a cell at a time, with ETags and a 10-minute cache.

Restaurants are stored through ``POST /v1/menus``, as the app stores them,
on the SQL store (the default), honestly: the server's engine is a
stand-in that judges each menu as its upload says (``tests/server_engine.py``,
D55). The read budget, which only a document store has, is
``test_map_read_budget.py``'s.
"""

import logging
from collections.abc import Iterator
from contextlib import contextmanager
from typing import Any

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.store import geohash
from app.store.base import StoreFullError
from tests.server_engine import judge_honestly, sign_in, stand_in_engine, trust_uploader
from tests.store_support import ALL_GREEN, HAIFA, JAFFA, MIXED, TEL_AVIV, menu

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_HEADERS = {"X-KetoClub-Install-Id": _INSTALL_ID}
_CELL = geohash.encode(*TEL_AVIV, geohash.TILE_PRECISION)
_CELL4 = _CELL[:4]


def _settings(**overrides: object) -> Settings:
    fields: dict[str, object] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "RATE_LIMIT_PER_MINUTE": 1000,
        "RATE_LIMIT_PER_DAY": 10000,
    }
    fields.update(overrides)
    return Settings(**fields)  # type: ignore[arg-type]


class _Clock:
    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


@contextmanager
def _client(settings: Settings | None = None) -> Iterator[TestClient]:
    with TestClient(create_app(settings=settings or _settings())) as client:
        stand_in_engine(client)
        yield client


@pytest.fixture
def client() -> Iterator[TestClient]:
    with _client() as test_client:
        yield test_client


def _store(
    client: TestClient,
    platform_id: str,
    *,
    source: str = "scan",
    at: tuple[float, float] | None = TEL_AVIV,
    analysis: dict[str, Any] | None = MIXED,
    **extra: Any,
) -> httpx.Response:
    body: dict[str, Any] = {
        "source": source,
        "platform_id": platform_id,
        "venue_name": f"Restaurant {platform_id}",
        "city": "תל אביב",
        "menu": menu(),
        "analysis": analysis,
    }
    if at is not None:
        body["latitude"], body["longitude"] = at
    if "menu" not in extra:
        # The menu is this venue's, as the app sends it (#688).
        body["menu"] = {
            **body["menu"],
            "venueRef": {"source": source, "platformId": platform_id.strip()},
        }
    body.update(extra)
    # An honest upload: the server judges the menu as it says (D55).
    judge_honestly(client, body)
    response: httpx.Response = client.post(
        "/v1/menus", json=body, headers={**_HEADERS, **sign_in(client)}
    )
    return response


def _tile(
    client: TestClient, cell: str = _CELL, headers: dict[str, str] | None = None
) -> httpx.Response:
    response: httpx.Response = client.get(
        f"/v1/map/tiles/{cell}", headers=_HEADERS if headers is None else headers
    )
    return response


def _clusters(
    client: TestClient, cell4: str = _CELL4, headers: dict[str, str] | None = None
) -> httpx.Response:
    response: httpx.Response = client.get(
        f"/v1/map/clusters/{cell4}", headers=_HEADERS if headers is None else headers
    )
    return response


# --- tiles ---------------------------------------------------------------------


def test_a_tile_answers_its_pins_in_the_contract_shape(client: TestClient) -> None:
    assert _store(client, "place/osm:node/123").status_code == 201

    response = _tile(client)

    assert response.status_code == 200
    assert response.headers["content-type"] == "application/json"
    body = response.json()
    assert body == {
        "cell": _CELL,
        "pins": [
            {
                "id": "place_osm:node%2F123",
                "name": "Restaurant place/osm:node/123",
                "lat": TEL_AVIV[0],
                "lng": TEL_AVIV[1],
                "score": body["pins"][0]["score"],
                "green": 1,
                "source": "scan",
            }
        ],
    }
    assert isinstance(body["pins"][0]["score"], float)


def test_an_empty_cell_is_200_with_no_pins(client: TestClient) -> None:
    response = _tile(client, "sv8wr")

    assert response.status_code == 200
    assert response.json() == {"cell": "sv8wr", "pins": []}


def test_a_menu_with_no_analysis_has_a_null_score(client: TestClient) -> None:
    _store(client, "scan/a", analysis=None)

    [pin] = _tile(client).json()["pins"]

    assert pin["score"] is None
    assert pin["green"] == 0


def test_the_upload_origin_is_the_pin_source(client: TestClient) -> None:
    assert _store(client, "scan/pasted", origin="paste").status_code == 201
    assert _store(client, "scan/pdf", origin="pdf").status_code == 201
    assert (
        _store(client, "site.example/menu", source="website", origin="pdf").status_code
        == 201
    )
    assert _store(client, "site.example/home", source="website").status_code == 201

    sources = {pin["id"]: pin["source"] for pin in _tile(client).json()["pins"]}

    assert sources == {
        "ref_scan_scan%2Fpasted": "paste",
        "ref_scan_scan%2Fpdf": "pdf",
        "ref_website_site.example%2Fmenu": "pdf",
        "ref_website_site.example%2Fhome": "website",
    }


@pytest.mark.parametrize(
    ("source", "origin"),
    [
        ("scan", "seed"),
        ("scan", "website"),
        ("website", "paste"),
        ("website", "scan"),
        ("scan", "photo"),
    ],
)
def test_an_origin_the_source_cannot_have_is_422(
    client: TestClient, source: str, origin: str
) -> None:
    response = _store(client, "x/1", source=source, origin=origin)

    assert response.status_code == 422
    assert _tile(client).json()["pins"] == []


@pytest.mark.parametrize(
    "cell",
    ["sv8w", "sv8wrr", "SV8WR", "sv8wa", "sv8wi", "sv8wl", "sv8wo", "sv8w-", "sv8w%20"],
)
def test_a_cell_that_is_not_a_geohash5_is_400(client: TestClient, cell: str) -> None:
    response = _tile(client, cell)

    assert response.status_code == 400
    assert response.json()["reason"] == "badResponse"


# --- ETags -----------------------------------------------------------------------


def test_a_tile_has_an_etag_and_no_cache(client: TestClient) -> None:
    _store(client, "scan/a")

    response = _tile(client)

    assert response.headers["cache-control"] == "no-cache"
    etag = response.headers["etag"]
    assert etag.startswith('"') and etag.endswith('"')
    assert _tile(client).headers["etag"] == etag


@pytest.mark.parametrize(
    "header", ["{etag}", "W/{etag}", '"other", {etag}', "*", " {etag} "]
)
def test_a_matching_if_none_match_is_304_with_no_body(
    client: TestClient, header: str
) -> None:
    _store(client, "scan/a")
    etag = _tile(client).headers["etag"]

    response = _tile(
        client, headers={**_HEADERS, "If-None-Match": header.format(etag=etag)}
    )

    assert response.status_code == 304
    assert response.content == b""
    assert response.headers["etag"] == etag
    assert response.headers["cache-control"] == "no-cache"


def test_a_stale_if_none_match_gets_the_new_body(client: TestClient) -> None:
    _store(client, "scan/a")
    etag = _tile(client).headers["etag"]
    _store(client, "scan/b")

    response = _tile(client, headers={**_HEADERS, "If-None-Match": etag})

    assert response.status_code == 200
    assert response.headers["etag"] != etag
    assert len(response.json()["pins"]) == 2


def test_an_empty_cell_has_an_etag_too(client: TestClient) -> None:
    etag = _tile(client, "sv8wr").headers["etag"]

    response = _tile(client, "sv8wr", headers={**_HEADERS, "If-None-Match": etag})

    assert response.status_code == 304


# --- the in-memory cache ---------------------------------------------------------


def test_a_tile_is_kept_for_ten_minutes(monkeypatch: pytest.MonkeyPatch) -> None:
    clock = _Clock()
    with _client() as client:
        cache = client.app.state.map_tile_cache  # type: ignore[attr-defined]
        cache._clock = clock
        _store(client, "scan/a")
        reads: list[str] = []
        store = client.app.state.store  # type: ignore[attr-defined]
        tile = store.tiles.tile

        async def counted(cell: str) -> Any:
            reads.append(cell)
            return await tile(cell)

        monkeypatch.setattr(store.tiles, "tile", counted)

        first = _tile(client).json()
        clock.now += 599
        assert _tile(client).json() == first
        assert reads == [_CELL]
        clock.now += 2
        _tile(client)
        assert reads == [_CELL, _CELL]


def test_the_cache_time_is_a_setting() -> None:
    assert _settings().MAP_TILES_CACHE_SECONDS == 600
    with _client(_settings(MAP_TILES_CACHE_SECONDS=0)) as client:
        cache = client.app.state.map_tile_cache  # type: ignore[attr-defined]
        _tile(client)
        assert len(cache) == 0


def test_an_upload_forgets_the_cells_it_changed(client: TestClient) -> None:
    _store(client, "scan/a")
    assert len(_tile(client).json()["pins"]) == 1
    assert _clusters(client).json()["clusters"][0]["count"] == 1

    _store(client, "scan/b")

    assert len(_tile(client).json()["pins"]) == 2
    assert _clusters(client).json()["clusters"][0]["count"] == 2


def test_a_move_forgets_the_old_cell_too(client: TestClient) -> None:
    _store(client, "scan/a")
    assert len(_tile(client).json()["pins"]) == 1
    # A move is a replacement: only a trusted uploader's goes live (D62).
    trust_uploader(client)

    _store(client, "scan/a", at=HAIFA)

    assert _tile(client).json()["pins"] == []
    haifa = geohash.encode(*HAIFA, geohash.TILE_PRECISION)
    assert [pin["id"] for pin in _tile(client, haifa).json()["pins"]] == [
        "ref_scan_scan%2Fa"
    ]


# --- clusters --------------------------------------------------------------------


def test_clusters_answer_each_non_empty_child(client: TestClient) -> None:
    west, south, east, north = geohash.bounds(_CELL)
    inside = ((south + north) / 2, (west + east) / 2)
    _store(client, "scan/a")
    _store(client, "scan/b", at=inside)
    _store(client, "scan/c", at=JAFFA)
    _store(client, "scan/far", at=HAIFA)

    response = _clusters(client)

    assert response.status_code == 200
    assert response.headers["cache-control"] == "no-cache"
    body = response.json()
    assert body["cell"] == _CELL4
    by_cell = {entry["cell"]: entry for entry in body["clusters"]}
    assert [entry["cell"] for entry in body["clusters"]] == sorted(by_cell)
    assert set(body["clusters"][0]) == {"cell", "count", "lat", "lng"}
    assert by_cell[_CELL]["count"] == 2
    assert by_cell[_CELL]["lat"] == pytest.approx((TEL_AVIV[0] + inside[0]) / 2)
    assert by_cell[_CELL]["lng"] == pytest.approx((TEL_AVIV[1] + inside[1]) / 2)
    assert all(cell.startswith(_CELL4) for cell in by_cell)
    assert geohash.encode(*HAIFA, 5) not in by_cell


def test_an_empty_cluster_cell_is_200_with_none(client: TestClient) -> None:
    response = _clusters(client, "sv8w")

    assert response.json() == {"cell": "sv8w", "clusters": []}


def test_clusters_have_etags(client: TestClient) -> None:
    _store(client, "scan/a")
    etag = _clusters(client).headers["etag"]

    response = _clusters(client, headers={**_HEADERS, "If-None-Match": etag})

    assert response.status_code == 304
    assert response.content == b""


@pytest.mark.parametrize("cell4", ["sv8", "sv8wr", "SV8W", "sv8a"])
def test_a_cell_that_is_not_a_geohash4_is_400(client: TestClient, cell4: str) -> None:
    response = _clusters(client, cell4)

    assert response.status_code == 400
    assert response.json()["reason"] == "badResponse"


# --- the install id, Authorization, the rate limit ---------------------------------


@pytest.mark.parametrize(
    "path", [f"/v1/map/tiles/{_CELL}", f"/v1/map/clusters/{_CELL4}"]
)
def test_a_missing_install_id_is_400(client: TestClient, path: str) -> None:
    response = client.get(path)

    assert response.status_code == 400


@pytest.mark.parametrize(
    "path", [f"/v1/map/tiles/{_CELL}", f"/v1/map/clusters/{_CELL4}"]
)
def test_an_authorization_header_is_refused(client: TestClient, path: str) -> None:
    response = client.get(path, headers={**_HEADERS, "Authorization": "Bearer x"})

    assert response.status_code == 400
    assert response.json()["reason"] == "badResponse"


def test_the_map_has_its_own_minute_limit() -> None:
    with _client(_settings(MAP_TILES_RATE_LIMIT_PER_MINUTE=3)) as client:
        assert [_tile(client).status_code for _ in range(3)] == [200, 200, 200]
        limited = _clusters(client)
        assert limited.status_code == 429
        assert limited.json()["reason"] == "rateLimited"
        # Another install has its own bucket.
        other = {"X-KetoClub-Install-Id": "f" * 32}
        assert _tile(client, headers=other).status_code == 200


def test_the_default_limit_covers_a_screen_of_cells() -> None:
    assert _settings().MAP_TILES_RATE_LIMIT_PER_MINUTE >= 12 * 4


def test_the_install_id_reaches_no_answer_or_log(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    _store(client, "scan/a")
    with caplog.at_level(logging.DEBUG):
        tile = _tile(client)
        clusters = _clusters(client)

    assert _INSTALL_ID not in tile.text
    assert _INSTALL_ID not in clusters.text
    assert all(_INSTALL_ID not in record.getMessage() for record in caplog.records)


def test_the_map_is_off_with_the_restaurants() -> None:
    with _client(_settings(RESTAURANTS_ENABLED=False)) as client:
        assert _tile(client).status_code == 404
        assert _clusters(client).status_code == 404


def test_cors_lets_a_browser_send_if_none_match_and_read_the_etag() -> None:
    settings = _settings(ALLOWED_ORIGINS=["http://localhost:5000"])
    with _client(settings) as client:
        preflight = client.options(
            f"/v1/map/tiles/{_CELL}",
            headers={
                "Origin": "http://localhost:5000",
                "Access-Control-Request-Method": "GET",
                "Access-Control-Request-Headers": "if-none-match,x-ketoclub-install-id",
            },
        )
        assert preflight.status_code == 200
        allowed = preflight.headers["access-control-allow-headers"].lower()
        assert "if-none-match" in allowed
        answer = client.get(
            f"/v1/map/tiles/{_CELL}",
            headers={**_HEADERS, "Origin": "http://localhost:5000"},
        )
        assert "etag" in answer.headers["access-control-expose-headers"].lower()


# --- the upload's side -------------------------------------------------------------


def test_a_store_document_over_the_limit_is_413(
    client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    store = client.app.state.store  # type: ignore[attr-defined]

    async def full(**_kwargs: object) -> None:
        raise StoreFullError("menus document of 2000000 bytes")

    monkeypatch.setattr(store.menus, "upsert", full)

    response = _store(client, "scan/huge")

    assert response.status_code == 413
    assert response.json()["reason"] == "payloadTooLarge"


def test_the_restaurants_box_still_answers(client: TestClient) -> None:
    _store(client, "scan/a", analysis=ALL_GREEN)

    response = client.get(
        "/v1/restaurants", params={"bbox": "34.2,29.4,35.9,33.4"}, headers=_HEADERS
    )

    assert response.status_code == 200
    assert [r["platform_id"] for r in response.json()["restaurants"]] == ["scan/a"]
