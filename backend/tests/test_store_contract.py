"""The store contract (D47): one suite, every implementation.

Each test runs against the SQL store, the Firestore store over the
in-memory documents, and the Firestore store over the real client against
the emulator (only when ``FIRESTORE_EMULATOR_HOST`` is set; skipped
otherwise). A behaviour the routes rely on is pinned here once, so the two
stores cannot drift apart.
"""

import asyncio
import logging
import math
from collections.abc import AsyncIterator
from datetime import UTC, datetime, timedelta
from typing import Any

import pytest

from app.keto.models import MenuAnalysed
from app.keto.score import VerdictCounts
from app.services import menu_store
from app.store import firestore_store, geohash
from app.store.base import (
    FACTS_CACHE_TTL_SECONDS,
    Area,
    MonthSpend,
    Pin,
    Store,
    restaurant_id,
)
from app.store.firestore_store import FirestoreStore
from app.store.sql import SqlStore
from app.store.uploads import UploadMode
from tests.store_support import (
    ALL_GREEN,
    ALL_RED,
    HAIFA,
    JAFFA,
    MIXED,
    STORE_KINDS,
    TEL_AVIV,
    menu,
    open_store,
)

NOW = datetime(2026, 12, 1, 12, 0, tzinfo=UTC)
CENTRE = Area(west=34.7, south=31.9, east=34.9, north=32.2)  # not Haifa


@pytest.fixture(params=STORE_KINDS)
async def store(request: pytest.FixtureRequest) -> AsyncIterator[Store]:
    async with open_store(request.param) as opened:
        yield opened


async def _put(
    store: Store,
    platform_id: str,
    *,
    source: str = "scan",
    at: tuple[float, float] | None = TEL_AVIV,
    analysis: dict[str, Any] | None = MIXED,
    now: datetime = NOW,
    venue_name: str | None = "Hamosad",
    city: str | None = "Tel Aviv",
    origin: str | None = None,
    address: str | None = None,
    place_id: str | None = None,
    menu_json: dict[str, Any] | None = None,
    mode: UploadMode = "merge",
) -> Any:
    return await store.menus.upsert(
        source=source,
        platform_id=platform_id,
        venue_name=venue_name,
        city=city,
        menu=menu() if menu_json is None else menu_json,
        analysis=analysis,
        now=now,
        latitude=None if at is None else at[0],
        longitude=None if at is None else at[1],
        address=address,
        place_id=place_id,
        origin=origin,
        mode=mode,
    )


def _cell(at: tuple[float, float]) -> str:
    return geohash.encode(at[0], at[1], geohash.TILE_PRECISION)


# --- menus ---------------------------------------------------------------------


async def test_a_new_menu_is_created_and_read_back(store: Store) -> None:
    result = await _put(store, "scan/abc", address="Dizengoff 1", place_id="p1")

    assert result.created is True
    assert result.submission_count == 1
    record = await store.menus.get("scan", "scan/abc")
    assert record is not None
    assert (record.source, record.platform_id) == ("scan", "scan/abc")
    assert (record.venue_name, record.city) == ("Hamosad", "Tel Aviv")
    assert (record.address, record.place_id) == ("Dizengoff 1", "p1")
    assert (record.latitude, record.longitude) == TEL_AVIV
    assert record.dish_count == 4
    assert record.counts is not None
    assert (record.counts.green, record.counts.yellow, record.counts.red) == (1, 1, 1)
    assert record.food_score is not None
    assert record.first_seen_at == NOW
    assert record.last_seen_at == NOW
    assert record.submission_count == 1
    assert record.analysis_json is not None
    assert '"orderAsIs"' in record.analysis_json
    assert "venueRef" in record.menu_json


async def test_a_second_upload_merges_by_the_shared_rules(store: Store) -> None:
    await _put(store, "scan/abc", address="Dizengoff 1", origin="paste")
    later = NOW + timedelta(hours=1)

    result = await _put(
        store,
        "scan/abc",
        at=None,
        analysis=None,
        now=later,
        venue_name=None,
        city=None,
    )

    assert result.created is False
    assert result.submission_count == 2
    record = await store.menus.get("scan", "scan/abc")
    assert record is not None
    # Kept: the name, city, place, origin and analysis of the first upload.
    assert (record.venue_name, record.city) == ("Hamosad", "Tel Aviv")
    assert (record.latitude, record.longitude) == TEL_AVIV
    assert record.address == "Dizengoff 1"
    assert record.origin == "paste"
    assert record.analysis_json is not None
    # Moved on: the times and the count.
    assert record.first_seen_at == NOW
    assert record.last_seen_at == later
    assert record.submission_count == 2


async def test_a_weaker_upload_never_replaces_the_menu(store: Store) -> None:
    """#688: a menu and its analysis are replaced together. An upload with no
    analysis where one is stored, or with no dishes where some are, only
    counts as a sighting."""
    await _put(store, "scan/abc")
    other = {**menu(), "categories": menu()["categories"][:1]}
    empty = {**menu(), "categories": []}

    await _put(store, "scan/abc", analysis=None, menu_json=other)
    await _put(store, "scan/abc", analysis=MIXED, menu_json=empty)

    record = await store.menus.get("scan", "scan/abc")
    assert record is not None
    assert record.dish_count == 4
    assert record.analysis_json is not None
    assert record.submission_count == 3


async def test_a_retired_analysis_never_holds_a_menu_back(store: Store) -> None:
    """#688 on top of #557: an analysis no engine of this server wrote is
    served as none, so a newer menu replaces it, and it goes too."""
    retired = {**MIXED, "engine": {"kind": "llm", "model": "x"}}
    await _put(store, "scan/abc", analysis=retired)
    other = {**menu(), "categories": menu()["categories"][:1]}

    await _put(store, "scan/abc", analysis=None, menu_json=other)

    record = await store.menus.get("scan", "scan/abc")
    assert record is not None
    assert record.dish_count == 3
    assert record.analysis_json is None


async def test_a_later_analysis_replaces_the_counts(store: Store) -> None:
    await _put(store, "scan/abc", analysis=MIXED)
    await _put(store, "scan/abc", analysis=ALL_GREEN, now=NOW + timedelta(minutes=1))

    record = await store.menus.get("scan", "scan/abc")
    assert record is not None
    assert record.counts is not None
    assert record.counts.green == 3
    assert record.food_score == 10.0


async def test_nan_is_refused_and_nothing_is_written(store: Store) -> None:
    bad = dict(MIXED, score=math.nan)

    with pytest.raises(ValueError):
        await _put(store, "scan/nan", analysis=bad)

    assert await store.menus.get("scan", "scan/nan") is None


async def test_a_missing_menu_reads_as_none(store: Store) -> None:
    assert await store.menus.get("scan", "scan/none") is None
    assert await store.menus.restaurant("scan", "scan/none") is None


async def test_the_restaurant_page_needs_coordinates(store: Store) -> None:
    await _put(store, "scan/here")
    await _put(store, "scan/nowhere", at=None)

    here = await store.menus.restaurant("scan", "scan/here")
    assert here is not None
    assert here.platform_id == "scan/here"
    assert await store.menus.restaurant("scan", "scan/nowhere") is None


async def test_two_sources_of_one_place_are_two_menus(store: Store) -> None:
    await _put(store, "place/osm:node/1", source="website", analysis=ALL_GREEN)
    await _put(store, "place/osm:node/1", source="scan", analysis=ALL_RED)

    website = await store.menus.get("website", "place/osm:node/1")
    scan = await store.menus.get("scan", "place/osm:node/1")
    assert website is not None and website.counts is not None
    assert scan is not None and scan.counts is not None
    assert (website.counts.green, scan.counts.green) == (3, 0)


# --- what an upload may do to a restaurant on the map (D62) ----------------------

PLACE = "place/osm:node/42"
OTHER_MENU: dict[str, Any] = {**menu(), "categories": menu()["categories"][:1]}
LATER = NOW + timedelta(hours=1)


async def _map(store: Store) -> list[dict[str, Any]]:
    """Every pin around Tel Aviv, Jaffa and Haifa."""
    return [
        pin.as_json()
        for at in (TEL_AVIV, JAFFA, HAIFA)
        for pin in await store.tiles.tile(_cell(at))
    ]


async def test_a_guarded_upload_puts_a_new_restaurant_on_the_map(store: Store) -> None:
    result = await _put(store, PLACE, mode="guarded")

    assert (result.created, result.refused, result.submission_count) == (True, False, 1)
    assert len(await _map(store)) == 1


@pytest.mark.parametrize("source", ["scan", "website"])
@pytest.mark.parametrize(
    "change",
    [
        {"menu_json": OTHER_MENU},
        {"venue_name": "Stranger"},
        {"city": "visit evil.example"},
        {"address": "Herzl 1"},
        {"at": HAIFA},
        {"place_id": "osm:node/43"},
    ],
    ids=lambda change: next(iter(change)),
)
async def test_a_guarded_upload_never_changes_a_restaurant_on_the_map(
    store: Store, source: str, change: dict[str, Any]
) -> None:
    """#759: the restaurant is the place, so the same change is refused
    under the source its menu has and under the other one."""
    await _put(store, PLACE, source="website", origin="seed", address="Dizengoff 1")
    before = await _map(store)

    result = await _put(
        store, PLACE, **{"source": source, "now": LATER, "mode": "guarded", **change}
    )

    assert (result.created, result.refused, result.submission_count) == (False, True, 1)
    assert result.cells == frozenset()
    assert await _map(store) == before
    assert await store.menus.get("scan", PLACE) is None
    record = await store.menus.get("website", PLACE)
    assert record is not None
    assert (record.city, record.last_seen_at) == ("Tel Aviv", NOW)


@pytest.mark.parametrize("source", ["scan", "website"])
async def test_the_same_menu_read_again_is_a_sighting_of_the_one_shown(
    store: Store, source: str
) -> None:
    """#767: when it was read, and the ids it was read with, are not the
    menu. Nothing the sender sent is stored: not the pin's mark either."""
    await _put(store, PLACE, source="website", origin="seed")
    stored = await store.menus.get("website", PLACE)
    [pin] = await _map(store)
    read_again = {**menu(), "fetchedAt": "2026-12-20T12:00:00.000Z"}
    for category in read_again["categories"]:
        for each in category["dishes"]:
            each["id"] += "-again"

    result = await _put(
        store,
        PLACE,
        source=source,
        menu_json=read_again,
        analysis=ALL_GREEN,
        origin="pdf",
        place_id="osm:node/42",
        now=LATER,
        mode="guarded",
    )

    assert (result.created, result.refused, result.submission_count) == (
        False,
        False,
        2,
    )
    assert await _map(store) == [pin]
    assert pin["source"] == "seed"
    record = await store.menus.get("website", PLACE)
    assert record is not None and stored is not None
    assert record.menu_json == stored.menu_json
    assert record.analysis_json == stored.analysis_json
    assert record.last_seen_at == LATER
    assert await store.menus.get("scan", PLACE) is None


async def test_a_sighting_brings_an_analysis_of_the_very_dishes(store: Store) -> None:
    await _put(store, PLACE, analysis=None)

    await _put(store, PLACE, analysis=ALL_GREEN, now=LATER, mode="guarded")

    [pin] = await _map(store)
    assert (pin["green"], pin["score"]) == (3, 10.0)


@pytest.mark.parametrize("source", ["scan", "website"])
async def test_a_replacement_is_the_menu_the_map_shows(
    store: Store, source: str
) -> None:
    """#766: also with no analysis where one was stored, and with no
    coordinates of its own; what it leaves out stays as the map had it."""
    await _put(
        store,
        PLACE,
        source="website",
        origin="seed",
        address="Dizengoff 1",
        now=LATER,
    )

    result = await _put(
        store,
        PLACE,
        source=source,
        menu_json=OTHER_MENU,
        analysis=None,
        venue_name="Hamosad Bar",
        city=None,
        at=None,
        now=NOW,  # a clock behind the shown menu's
        mode="replace",
    )

    assert result.refused is False
    [pin] = await _map(store)
    assert (pin["name"], pin["score"], pin["green"]) == ("Hamosad Bar", None, 0)
    assert (pin["lat"], pin["lng"]) == TEL_AVIV
    assert pin["source"] == source
    record = await store.menus.restaurant(source, PLACE)
    assert record is not None
    assert record.dish_count == 3
    assert record.analysis_json is None
    assert (record.city, record.address) == ("Tel Aviv", "Dizengoff 1")


async def test_a_replacement_of_the_name_alone_keeps_the_analysis(
    store: Store,
) -> None:
    await _put(store, PLACE, analysis=ALL_GREEN)

    await _put(store, PLACE, analysis=None, venue_name="New", now=LATER, mode="replace")

    [pin] = await _map(store)
    assert (pin["name"], pin["green"]) == ("New", 3)


async def test_a_replacement_elsewhere_names_every_cell_it_changed(
    store: Store,
) -> None:
    """The pin leaves the other source's cell: the tile cache must forget
    that one too."""
    await _put(store, PLACE, source="website")

    result = await _put(
        store, PLACE, source="scan", at=HAIFA, now=LATER, mode="replace"
    )

    assert {_cell(TEL_AVIV), _cell(HAIFA)} <= result.cells
    assert await store.tiles.tile(_cell(TEL_AVIV)) == []


# --- the recount after a change of the keto code ----------------------------------


async def _recount(store: Store) -> int:
    if isinstance(store, SqlStore):
        return menu_store.refresh_counts(store.engine)
    assert isinstance(store, FirestoreStore)
    return await store.menus.refresh_counts()


async def test_one_menu_that_fails_does_not_stop_the_recount(
    store: Store, monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture
) -> None:
    """#773: with every page full of menus already met, too."""
    monkeypatch.setattr(firestore_store, "REFRESH_PAGE", 2)
    monkeypatch.setattr(menu_store, "counts_version", lambda: "old")
    for index in range(5):
        await _put(store, f"scan/{index}")
    monkeypatch.setattr(menu_store, "counts_version", lambda: "new")
    count, calls = menu_store.food_counts, 0

    def failing(menu_json: str, analysis_json: str | None) -> VerdictCounts | None:
        nonlocal calls
        calls += 1
        if calls <= 2:
            raise ValueError("a menu that does not read")
        return count(menu_json, analysis_json)

    monkeypatch.setattr(menu_store, "food_counts", failing)

    with caplog.at_level(logging.WARNING, logger="ketoclub.store"):
        assert await _recount(store) == 3

    assert calls == 5
    assert any("ValueError" in record.getMessage() for record in caplog.records)
    # The two that failed are still stale: the next start tries them again.
    monkeypatch.setattr(menu_store, "food_counts", count)
    assert await _recount(store) == 2


# --- the area query (GET /v1/restaurants) ----------------------------------------


async def test_in_area_orders_by_food_score_then_newest(store: Store) -> None:
    await _put(store, "scan/mixed", analysis=MIXED)
    await _put(store, "scan/green", analysis=ALL_GREEN, at=JAFFA)
    await _put(store, "scan/none", analysis=None)
    await _put(store, "scan/red-old", analysis=ALL_RED)
    await _put(store, "scan/red-new", analysis=ALL_RED, now=NOW + timedelta(hours=1))
    await _put(store, "scan/haifa", analysis=ALL_GREEN, at=HAIFA)
    await _put(store, "scan/unlocated", analysis=ALL_GREEN, at=None)

    found = await store.menus.in_area(
        CENTRE, min_score=None, verdict=None, sources=(), limit=50, offset=0
    )

    assert [summary.platform_id for summary in found] == [
        "scan/green",
        "scan/mixed",
        "scan/red-new",
        "scan/red-old",
        "scan/none",
    ]


async def test_in_area_filters_and_pages(store: Store) -> None:
    await _put(store, "scan/mixed", analysis=MIXED)
    await _put(store, "scan/green", analysis=ALL_GREEN)
    await _put(store, "scan/red", analysis=ALL_RED)
    await _put(store, "place/w1", source="website", analysis=ALL_GREEN)

    def ids(found: list[Any]) -> list[str]:
        return [summary.platform_id for summary in found]

    async def area(**filters: Any) -> list[str]:
        query: dict[str, Any] = {
            "min_score": None,
            "verdict": None,
            "sources": (),
            "limit": 50,
            "offset": 0,
        }
        query.update(filters)
        return ids(await store.menus.in_area(CENTRE, **query))

    assert set(await area(min_score=5.0)) == {"scan/mixed", "scan/green", "place/w1"}
    assert set(await area(verdict="orderAsIs")) == {
        "scan/mixed",
        "scan/green",
        "place/w1",
    }
    assert await area(verdict="modifiable") == ["scan/mixed"]
    assert await area(sources=("website",)) == ["place/w1"]
    everything = await area()
    assert await area(limit=2) == everything[:2]
    assert await area(limit=2, offset=2) == everything[2:4]


async def test_in_area_lists_a_place_once_by_the_menu_shown(store: Store) -> None:
    await _put(store, "place/p1", source="website", analysis=ALL_GREEN)
    await _put(store, "place/p1", source="scan", analysis=MIXED, now=LATER)
    # Shown where its newest menu says, though an older one is in the area.
    await _put(store, "place/p2", source="website", analysis=ALL_GREEN)
    await _put(store, "place/p2", source="scan", at=HAIFA, now=LATER)

    async def area(**filters: Any) -> list[tuple[str, str]]:
        query: dict[str, Any] = {"min_score": None, "verdict": None, "sources": ()}
        found = await store.menus.in_area(
            CENTRE, **{**query, **filters}, limit=10, offset=0
        )
        return [(summary.source, summary.platform_id) for summary in found]

    assert await area() == [("scan", "place/p1")]
    assert await area(verdict="modifiable") == [("scan", "place/p1")]
    assert await area(sources=("website",)) == []


# --- which preferences a menu's dishes suit (D64) --------------------------------

FIT: dict[str, Any] = {"v": 3, "dishes": {"67100672": 2, "8191": 1}}


async def test_a_menus_fit_is_on_its_record_and_its_pin(store: Store) -> None:
    await _put(store, "place/osm:node/123")

    cells = await store.menus.set_fit(
        "scan", "place/osm:node/123", menu=menu(), fit=FIT
    )

    assert cells == {_cell(TEL_AVIV), _cell(TEL_AVIV)[: geohash.CLUSTER_PRECISION]}
    record = await store.menus.get("scan", "place/osm:node/123")
    assert record is not None and record.fit == FIT
    [pin] = await store.tiles.tile(_cell(TEL_AVIV))
    assert pin.as_json()["fit"] == FIT
    assert pin.green == 1  # everything else about it is as it was
    [listed] = await store.menus.in_area(
        CENTRE, min_score=None, verdict=None, sources=(), limit=10, offset=0
    )
    assert listed.fit == FIT


async def test_a_fit_of_other_dishes_is_not_kept(store: Store) -> None:
    await _put(store, "scan/a")
    other = {**menu(), "categories": menu()["categories"][:1]}

    assert not await store.menus.set_fit("scan", "scan/a", menu=other, fit=FIT)
    assert not await store.menus.set_fit("scan", "scan/none", menu=menu(), fit=FIT)

    [pin] = await store.tiles.tile(_cell(TEL_AVIV))
    assert "fit" not in pin.as_json()


async def test_the_same_dishes_keep_a_fit_and_others_drop_it(store: Store) -> None:
    await _put(store, "scan/a")
    await store.menus.set_fit("scan", "scan/a", menu=menu(), fit=FIT)

    read_again = {**menu(), "fetchedAt": "2026-12-05T12:00:00.000Z"}
    await _put(store, "scan/a", menu_json=read_again)
    [pin] = await store.tiles.tile(_cell(TEL_AVIV))
    assert pin.fit == FIT

    other = {**menu(), "categories": menu()["categories"][:1]}
    await _put(store, "scan/a", menu_json=other)
    [pin] = await store.tiles.tile(_cell(TEL_AVIV))
    assert pin.fit is None


# --- tiles and clusters --------------------------------------------------------


async def test_every_pin_is_each_restaurant_once(store: Store) -> None:
    assert await store.tiles.every_pin() == []
    await _put(store, "place/b", at=HAIFA)
    await _put(store, "place/a", at=TEL_AVIV)
    await _put(store, "place/a", at=TEL_AVIV, source="website")
    await _put(store, "scan/nowhere", at=None)
    await _put(store, "place/gone", at=JAFFA)
    await store.menus.take_down("scan", "place/gone")

    pins = await store.tiles.every_pin()

    assert [pin.id for pin in pins] == ["place_a", "place_b"]
    assert [pin.as_json() for pin in pins] == [
        pin.as_json()
        for at in (TEL_AVIV, HAIFA)
        for pin in await store.tiles.tile(_cell(at))
    ]


async def test_a_tile_holds_its_pins_in_the_wire_shape(store: Store) -> None:
    await _put(store, "place/osm:node/123", analysis=MIXED, origin="paste")

    pins = await store.tiles.tile(_cell(TEL_AVIV))

    assert len(pins) == 1
    pin = pins[0]
    assert pin.id == "place_osm:node%2F123"
    assert pin.id == restaurant_id("scan", "place/osm:node/123")
    assert pin.name == "Hamosad"
    assert (pin.lat, pin.lng) == TEL_AVIV
    assert pin.green == 1
    assert pin.score is not None
    assert pin.source == "paste"
    assert set(pin.as_json()) == {
        "id",
        "name",
        "lat",
        "lng",
        "score",
        "green",
        "source",
    }


async def test_an_empty_or_far_tile_has_no_pins(store: Store) -> None:
    await _put(store, "scan/a")

    assert await store.tiles.tile(_cell(HAIFA)) == []
    assert await store.tiles.tile("00000") == []
    assert await store.tiles.clusters("0000") == []


async def test_a_menu_with_no_analysis_has_no_score(store: Store) -> None:
    await _put(store, "scan/a", analysis=None, venue_name=None, address="Herzl 5")

    [pin] = await store.tiles.tile(_cell(TEL_AVIV))

    assert pin.score is None
    assert pin.green == 0
    assert pin.name == "Herzl 5"
    assert pin.source == "scan"


async def test_a_menu_with_no_place_is_not_on_the_map(store: Store) -> None:
    result = await _put(store, "scan/a", at=None)

    assert result.cells == frozenset()
    assert await store.tiles.tile(_cell(TEL_AVIV)) == []


async def test_pins_are_sorted_by_id(store: Store) -> None:
    for name in ("scan/c", "scan/a", "scan/b"):
        await _put(store, name)

    pins = await store.tiles.tile(_cell(TEL_AVIV))

    assert [pin.id for pin in pins] == sorted(pin.id for pin in pins)
    assert len(pins) == 3


async def test_one_place_under_two_sources_is_one_pin_the_newest(
    store: Store,
) -> None:
    await _put(store, "place/p1", source="website", analysis=ALL_GREEN)
    await _put(
        store,
        "place/p1",
        source="scan",
        analysis=ALL_RED,
        now=NOW + timedelta(minutes=5),
        venue_name="Hamosad (scan)",
    )

    pins = await store.tiles.tile(_cell(TEL_AVIV))

    assert len(pins) == 1
    assert pins[0].id == "place_p1"
    assert pins[0].name == "Hamosad (scan)"
    assert pins[0].green == 0
    assert pins[0].source == "scan"

    # The website menu seen again later takes the pin back.
    await _put(
        store,
        "place/p1",
        source="website",
        analysis=ALL_GREEN,
        now=NOW + timedelta(minutes=10),
    )
    [pin] = await store.tiles.tile(_cell(TEL_AVIV))
    assert (pin.green, pin.source) == (3, "website")


async def test_a_moved_restaurant_leaves_its_old_tile(store: Store) -> None:
    first = await _put(store, "scan/a", at=TEL_AVIV)
    moved = await _put(store, "scan/a", at=HAIFA, now=NOW + timedelta(minutes=1))

    assert _cell(TEL_AVIV) in first.cells
    assert _cell(TEL_AVIV)[:4] in first.cells
    assert {_cell(TEL_AVIV), _cell(HAIFA)} <= moved.cells
    assert {_cell(TEL_AVIV)[:4], _cell(HAIFA)[:4]} <= moved.cells
    assert await store.tiles.tile(_cell(TEL_AVIV)) == []
    assert [pin.id for pin in await store.tiles.tile(_cell(HAIFA))] == [
        "ref_scan_scan%2Fa"
    ]
    assert await store.tiles.clusters(_cell(TEL_AVIV)[:4]) == []


async def test_clusters_count_and_average_each_child(store: Store) -> None:
    base = _cell(TEL_AVIV)
    west, south, east, north = geohash.bounds(base)
    inside = ((south + north) / 2, (west + east) / 2)
    await _put(store, "scan/a", at=TEL_AVIV)
    await _put(store, "scan/b", at=inside)
    await _put(store, "scan/c", at=JAFFA)

    clusters = await store.tiles.clusters(base[:4])

    by_cell = {cluster.cell: cluster for cluster in clusters}
    assert [cluster.cell for cluster in clusters] == sorted(by_cell)
    assert by_cell[base].count == 2
    assert by_cell[base].lat == pytest.approx((TEL_AVIV[0] + inside[0]) / 2)
    assert by_cell[base].lng == pytest.approx((TEL_AVIV[1] + inside[1]) / 2)
    if _cell(JAFFA)[:4] == base[:4]:
        assert by_cell[_cell(JAFFA)].count == 1
    assert sum(cluster.count for cluster in clusters) == (
        3 if _cell(JAFFA)[:4] == base[:4] else 2
    )


async def test_tile_and_cluster_agree(store: Store) -> None:
    await _put(store, "scan/a", at=TEL_AVIV)
    await _put(store, "scan/b", at=JAFFA)

    for at in (TEL_AVIV, JAFFA):
        cell = _cell(at)
        pins: list[Pin] = await store.tiles.tile(cell)
        clusters = {c.cell: c for c in await store.tiles.clusters(cell[:4])}
        assert clusters[cell].count == len(pins)


# --- taking a restaurant down (#660) --------------------------------------------


async def test_take_down_removes_a_place_under_every_source(store: Store) -> None:
    await _put(store, "place/osm:node/9", source="scan")
    await _put(store, "place/osm:node/9", source="website", now=NOW + timedelta(1))
    await _put(store, "scan/other", at=JAFFA)

    assert await store.menus.held("scan", "place/osm:node/9") == 2
    gone = await store.menus.take_down("scan", "place/osm:node/9")

    assert gone.menus == 2
    assert await store.menus.held("scan", "place/osm:node/9") == 0
    assert _cell(TEL_AVIV) in gone.cells
    assert _cell(TEL_AVIV)[: geohash.CLUSTER_PRECISION] in gone.cells
    assert await store.menus.get("scan", "place/osm:node/9") is None
    assert await store.menus.get("website", "place/osm:node/9") is None
    assert await store.menus.restaurant("website", "place/osm:node/9") is None
    pins = await store.tiles.tile(_cell(TEL_AVIV)) + await store.tiles.tile(
        _cell(JAFFA)
    )
    assert {pin.id for pin in pins} == {restaurant_id("scan", "scan/other")}
    clusters = await store.tiles.clusters(_cell(JAFFA)[: geohash.CLUSTER_PRECISION])
    assert sum(cluster.count for cluster in clusters) == 1


async def test_take_down_of_a_key_that_is_not_a_place_removes_that_menu(
    store: Store,
) -> None:
    await _put(store, "scan/a")
    await _put(store, "scan/a", source="website")

    gone = await store.menus.take_down("scan", "scan/a")

    assert gone.menus == 1
    assert await store.menus.get("scan", "scan/a") is None
    assert await store.menus.get("website", "scan/a") is not None


async def test_take_down_of_nothing_changes_nothing(store: Store) -> None:
    await _put(store, "scan/a")

    gone = await store.menus.take_down("scan", "scan/missing")

    assert gone.menus == 0
    assert gone.cells == frozenset()
    assert len(await store.tiles.tile(_cell(TEL_AVIV))) == 1


async def test_a_menu_taken_down_can_be_uploaded_again(store: Store) -> None:
    await _put(store, "place/osm:node/9")
    await store.menus.take_down("scan", "place/osm:node/9")

    again = await _put(store, "place/osm:node/9")

    assert again.created is True
    assert len(await store.tiles.tile(_cell(TEL_AVIV))) == 1


# --- correcting a restaurant's name or place (#662) -----------------------------


async def test_correct_place_renames_a_place_under_every_source(store: Store) -> None:
    await _put(store, "place/osm:node/9", source="scan", address="Herzl 5")
    await _put(store, "place/osm:node/9", source="website", now=NOW + timedelta(1))
    before = await store.menus.get("scan", "place/osm:node/9")

    corrected = await store.menus.correct_place(
        "website", "place/osm:node/9", name="Hamosad Bar", city="Jaffa"
    )

    assert corrected.menus == 2
    assert _cell(TEL_AVIV) in corrected.cells
    for source in ("scan", "website"):
        record = await store.menus.get(source, "place/osm:node/9")
        assert record is not None
        assert record.venue_name == "Hamosad Bar"
        assert record.city == "Jaffa"
    scan = await store.menus.get("scan", "place/osm:node/9")
    assert scan is not None and before is not None
    assert scan.address == "Herzl 5", "a field not given is kept"
    assert scan.menu_json == before.menu_json
    assert scan.last_seen_at == before.last_seen_at
    assert scan.submission_count == before.submission_count
    [pin] = await store.tiles.tile(_cell(TEL_AVIV))
    assert pin.name == "Hamosad Bar"
    summaries = await store.menus.in_area(
        CENTRE,
        min_score=None,
        verdict=None,
        sources=(),
        limit=10,
        offset=0,
    )
    assert {summary.venue_name for summary in summaries} == {"Hamosad Bar"}


async def test_correct_place_of_a_key_that_is_not_a_place_changes_that_menu(
    store: Store,
) -> None:
    await _put(store, "scan/a")
    await _put(store, "scan/a", source="website")

    corrected = await store.menus.correct_place("scan", "scan/a", address="Dizengoff 1")

    assert corrected.menus == 1
    scan = await store.menus.get("scan", "scan/a")
    website = await store.menus.get("website", "scan/a")
    assert scan is not None and website is not None
    assert scan.address == "Dizengoff 1"
    assert website.address is None


async def test_correct_place_of_nothing_changes_nothing(store: Store) -> None:
    corrected = await store.menus.correct_place("scan", "scan/missing", name="X")

    assert corrected.menus == 0
    assert corrected.cells == frozenset()


# --- the analysis cache --------------------------------------------------------


async def test_the_analysis_cache_reads_what_it_wrote(store: Store) -> None:
    analysis = MenuAnalysed.model_validate(ALL_GREEN)

    assert await store.analysis_cache.read("k1", 3600, NOW) is None
    await store.analysis_cache.write("k1", analysis, NOW)

    fresh = await store.analysis_cache.read("k1", 3600, NOW + timedelta(minutes=59))
    assert fresh == analysis
    stale = await store.analysis_cache.read("k1", 3600, NOW + timedelta(minutes=61))
    assert stale is None
    assert await store.analysis_cache.read("k2", 3600, NOW) is None


async def test_the_analysis_cache_replaces_an_entry(store: Store) -> None:
    await store.analysis_cache.write("k", MenuAnalysed.model_validate(ALL_RED), NOW)
    later = NOW + timedelta(hours=2)
    await store.analysis_cache.write("k", MenuAnalysed.model_validate(MIXED), later)

    read = await store.analysis_cache.read("k", 3600, later)
    assert read == MenuAnalysed.model_validate(MIXED)


# --- the prediction log --------------------------------------------------------


def _prediction(at: datetime, marker: str) -> dict[str, Any]:
    return {
        "bundle_version": "0.5.1",
        "source": "scan",
        "created_at": at,
        "expires_at": at + timedelta(days=90),
        "dishes": [
            {
                "key": marker,
                "input": {"name": "סטייק"},
                "output": {"verdict": "orderAsIs"},
                "verdict": "orderAsIs",
                "unsure": False,
            }
        ],
    }


async def test_predictions_read_back_oldest_first_across_pages(store: Store) -> None:
    for minute in (3, 1, 4, 0, 2):
        await store.predictions.add(
            _prediction(NOW + timedelta(minutes=minute), str(minute))
        )

    documents = [document async for document in store.predictions.read_all(page_size=2)]

    assert [document["dishes"][0]["key"] for document in documents] == [
        "0",
        "1",
        "2",
        "3",
        "4",
    ]
    first = documents[0]
    assert first["created_at"] == NOW
    assert first["expires_at"] == NOW + timedelta(days=90)
    assert first["bundle_version"] == "0.5.1"
    assert first["dishes"][0]["input"] == {"name": "סטייק"}


async def test_no_predictions_read_as_none(store: Store) -> None:
    assert [document async for document in store.predictions.read_all()] == []


# --- the paid model's month (D64) ----------------------------------------------


async def test_a_month_nobody_spent_in_reads_as_zeros(store: Store) -> None:
    assert await store.spend.read("2026-12") == MonthSpend(month="2026-12")


async def test_money_is_held_then_settled_to_its_bill(store: Store) -> None:
    first = await store.spend.reserve("2026-12", 400, limit=1000)
    assert (first.allowed, first.near) == (True, False)
    assert (first.spend.reserved, first.spend.billed) == (400, 0)

    await store.spend.reserve("2026-12", 100, limit=1000)
    after = await store.spend.settle("2026-12", reserved=400, billed=30)

    assert (after.reserved, after.billed, after.requests) == (100, 30, 2)
    assert after.committed == 130
    assert await store.spend.read("2026-12") == after
    # Another month is another account.
    assert (await store.spend.read("2027-01")).committed == 0


async def test_a_hold_past_the_limit_is_refused_and_holds_nothing(
    store: Store,
) -> None:
    assert (await store.spend.reserve("2026-12", 700, limit=1000)).allowed
    refused = await store.spend.reserve("2026-12", 301, limit=1000)

    assert refused.allowed is False
    month = await store.spend.read("2026-12")
    assert (month.reserved, month.requests) == (700, 1)
    # Exactly the limit still fits.
    assert (await store.spend.reserve("2026-12", 300, limit=1000)).allowed
    assert not (await store.spend.reserve("2026-12", 1, limit=1000)).allowed


async def test_holds_at_once_never_pass_the_limit(store: Store) -> None:
    results = await asyncio.gather(
        *(store.spend.reserve("2026-12", 300, limit=1000) for _ in range(8))
    )

    assert sum(result.allowed for result in results) == 3
    month = await store.spend.read("2026-12")
    assert (month.reserved, month.requests) == (900, 3)
    assert sum(result.near for result in results) == 1


async def test_a_month_is_warned_about_once_a_limit(store: Store) -> None:
    spend = store.spend
    assert not (await spend.reserve("2026-12", 700, limit=1000)).near
    assert (await spend.reserve("2026-12", 100, limit=1000)).near
    assert not (await spend.reserve("2026-12", 100, limit=1000)).near
    # A raised limit is warned about again, and a refusal warns too.
    assert not (await spend.reserve("2026-12", 100, limit=2000)).near
    assert (await spend.reserve("2026-12", 5000, limit=2000)).near
    assert not (await spend.reserve("2026-12", 5000, limit=2000)).near


# --- the facts cache (D64) -----------------------------------------------------


async def test_the_facts_cache_keeps_a_payload_for_its_ttl(store: Store) -> None:
    payload = {"dishes": {"מנה/1": {"item_type": "dish"}}, "given_up": ["b"]}
    ttl = FACTS_CACHE_TTL_SECONDS
    await store.facts_cache.write("k", payload, NOW)

    assert await store.facts_cache.read("k", ttl, NOW) == payload
    almost = NOW + timedelta(seconds=ttl - 1)
    assert await store.facts_cache.read("k", ttl, almost) == payload
    late = NOW + timedelta(seconds=ttl + 1)
    assert await store.facts_cache.read("k", ttl, late) is None
    assert await store.facts_cache.read("other", ttl, NOW) is None


async def test_the_facts_cache_replaces_an_entry(store: Store) -> None:
    later = NOW + timedelta(days=80)
    ttl = FACTS_CACHE_TTL_SECONDS
    await store.facts_cache.write("k", {"dishes": {}}, NOW)
    await store.facts_cache.write("k", {"dishes": {"a": {}}}, later)

    read = await store.facts_cache.read("k", ttl, later + timedelta(days=80))
    assert read == {"dishes": {"a": {}}}
