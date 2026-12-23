"""The store's small parts (D47): geohash cells, the tile cache, and the
in-memory documents' Firestore rules and read counting."""

import asyncio
from datetime import UTC, datetime
from typing import Any

import pytest

from app.services.tile_cache import TileCache, etag_of
from app.store import geohash
from app.store.base import MenuSummary, Pin, cluster_of, clusters_of, pin_source
from app.store.documents import (
    CountingDocuments,
    InMemoryDocuments,
    Query,
    Transaction,
    Where,
)

NOW = datetime(2026, 12, 1, 12, 0, tzinfo=UTC)

# --- geohash ----------------------------------------------------------------------


def test_known_geohashes() -> None:
    # The reference example (geohash.org) and Tel Aviv.
    assert geohash.encode(57.64911, 10.40744, 11) == "u4pruydqqvj"
    assert geohash.encode(32.08, 34.78, 5) == "sv8wr"
    assert geohash.encode(-90, -180, 3) == "000"
    assert geohash.encode(90, 180, 3) == "zzz"


def test_bounds_hold_the_point_half_open() -> None:
    cell = geohash.encode(32.08, 34.78, 5)
    west, south, east, north = geohash.bounds(cell)
    assert south <= 32.08 < north
    assert west <= 34.78 < east
    assert geohash.encode(south, west, 5) == cell
    assert geohash.encode(north, west, 5) != cell
    assert geohash.encode(south, east, 5) != cell


def test_cells_and_children() -> None:
    assert geohash.is_cell("sv8wr", 5)
    assert not geohash.is_cell("sv8wr", 4)
    assert not geohash.is_cell("SV8WR", 5)
    assert not geohash.is_cell("sv8wa", 5)
    children = geohash.children("sv8w")
    assert len(children) == 32
    assert len(set(children)) == 32
    assert all(child.startswith("sv8w") for child in children)


def test_bad_input_is_refused() -> None:
    with pytest.raises(ValueError):
        geohash.encode(0, 0, 0)
    with pytest.raises(ValueError):
        geohash.bounds("sv8a")


def test_pin_source_and_clusters() -> None:
    pin = Pin(id="a", name="A", lat=32.0, lng=34.0, score=None, green=0, source="scan")
    other = Pin(
        id="b", name="B", lat=32.002, lng=34.002, score=1.0, green=1, source="pdf"
    )
    assert cluster_of("x", []) is None
    [entry] = clusters_of([pin, other])
    assert entry.count == 2
    assert entry.lat == pytest.approx(32.001)
    assert entry.as_json() == {
        "cell": entry.cell,
        "count": 2,
        "lat": entry.lat,
        "lng": entry.lng,
    }


def test_an_origin_outside_the_pin_sources_shows_the_source() -> None:
    def summary(origin: str | None) -> MenuSummary:
        return MenuSummary(
            source="website",
            platform_id="x",
            venue_name=None,
            city=None,
            address=None,
            place_id=None,
            latitude=None,
            longitude=None,
            dish_count=0,
            score=None,
            counts=None,
            food_score=None,
            first_seen_at=NOW,
            last_seen_at=NOW,
            submission_count=1,
            origin=origin,
        )

    assert pin_source(summary(None)) == "website"
    assert pin_source(summary("pdf")) == "pdf"
    assert pin_source(summary("photo")) == "website"


def test_covering_names_every_cell_a_box_meets() -> None:
    west, south, east, north = 34.6, 31.9, 35.2, 32.4
    step = 0.05
    points = [
        (south + row * step, west + column * step)
        for row in range(round((north - south) / step) + 1)
        for column in range(round((east - west) / step) + 1)
    ]

    cells = geohash.covering(west, south, east, north, 4, 100)

    assert set(cells) == {geohash.encode(lat, lng, 4) for lat, lng in points}
    # Capped, it keeps those nearest the middle.
    assert geohash.covering(west, south, east, north, 4, 2) == cells[:2]
    assert geohash.encode(32.15, 34.9, 4) in cells[:2]


def test_covering_is_bounded_for_any_box() -> None:
    assert len(geohash.covering(-180, -90, 180, 90, 4, 32)) == 32
    assert geohash.covering(180, 90, 180, 90, 4, 32) == ["zzzz"]


# --- the tile cache -------------------------------------------------------------


class _Clock:
    def __init__(self) -> None:
        self.now = 0.0

    def __call__(self) -> float:
        return self.now


def _loader(bodies: list[bytes]) -> Any:
    async def load() -> bytes:
        return bodies.pop(0)

    return load


async def test_an_answer_is_kept_for_its_time() -> None:
    clock = _Clock()
    cache = TileCache(600, clock=clock)
    bodies = [b"one", b"two"]

    first = await cache.answer(("tile", "a"), _loader(bodies))
    clock.now = 599.9
    again = await cache.answer(("tile", "a"), _loader(bodies))
    clock.now = 600
    fresh = await cache.answer(("tile", "a"), _loader(bodies))

    assert first.body == again.body == b"one"
    assert fresh.body == b"two"
    assert first.etag == etag_of(b"one")
    assert etag_of(b"one").startswith('"') and len(etag_of(b"one")) == 34


async def test_forget_drops_a_cells_tiles_and_clusters() -> None:
    cache = TileCache(600, clock=_Clock())
    await cache.answer(("tile", "sv8wr"), _loader([b"t"]))
    await cache.answer(("clusters", "sv8w"), _loader([b"c"]))
    await cache.answer(("tile", "sv8wq"), _loader([b"q"]))

    cache.forget(["sv8wr", "sv8w"])

    assert len(cache) == 1


class _SlowStore:
    """A cell whose reads wait: each answers what the cell held when the
    read began."""

    def __init__(self) -> None:
        self.held = b"old"
        self.reads = 0
        self.go = asyncio.Event()

    async def load(self) -> bytes:
        self.reads += 1
        body = self.held
        await self.go.wait()
        return body


async def test_a_read_that_overlaps_a_change_is_not_kept() -> None:
    """#770: a pin taken down while its cell was being read stayed on the
    map for the cache's ten minutes."""
    cache, store = TileCache(600, clock=_Clock()), _SlowStore()
    early = asyncio.create_task(cache.answer(("tile", "a"), store.load))
    await asyncio.sleep(0)

    store.held = b"new"
    cache.forget(["a"])
    late = asyncio.create_task(cache.answer(("tile", "a"), store.load))
    await asyncio.sleep(0)
    store.go.set()
    await asyncio.gather(early, late)

    assert (await late).body == b"new"
    assert (await cache.answer(("tile", "a"), store.load)).body == b"new"
    assert store.reads == 2


async def test_readers_of_one_cold_cell_share_a_read() -> None:
    cache, store = TileCache(600, clock=_Clock()), _SlowStore()
    readers = [
        asyncio.create_task(cache.answer(("tile", "a"), store.load)) for _ in range(8)
    ]
    await asyncio.sleep(0)

    readers[0].cancel()  # the one that began it gives up
    await asyncio.sleep(0)
    store.go.set()
    answers = await asyncio.gather(*readers[1:])

    assert {answer.body for answer in answers} == {b"old"}
    assert store.reads == 1


async def test_a_failed_read_is_not_kept() -> None:
    cache = TileCache(600, clock=_Clock())

    async def broken() -> bytes:
        raise TimeoutError

    with pytest.raises(TimeoutError):
        await cache.answer(("tile", "a"), broken)

    assert (await cache.answer(("tile", "a"), _loader([b"x"]))).body == b"x"


async def test_the_oldest_cell_goes_first() -> None:
    cache = TileCache(600, clock=_Clock(), max_entries=2)
    for cell in ("a", "b", "c"):
        await cache.answer(("tile", cell), _loader([cell.encode()]))

    assert len(cache) == 2
    again = await cache.answer(("tile", "a"), _loader([b"new"]))
    assert again.body == b"new"


async def test_no_time_keeps_nothing() -> None:
    cache = TileCache(0, clock=_Clock())
    await cache.answer(("tile", "a"), _loader([b"x"]))
    assert len(cache) == 0


# --- the in-memory documents ----------------------------------------------------


async def test_queries_follow_firestore_rules() -> None:
    documents = InMemoryDocuments()
    await documents.set("r/a", {"lat": 2.0, "v": "x"})
    await documents.set("r/b", {"lat": 1.0, "v": None})
    await documents.set("r/c", {"v": "y"})  # no lat: never in a lat query
    await documents.set("r/d", {"lat": "text"})  # another type: never compared
    await documents.set("r/a/menus/scan", {"version": "old"})
    await documents.set("s/e/menus/web", {"version": "new"})

    lat = await documents.query(Query("r", limit=10, where=(Where("lat", ">=", 0),)))
    assert [path for path, _ in lat.documents] == ["r/b", "r/a"]
    assert lat.cursor is None
    not_x = await documents.query(Query("r", limit=10, where=(Where("v", "!=", "x"),)))
    assert [path for path, _ in not_x.documents] == ["r/c"]
    equal = await documents.query(Query("r", limit=10, where=(Where("v", "==", "y"),)))
    assert [path for path, _ in equal.documents] == ["r/c"]
    group = await documents.query(
        Query("menus", limit=10, group=True, where=(Where("version", "!=", "new"),))
    )
    assert [path for path, _ in group.documents] == ["r/a/menus/scan"]
    for op, expected in (("<", []), ("<=", ["r/b"]), (">", ["r/a"])):
        where = Where("lat", op, 1.0)  # type: ignore[arg-type]
        found = await documents.query(Query("r", limit=10, where=(where,)))
        assert [path for path, _ in found.documents] == expected
    boolean = Query("r", limit=10, where=(Where("lat", "==", True),))
    assert (await documents.query(boolean)).documents == []


async def test_a_full_page_carries_a_cursor() -> None:
    documents = InMemoryDocuments()
    for index in range(3):
        await documents.add("p", {"at": index})

    first = await documents.query(Query("p", limit=2, order_by="at"))
    second = await documents.query(Query("p", limit=2, order_by="at"), first.cursor)

    assert [doc["at"] for _, doc in first.documents] == [0, 1]
    assert first.cursor is not None
    assert [doc["at"] for _, doc in second.documents] == [2]
    assert second.cursor is None


async def test_a_transaction_reads_before_it_writes() -> None:
    documents = InMemoryDocuments()

    async def body(transaction: Transaction) -> None:
        await transaction.get_many(["a/b"])
        transaction.set("a/b", {"x": 1})
        await transaction.get_many(["a/c"])

    with pytest.raises(RuntimeError):
        await documents.transaction(body)
    assert documents.documents == {}


async def test_counting_bills_reads_as_firestore_does() -> None:
    documents = CountingDocuments(InMemoryDocuments())

    await documents.get_many(["a/b", "a/c"])
    await documents.query(Query("a", limit=5))
    await documents.set("a/b", {"x": 1})
    await documents.add("a", {"x": 2})

    async def body(transaction: Transaction) -> None:
        await transaction.get_many(["a/b"])
        transaction.set("a/c", {"x": 3})
        transaction.delete("a/b")

    await documents.transaction(body)
    await documents.query(Query("a", limit=5))

    # 2 asked for + 1 for an empty query + 1 in the transaction + 2 found.
    assert documents.count.reads == 6
    assert documents.count.writes == 4
    await documents.aclose()
