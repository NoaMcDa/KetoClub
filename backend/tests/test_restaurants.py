"""Tests for ``GET /v1/restaurants`` and ``GET /v1/restaurants/{source}/{id}``
(#652): the shared menu store's restaurants, for a map.

Every restaurant here is stored through ``POST /v1/menus``, as the app
would store it, honestly: the server's engine is a stand-in that judges
each menu as its upload says (``tests/server_engine.py``, D55). The install
id is read for rate limiting only (D24): the privacy tests assert it
reaches no response, no log record and no column.
"""

import json
import logging
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import httpx
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import Engine, create_engine, inspect, text

from app.config import Settings
from app.keto.models import Menu, MenuAnalysed
from app.keto.score import VerdictCounts
from app.main import create_app
from app.schemas import (
    ISRAEL_MAX_LATITUDE,
    ISRAEL_MAX_LONGITUDE,
    ISRAEL_MIN_LATITUDE,
    ISRAEL_MIN_LONGITUDE,
)
from app.services import menu_store
from app.services.places import ISRAEL_BBOX
from tests.server_engine import judge_honestly, sign_in, stand_in_engine, trust_uploader

_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_HEADERS = {"X-KetoClub-Install-Id": _INSTALL_ID}
_TEL_AVIV = (32.08, 34.78)
_HAIFA = (32.79, 34.99)
_EILAT = (29.56, 34.95)
_ISRAEL = "34.2,29.4,35.9,33.4"
_CENTRE = "34.7,31.9,34.9,32.2"  # Tel Aviv and around, not Haifa or Eilat


def _dish(dish_id: str, name: str) -> dict[str, Any]:
    return {
        "id": dish_id,
        "name": name,
        "description": "",
        "price": 50.0,
        "options": [],
        "page": None,
    }


_PENDING = {"source": "scan", "platformId": "pending"}
"""The placeholder ``venueRef`` :func:`_store` replaces with the key's."""


def _menu() -> dict[str, Any]:
    """Three mains and a drink, in Hebrew (a language the server serves)."""
    return {
        "venueRef": dict(_PENDING),
        "currency": "ILS",
        "fetchedAt": "2026-12-01T12:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "עיקריות",
                "dishes": [
                    _dish("d1", "סטייק אנטריקוט"),
                    _dish("d2", "שניצל עוף"),
                    _dish("d3", "פסטה ברוטב שמנת"),
                ],
            },
            {"id": "c2", "name": "שתייה", "dishes": [_dish("d4", "קוקה קולה")]},
        ],
        "venueName": None,
    }


def _analysed(dish_id: str, verdict: str, *, hidden: bool = False) -> dict[str, Any]:
    return {
        "dishId": dish_id,
        "name": dish_id,
        "verdict": verdict,
        "why": "סיבה",
        "modification": "בלי פירורים" if verdict == "modifiable" else None,
        "hiddenCarbs": [
            {"source": "פירורי לחם", "certainty": "likely", "waiterQuestion": "?"}
        ]
        if hidden
        else [],
    }


def _analysis(*verdicts: str, engine: object = None) -> dict[str, Any]:
    """An analysis of :func:`_menu`: ``verdicts`` for d1..d4 in order."""
    dishes = [
        _analysed(f"d{i}", verdict, hidden=(i == 2 and verdict == "modifiable"))
        for i, verdict in enumerate(verdicts, start=1)
    ]
    return {
        "dishes": dishes,
        "unclassified": [],
        "engine": engine or {"kind": "model", "model": "keton", "version": "0.5.1"},
        "analysedAt": "2026-12-01T12:00:00.000Z",
        "schemaVersion": 1,
    }


# Green steak, hidden-carb yellow schnitzel, red pasta, a "green" cola that
# is a drink: food-only counts 1/1(1)/1, score 4.2 (the drink would make it
# 5.0 if it counted).
_MIXED = _analysis("orderAsIs", "modifiable", "nonKeto", "orderAsIs")
_ALL_GREEN = _analysis("orderAsIs", "orderAsIs", "orderAsIs", "nonKeto")
_ALL_RED = _analysis("nonKeto", "nonKeto", "nonKeto", "orderAsIs")


def _settings(**overrides: object) -> Settings:
    fields: dict[str, object] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "RATE_LIMIT_PER_MINUTE": 1000,
        "RATE_LIMIT_PER_DAY": 10000,
    }
    fields.update(overrides)
    return Settings(**fields)  # type: ignore[arg-type]


@contextmanager
def _client(settings: Settings) -> Iterator[TestClient]:
    with TestClient(create_app(settings=settings)) as client:
        stand_in_engine(client)
        yield client


@pytest.fixture
def client() -> Iterator[TestClient]:
    with _client(_settings()) as test_client:
        yield test_client


def _store(
    client: TestClient,
    platform_id: str,
    *,
    source: str = "scan",
    at: tuple[float, float] | None = _TEL_AVIV,
    analysis: dict[str, Any] | None = _MIXED,
    **extra: Any,
) -> httpx.Response:
    body: dict[str, Any] = {
        "source": source,
        "platform_id": platform_id,
        "venue_name": f"Restaurant {platform_id}",
        "city": "תל אביב",
        "menu": _menu(),
        "analysis": analysis,
    }
    if at is not None:
        body["latitude"], body["longitude"] = at
    body.update(extra)
    if isinstance(body["menu"], dict) and body["menu"].get("venueRef") == _PENDING:
        # The menu is this venue's, as the app sends it (#688).
        body["menu"] = {
            **body["menu"],
            "venueRef": {"source": source, "platformId": platform_id.strip()},
        }
    # An honest upload: the server judges the menu as it says (D55).
    judge_honestly(client, body)
    response: httpx.Response = client.post(
        "/v1/menus", json=body, headers={**_HEADERS, **sign_in(client)}
    )
    return response


def _area(
    client: TestClient,
    bbox: str = _ISRAEL,
    headers: dict[str, str] | None = None,
    **params: Any,
) -> httpx.Response:
    response: httpx.Response = client.get(
        "/v1/restaurants",
        params={"bbox": bbox, **params},
        headers=_HEADERS if headers is None else headers,
    )
    return response


def _ids(response: httpx.Response) -> list[str]:
    assert response.status_code == 200, response.text
    return [r["platform_id"] for r in response.json()["restaurants"]]


def _engine(client: TestClient) -> Engine:
    engine: Engine = client.app.state.engine  # type: ignore[attr-defined]
    return engine


# --- the area query ---------------------------------------------------------------


def test_a_scan_and_a_website_appear_with_a_score_and_counts(
    client: TestClient,
) -> None:
    assert (
        _store(client, "scan/abc", address="דיזנגוף 1", place_id="osm:1").status_code
        == 201
    )
    assert (
        _store(client, "example.co.il/menu", source="website", at=_HAIFA).status_code
        == 201
    )

    body = _area(client).json()

    assert body["next_offset"] is None
    by_id = {r["platform_id"]: r for r in body["restaurants"]}
    assert set(by_id) == {"scan/abc", "example.co.il/menu"}
    scan = by_id["scan/abc"]
    assert scan == {
        "source": "scan",
        "platform_id": "scan/abc",
        "name": "Restaurant scan/abc",
        "city": "תל אביב",
        "address": "דיזנגוף 1",
        "place_id": "osm:1",
        "latitude": _TEL_AVIV[0],
        "longitude": _TEL_AVIV[1],
        "score": 4.2,
        "counts": {"green": 1, "yellow": 1, "hidden_carb_yellow": 1, "red": 1},
        "dish_count": 4,
        "last_seen_at": scan["last_seen_at"],
        "fit": None,
    }
    assert by_id["example.co.il/menu"]["source"] == "website"
    assert by_id["example.co.il/menu"]["score"] == 4.2


def test_the_score_and_counts_are_verdict_counts_of_food_only(
    client: TestClient,
) -> None:
    # D21: the server reuses VerdictCounts.of; the drink moves no number.
    _store(client, "scan/abc")
    expected = VerdictCounts.of(
        Menu.model_validate(_menu()), MenuAnalysed.model_validate(_MIXED)
    )

    restaurant = _area(client).json()["restaurants"][0]

    assert restaurant["score"] == expected.score
    assert restaurant["counts"]["green"] == expected.green == 1
    assert sum(restaurant["counts"][k] for k in ("green", "yellow", "red")) == 3


def test_a_restaurant_with_no_coordinates_is_never_returned(
    client: TestClient,
) -> None:
    _store(client, "scan/nowhere", at=None)
    _store(client, "scan/here")

    assert _ids(_area(client)) == ["scan/here"]
    assert _ids(_area(client, "-180,-90,180,90")) == ["scan/here"]
    detail = client.get("/v1/restaurants/scan/scan/nowhere", headers=_HEADERS)
    assert detail.status_code == 404
    assert detail.json()["reason"] == "restaurantNotFound"


def test_only_restaurants_inside_the_box_are_returned(client: TestClient) -> None:
    _store(client, "scan/tlv", at=_TEL_AVIV)
    _store(client, "scan/haifa", at=_HAIFA)
    _store(client, "scan/eilat", at=_EILAT)

    assert _ids(_area(client, _CENTRE)) == ["scan/tlv"]
    assert sorted(_ids(_area(client))) == ["scan/eilat", "scan/haifa", "scan/tlv"]


def test_a_restaurant_with_no_readable_analysis_has_no_score(
    client: TestClient,
) -> None:
    _store(client, "scan/none", analysis=None)
    # #557: an engine this server no longer has is served as no analysis.
    # No upload can store one any more (#688), so these rows are written as
    # an older server wrote them, and an upload of them is a 422.
    llm = _analysis("orderAsIs", engine={"kind": "llm", "model": "x"})
    # An analysis that does not read as the Dart MenuAnalysed.
    odd = {"score": 9, "dishes": []}
    for platform_id, analysis in (("scan/llm", llm), ("scan/odd", odd)):
        assert _store(client, platform_id, analysis=analysis).status_code == 422
        menu_store.upsert(
            _engine(client),
            source="scan",
            platform_id=platform_id,
            venue_name=f"Restaurant {platform_id}",
            city="תל אביב",
            menu=_menu(),
            analysis=analysis,
            now=datetime(2026, 12, 1, 12, 0, tzinfo=UTC),
            latitude=_TEL_AVIV[0],
            longitude=_TEL_AVIV[1],
        )

    restaurants = _area(client).json()["restaurants"]

    assert len(restaurants) == 3
    for restaurant in restaurants:
        assert restaurant["score"] is None
        assert restaurant["counts"] is None


def test_a_menu_of_drinks_only_has_counts_and_no_score(client: TestClient) -> None:
    menu = _menu()
    menu["categories"] = menu["categories"][1:]
    analysis = _analysis("orderAsIs")
    analysis["dishes"][0]["dishId"] = "d4"
    _store(client, "scan/bar", menu=menu, analysis=analysis)

    restaurant = _area(client).json()["restaurants"][0]

    assert restaurant["counts"] == {
        "green": 0,
        "yellow": 0,
        "hidden_carb_yellow": 0,
        "red": 0,
    }
    assert restaurant["score"] is None


def test_best_score_first_and_no_score_last(client: TestClient) -> None:
    _store(client, "scan/none", analysis=None)
    _store(client, "scan/red", analysis=_ALL_RED)
    _store(client, "scan/green", analysis=_ALL_GREEN)
    _store(client, "scan/mixed", analysis=_MIXED)

    assert _ids(_area(client)) == ["scan/green", "scan/mixed", "scan/red", "scan/none"]


def test_min_score_keeps_scores_at_least_that_high(client: TestClient) -> None:
    _store(client, "scan/none", analysis=None)
    _store(client, "scan/red", analysis=_ALL_RED)
    _store(client, "scan/green", analysis=_ALL_GREEN)
    _store(client, "scan/mixed", analysis=_MIXED)

    assert _ids(_area(client, min_score=4.2)) == ["scan/green", "scan/mixed"]
    assert _ids(_area(client, min_score=0)) == ["scan/green", "scan/mixed", "scan/red"]


def test_verdict_keeps_restaurants_with_a_food_dish_of_it(client: TestClient) -> None:
    _store(client, "scan/red", analysis=_ALL_RED)  # its one green is a drink
    _store(client, "scan/green", analysis=_ALL_GREEN)
    _store(client, "scan/mixed", analysis=_MIXED)

    assert _ids(_area(client, verdict="orderAsIs")) == ["scan/green", "scan/mixed"]
    assert _ids(_area(client, verdict="modifiable")) == ["scan/mixed"]
    assert _area(client, verdict="nonKeto").status_code == 422


def test_source_keeps_those_sources(client: TestClient) -> None:
    _store(client, "scan/abc")
    _store(client, "example.co.il", source="website")

    assert _ids(_area(client, source="website")) == ["example.co.il"]
    both = _area(client, source=["scan", "website"])
    assert sorted(_ids(both)) == ["example.co.il", "scan/abc"]
    assert _area(client, source="wolt").status_code == 422


def test_pages_follow_next_offset(client: TestClient) -> None:
    for index in range(5):
        _store(client, f"scan/{index}")

    seen: list[str] = []
    offset: int | None = 0
    pages = 0
    while offset is not None:
        body = _area(client, limit=2, offset=offset).json()
        seen += [r["platform_id"] for r in body["restaurants"]]
        offset = body["next_offset"]
        pages += 1

    assert pages == 3
    assert sorted(seen) == [f"scan/{index}" for index in range(5)]


@pytest.mark.parametrize(
    "params",
    [
        pytest.param({"limit": 0}, id="limit-0"),
        pytest.param({"limit": 201}, id="limit-over-cap"),
        pytest.param({"offset": -1}, id="negative-offset"),
        pytest.param({"offset": 2001}, id="offset-over-cap"),
        pytest.param({"min_score": 11}, id="score-over-10"),
    ],
)
def test_paging_and_filters_are_capped(
    client: TestClient, params: dict[str, Any]
) -> None:
    assert _area(client, **params).status_code == 422


@pytest.mark.parametrize(
    "bbox",
    [
        "34.2,29.4,35.9",
        "34.2,29.4,35.9,33.4,1",
        "a,29.4,35.9,33.4",
        "34.2,29.4,nan,33.4",
        "34.2,29.4,inf,33.4",
        "35.9,29.4,34.2,33.4",  # west past east
        "34.2,33.4,35.9,29.4",  # south past north
        "-181,29.4,35.9,33.4",
        "34.2,-91,35.9,33.4",
        "",
    ],
)
def test_a_bad_bbox_is_422(client: TestClient, bbox: str) -> None:
    response = _area(client, bbox)

    assert response.status_code == 422
    assert response.json()["detail"][0]["loc"] == ["query", "bbox"]


@pytest.mark.parametrize("bbox", ["0,30,1,33", "-180,-90,34,90", "34,40,36,41"])
def test_a_box_outside_israel_reads_nothing(
    client: TestClient, bbox: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Nothing is stored there (#763)."""
    monkeypatch.setattr(client.app.state, "store", None)  # type: ignore[attr-defined]

    response = client.get(
        "/v1/restaurants",
        params={"bbox": bbox},
        headers={"X-KetoClub-Install-Id": _INSTALL_ID},
    )

    assert response.status_code == 200
    assert response.json() == {"restaurants": [], "next_offset": None}


def test_a_missing_bbox_is_422(client: TestClient) -> None:
    response = client.get("/v1/restaurants", headers=_HEADERS)
    assert response.status_code == 422


# --- one restaurant -----------------------------------------------------------


def test_one_restaurant_carries_its_menu_and_analysis(client: TestClient) -> None:
    _store(client, "scan/abc", address="דיזנגוף 1")

    response = client.get("/v1/restaurants/scan/scan/abc", headers=_HEADERS)

    assert response.status_code == 200
    body = response.json()
    assert body["menu"] == {
        **_menu(),
        "venueRef": {"source": "scan", "platformId": "scan/abc"},
    }
    assert body["analysis"] == _MIXED
    assert body["score"] == 4.2
    assert body["counts"] == {
        "green": 1,
        "yellow": 1,
        "hidden_carb_yellow": 1,
        "red": 1,
    }
    assert body["address"] == "דיזנגוף 1"
    assert body["submission_count"] == 1
    assert body["first_seen_at"] == body["last_seen_at"]


def test_an_unknown_restaurant_is_404(client: TestClient) -> None:
    response = client.get("/v1/restaurants/scan/nope", headers=_HEADERS)
    assert response.status_code == 404
    assert response.json() == {"reason": "restaurantNotFound", "status_code": 404}


def test_a_platform_source_is_422(client: TestClient) -> None:
    response = client.get("/v1/restaurants/wolt/x", headers=_HEADERS)
    assert response.status_code == 422


# --- the upload's place ---------------------------------------------------------


def test_a_null_place_never_erases_a_stored_one(client: TestClient) -> None:
    _store(client, "scan/abc", address="דיזנגוף 1", place_id="osm:1")
    assert _store(client, "scan/abc", at=None).status_code == 200

    restaurant = _area(client).json()["restaurants"][0]

    assert (restaurant["latitude"], restaurant["longitude"]) == _TEL_AVIV
    assert restaurant["address"] == "דיזנגוף 1"
    assert restaurant["place_id"] == "osm:1"


def test_a_later_upload_waits_for_review_before_it_moves_the_place(
    client: TestClient,
) -> None:
    """D62: moving a restaurant on the map is a replacement: it waits."""
    _store(client, "scan/abc", at=_TEL_AVIV)
    queued = _store(client, "scan/abc", at=_HAIFA, address="הנמל 2")

    assert queued.status_code == 202
    assert queued.json()["queued"] is True
    restaurant = _area(client).json()["restaurants"][0]
    assert (restaurant["latitude"], restaurant["longitude"]) == _TEL_AVIV


def test_a_trusted_uploader_moves_the_place(client: TestClient) -> None:
    _store(client, "scan/abc", at=_TEL_AVIV)
    trust_uploader(client)
    _store(client, "scan/abc", at=_HAIFA, address="הנמל 2")

    restaurant = _area(client).json()["restaurants"][0]

    assert (restaurant["latitude"], restaurant["longitude"]) == _HAIFA
    assert restaurant["address"] == "הנמל 2"


@pytest.mark.parametrize(
    "place",
    [
        pytest.param({"latitude": 32.08}, id="latitude-alone"),
        pytest.param({"longitude": 34.78}, id="longitude-alone"),
        pytest.param({"latitude": 34.78, "longitude": 32.08}, id="swapped"),
        pytest.param({"latitude": 0, "longitude": 0}, id="null-island"),
        pytest.param({"latitude": 48.85, "longitude": 2.35}, id="paris"),
        pytest.param({"latitude": "32.08", "longitude": "x"}, id="not-a-number"),
        pytest.param({"address": "x" * 301}, id="long-address"),
        pytest.param({"place_id": "x" * 201}, id="long-place-id"),
    ],
)
def test_a_bad_place_is_422_and_stores_nothing(
    client: TestClient, place: dict[str, Any]
) -> None:
    assert _store(client, "scan/abc", at=None, **place).status_code == 422
    assert client.get("/v1/menus/scan/scan/abc").status_code == 404


def test_an_infinite_latitude_is_422(client: TestClient) -> None:
    raw = (
        '{"source":"scan","platform_id":"scan/abc","menu":{},'
        '"latitude":Infinity,"longitude":34.78}'
    )
    response = client.post(
        "/v1/menus",
        content=raw,
        headers={**_HEADERS, **sign_in(client), "Content-Type": "application/json"},
    )
    assert response.status_code == 422


def test_the_israel_box_is_the_street_search_box() -> None:
    west, south, east, north = (float(part) for part in ISRAEL_BBOX.split(","))
    assert (west, south, east, north) == (
        ISRAEL_MIN_LONGITUDE,
        ISRAEL_MIN_LATITUDE,
        ISRAEL_MAX_LONGITUDE,
        ISRAEL_MAX_LATITUDE,
    )


# --- install id, Authorization, rate limit, switch -----------------------------


@pytest.mark.parametrize(
    "headers", [pytest.param({}, id="missing"), {"X-KetoClub-Install-Id": "nope"}]
)
def test_both_routes_need_an_install_id(
    client: TestClient, headers: dict[str, str]
) -> None:
    _store(client, "scan/abc")

    assert _area(client, headers=headers).status_code == 400
    detail = client.get("/v1/restaurants/scan/scan/abc", headers=headers)
    assert detail.status_code == 400
    assert detail.json()["reason"] == "badResponse"


def test_an_authorization_header_is_400(client: TestClient) -> None:
    response = _area(client, headers={**_HEADERS, "Authorization": "Bearer x"})
    assert response.status_code == 400


def test_the_limiter_is_shared_by_both_routes_and_answers_429() -> None:
    with _client(_settings(RESTAURANTS_RATE_LIMIT_PER_MINUTE=2)) as client:
        _store(client, "scan/abc")
        assert _area(client).status_code == 200
        assert (
            client.get("/v1/restaurants/scan/scan/abc", headers=_HEADERS).status_code
            == 200
        )
        limited = _area(client)
        other = _area(client, headers={"X-KetoClub-Install-Id": "f" * 32})

    assert limited.status_code == 429
    assert limited.json()["reason"] == "rateLimited"
    assert other.status_code == 200


def test_a_bad_bbox_spends_no_quota() -> None:
    with _client(_settings(RESTAURANTS_RATE_LIMIT_PER_MINUTE=1)) as client:
        assert _area(client, "nope").status_code == 422
        assert _area(client).status_code == 200


def test_disabled_restaurants_are_404() -> None:
    with _client(_settings(RESTAURANTS_ENABLED=False)) as client:
        _store(client, "scan/abc")
        assert _area(client).status_code == 404
        detail = client.get("/v1/restaurants/scan/scan/abc", headers=_HEADERS)
        assert detail.status_code == 404
        assert "reason" not in detail.json()


# --- privacy: the install id reaches no response, log or column -----------------


def test_the_install_id_is_in_no_response_log_or_column(
    caplog: pytest.LogCaptureFixture,
) -> None:
    with (
        caplog.at_level(logging.DEBUG),
        _client(_settings(RESTAURANTS_RATE_LIMIT_PER_MINUTE=3)) as client,
    ):
        _store(client, "scan/abc")
        responses = [
            _area(client),
            client.get("/v1/restaurants/scan/scan/abc", headers=_HEADERS),
            client.get("/v1/restaurants/scan/nope", headers=_HEADERS),
            _area(client),  # rate limited
        ]
        engine = _engine(client)
        with engine.connect() as connection:
            for table in inspect(engine).get_table_names():
                for row in connection.execute(text(f'SELECT * FROM "{table}"')):
                    for value in row:
                        assert _INSTALL_ID[:8] not in str(value)

    assert [r.status_code for r in responses] == [200, 200, 404, 429]
    for response in responses:
        assert _INSTALL_ID[:8] not in response.text
        assert "install" not in response.text.lower()
    lines = [r.getMessage() for r in caplog.records if r.name == "ketoclub.restaurants"]
    assert "restaurants rate limited" in lines
    for record in caplog.records:
        rendered = record.getMessage() + " " + json.dumps(record.__dict__, default=str)
        assert _INSTALL_ID[:8] not in rendered


# --- the migration and the counts' version --------------------------------------

_OLD_TABLE = """
CREATE TABLE stored_menus (
    source VARCHAR(16) NOT NULL,
    platform_id VARCHAR(512) NOT NULL,
    venue_name VARCHAR(200),
    city VARCHAR(200),
    menu_json TEXT NOT NULL,
    analysis_json TEXT,
    dish_count INTEGER NOT NULL,
    score FLOAT,
    first_seen_at DATETIME NOT NULL,
    last_seen_at DATETIME NOT NULL,
    submission_count INTEGER NOT NULL,
    PRIMARY KEY (source, platform_id)
)
"""


def test_an_older_database_gains_the_columns_and_its_counts(tmp_path: Path) -> None:
    url = f"sqlite:///{tmp_path / 'old.db'}"
    old = create_engine(url)
    with old.begin() as connection:
        connection.execute(text(_OLD_TABLE))
        connection.execute(
            text(
                "INSERT INTO stored_menus VALUES ('scan', 'scan/old', 'Old', NULL,"
                " :menu, :analysis, 4, NULL, '2026-10-01 00:00:00',"
                " '2026-10-01 00:00:00', 1)"
            ),
            {"menu": json.dumps(_menu()), "analysis": json.dumps(_MIXED)},
        )
    old.dispose()

    with _client(_settings(DATABASE_URL=url)) as client:
        engine = _engine(client)
        columns = {c["name"] for c in inspect(engine).get_columns("stored_menus")}
        indexes = {i["name"] for i in inspect(engine).get_indexes("stored_menus")}
        row = menu_store.get(engine, "scan", "scan/old")
        listed = _area(client)
        # An old row has no place until an upload gives it one.
        _store(client, "scan/old", analysis=None)
        placed = _area(client)

    assert {"latitude", "longitude", "address", "place_id", "food_score"} <= columns
    assert "ix_stored_menus_location" in indexes
    assert row is not None
    assert row.food_score == 4.2
    assert row.counts_version == menu_store.counts_version()
    assert _ids(listed) == []
    assert placed.json()["restaurants"][0]["score"] == 4.2


def test_refresh_counts_redoes_only_stale_rows(client: TestClient) -> None:
    _store(client, "scan/fresh")
    _store(client, "scan/stale")
    engine = _engine(client)
    with engine.begin() as connection:
        connection.execute(
            text(
                "UPDATE stored_menus SET food_green = 99, food_score = 9.9,"
                " counts_version = 'older' WHERE platform_id = 'scan/stale'"
            )
        )

    assert menu_store.refresh_counts(engine) == 1
    assert menu_store.refresh_counts(engine) == 0
    stale = menu_store.get(engine, "scan", "scan/stale")
    assert stale is not None
    assert (stale.food_green, stale.food_score) == (1, 4.2)


def test_the_counts_version_is_stable_and_short() -> None:
    assert menu_store.counts_version() == menu_store.counts_version()
    assert len(menu_store.counts_version()) == 16
