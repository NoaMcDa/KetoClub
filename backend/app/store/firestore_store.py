"""The Firestore store (D47): the implementation of ``app.store.base``.

The only one since D84. It runs over ``app.store.documents.Documents``: Firestore
itself, or a stand-in in memory on a laptop and in the tests. The backend is Firestore's
only reader and writer, through its own service account; the security rules deny every
client (``deploy/cloud-run/firestore.rules``). Data is written in the shape it is read
("write twice, read once"):

==========================================  =====================================
``restaurants/{rid}``                        a restaurant: its pin's fields (name,
                                             place, ``lat``/``lng``, ``geohash``,
                                             ``cell``, score, green count, source)
                                             and ``menus``, a summary of each of
                                             its menus by source. The restaurant
                                             page and the area list read it.
                                             Also the diners' counts, which stay
                                             alone after a take-down (#774).
``restaurants/{rid}/menus/{source}``         one stored menu: the menu and
                                             analysis as JSON text, the counts,
                                             times and upload count.
``map_tiles/{geohash5}``                     ``pins``: every restaurant whose pin
                                             is in the cell, sorted by id, with
                                             what the area list filters by.
``map_clusters/{geohash4}``                  ``children``: per non-empty geohash5
                                             child, its pin count and mean place.
``analysis_cache/{key}``                     one Keton analysis, ``expires_at``
                                             for the TTL policy.
``predictions/{auto id}``                    one Keton analysis's predictions,
                                             ``expires_at`` 90 days on.
``facts_cache/{key}``                        one menu's dish facts as a paid
                                             model read them (D64),
                                             ``expires_at`` for the TTL policy.
``model_spend/{YYYY-MM}``                    what that model cost in the month,
                                             kept for good.
==========================================  =====================================

``rid`` is :func:`app.store.base.restaurant_id`: a place's menus under two
sources are one restaurant and one pin.

**One transaction per upload.** :meth:`FirestoreMenus.upsert` reads the
restaurant and the menu (and the menu the map shows, when it is the
place's other source's), decides what the upload may do
(``app.store.uploads``, D62), then reads the tiles and cluster cells the
pin leaves and enters, and writes the menu, the restaurant, the tiles and
the cluster cells together (4 to 7 reads, 4 to 6 writes; a refused one 2
or 3 reads and no write). A cluster entry is
recomputed from its tile's pins, never incremented, so it cannot drift.

**Reads per screen.** A tile is one read, a cluster cell one read, a menu
one read and a restaurant page two (restaurant and menu); the routes keep
each tile and cluster answer for 10 minutes. ``GET /v1/restaurants`` finds
its restaurants in those same documents, at most
:data:`AREA_MAX_CLUSTERS` cluster cells and :data:`AREA_MAX_TILES` tiles
around the middle of its box, then reads one document for each restaurant
it answers (#763); the map reads tiles (D48).

**Limits.** A document holds at most 1 MiB. A menu over that is refused
(:class:`~app.store.base.StoreFullError`, 413 at the route). A tile holds
about 6,000 pins; past :data:`TILE_WARN_BYTES` every write logs a warning,
and past the limit the upload is refused. **Not built:** splitting a full
tile into its 32 geohash6 children (the rule: once a tile passes
:data:`TILE_WARN_BYTES`, its pins move to ``map_tiles/{geohash6}`` and the
geohash5 document holds only their cells).

**Expiry.** ``analysis_cache``, ``predictions`` and ``facts_cache`` carry
``expires_at``; Firestore's TTL policy on that field deletes them
(``deploy/cloud-run/firestore_setup.sh``), and nothing here does. A read still treats an
analysis past its age as a miss: the TTL policy deletes within a day or so, not to the
second.

**Startup.** :meth:`FirestoreStore.open` reads one document, and a server
that cannot read it does not start (D84). The counts of menus written under
older keto code (``counts_version``) are refreshed by a background task, one
query that reads a single document when nothing is stale.

Nothing here holds an install id (D24).
"""

import asyncio
import json
import logging
from collections import Counter
from collections.abc import AsyncIterator, Mapping, Sequence
from datetime import UTC, datetime, timedelta
from typing import Any, Final

from pydantic import ValidationError

from app.keto.models import MenuAnalysed, to_json
from app.keto.score import VerdictCounts
from app.services import menu_store
from app.store import geohash
from app.store.base import (
    ANALYSIS_CACHE_TTL_SECONDS,
    FACTS_CACHE_TTL_SECONDS,
    Area,
    Cluster,
    MenuSummary,
    MonthSpend,
    Pin,
    PlaceCorrected,
    SpendReserved,
    StoredMenuRecord,
    StoreFullError,
    StoreUnusableError,
    TakenDown,
    Upserted,
    chosen,
    cluster_of,
    facts_payload,
    facts_text,
    listed,
    pin_of,
    restaurant_id,
    same_dishes,
    spend_reserved,
    spend_settled,
    tile_cell,
    utc,
)
from app.store.documents import Document, Documents, Query, Transaction, Where
from app.store.uploads import Upload, UploadMode

logger = logging.getLogger("ketoclub.store")

RESTAURANTS: Final = "restaurants"
MENUS: Final = "menus"
TILES: Final = "map_tiles"
CLUSTERS: Final = "map_clusters"
ANALYSIS_CACHE: Final = "analysis_cache"
STARTUP_CHECK: Final = "startup/check"
"""The document :meth:`FirestoreStore.open` reads. Nothing writes it: a read
that finds nothing shows as well that Firestore answers."""
PREDICTIONS: Final = "predictions"
FACTS_CACHE: Final = "facts_cache"
MODEL_SPEND: Final = "model_spend"

MAX_DOCUMENT_BYTES: Final = 1_048_576 - 2048
"""Firestore's 1 MiB per document, less room for the path and overhead."""

TILE_WARN_BYTES: Final = 800_000
"""Past this a tile is close to full: each write to it logs a warning (the
point at which it should split into geohash6, which is not built)."""

AREA_MAX_CLUSTERS: Final = 32
AREA_MAX_TILES: Final = 64
"""What one ``GET /v1/restaurants`` reads to find its restaurants, at most:
the cluster cells its box meets, then those of their tiles that hold a pin
inside it. A wider box answers for its middle, about 140 by 80 km."""

REFRESH_PAGE: Final = 100


def document_bytes(value: Any) -> int:
    """Firestore's stored size of a value (its storage size rules): text is
    its UTF-8 length plus one, a number or time 8, a map or array the sum
    of its parts, each map key its UTF-8 length plus one; a document adds
    32 bytes."""
    if value is None or isinstance(value, bool):
        return 1
    if isinstance(value, int | float | datetime):
        return 8
    if isinstance(value, str):
        return len(value.encode("utf-8")) + 1
    if isinstance(value, Mapping):
        return sum(
            len(str(key).encode("utf-8")) + 1 + document_bytes(item)
            for key, item in value.items()
        )
    if isinstance(value, list | tuple):
        return sum(document_bytes(item) for item in value)
    return len(str(value).encode("utf-8")) + 1


def checked_document(path: str, document: Document) -> Document:
    """``document``, or :class:`StoreFullError` when it is over the limit."""
    size = document_bytes(document) + 32 + len(path.encode("utf-8"))
    if size > MAX_DOCUMENT_BYTES:
        raise StoreFullError(f"{path.split('/')[0]} document of {size} bytes")
    return document


# --- documents <-> records -------------------------------------------------------


def _counts_json(counts: VerdictCounts | None) -> dict[str, int] | None:
    if counts is None:
        return None
    return {
        "green": counts.green,
        "yellow": counts.yellow,
        "hidden_carb_yellow": counts.hidden_carb_yellow,
        "red": counts.red,
    }


def _counts_of(value: Any) -> VerdictCounts | None:
    if not isinstance(value, Mapping):
        return None
    return VerdictCounts(
        green=int(value["green"]),
        yellow=int(value["yellow"]),
        hidden_carb_yellow=int(value["hidden_carb_yellow"]),
        red=int(value["red"]),
    )


_SUMMARY_KEYS: Final = (
    "source",
    "platform_id",
    "venue_name",
    "city",
    "address",
    "place_id",
    "latitude",
    "longitude",
    "dish_count",
    "score",
    "counts",
    "food_score",
    "first_seen_at",
    "last_seen_at",
    "submission_count",
    "origin",
    "fit",
)
"""What a restaurant keeps of each of its menus, and every menu field but
its content."""


def _float(value: Any) -> float | None:
    return None if value is None else float(value)


def summary_from(document: Mapping[str, Any]) -> MenuSummary:
    """A menu summary from a menu document or a restaurant's ``menus``
    entry."""
    return MenuSummary(
        source=document["source"],
        platform_id=document["platform_id"],
        venue_name=document.get("venue_name"),
        city=document.get("city"),
        address=document.get("address"),
        place_id=document.get("place_id"),
        latitude=_float(document.get("latitude")),
        longitude=_float(document.get("longitude")),
        dish_count=int(document["dish_count"]),
        score=_float(document.get("score")),
        counts=_counts_of(document.get("counts")),
        food_score=_float(document.get("food_score")),
        first_seen_at=utc(document["first_seen_at"]),
        last_seen_at=utc(document["last_seen_at"]),
        submission_count=int(document["submission_count"]),
        origin=document.get("origin"),
        fit=document.get("fit"),
    )


def record_from(document: Mapping[str, Any]) -> StoredMenuRecord:
    """A stored menu record from its menu document."""
    summary = summary_from(document)
    fields = {key: getattr(summary, key) for key in _SUMMARY_KEYS}
    return StoredMenuRecord(
        **fields,
        menu_json=document["menu_json"],
        analysis_json=document.get("analysis_json"),
    )


def _document_of(record: StoredMenuRecord) -> Document:
    """A menu document's stored fields, from its record."""
    return {
        **{key: getattr(record, key) for key in _SUMMARY_KEYS},
        "menu_json": record.menu_json,
        "analysis_json": record.analysis_json,
    }


def _summary_json(document: Mapping[str, Any]) -> dict[str, Any]:
    return {key: document.get(key) for key in _SUMMARY_KEYS}


def _pin_json(pin: Pin) -> dict[str, Any]:
    return {
        **pin.as_json(),
        "yellow": pin.yellow,
        "seen": pin.seen,
        "menu_source": pin.menu_source,
    }


def _pin_from(value: Mapping[str, Any]) -> Pin:
    return Pin(
        id=str(value["id"]),
        name=str(value["name"]),
        lat=float(value["lat"]),
        lng=float(value["lng"]),
        score=_float(value.get("score")),
        green=int(value["green"]),
        source=str(value["source"]),
        fit=value.get("fit"),
        yellow=int(value.get("yellow") or 0),
        seen=value.get("seen"),
        menu_source=value.get("menu_source"),
    )


def _meets(area: Area, cell: str) -> bool:
    """Whether the box of ``cell`` and ``area`` touch."""
    west, south, east, north = geohash.bounds(cell)
    return (
        west <= area.east
        and east >= area.west
        and south <= area.north
        and north >= area.south
    )


def restaurant_path(rid: str) -> str:
    return f"{RESTAURANTS}/{rid}"


def menu_path(rid: str, source: str) -> str:
    return f"{RESTAURANTS}/{rid}/{MENUS}/{source}"


# --- the upload, and the counts refresh, in one transaction ------------------------


def _merged(
    upload: Upload, source: str, platform_id: str, old: Document | None
) -> Document:
    """The menu document after a ``merge``.

    A new menu starts with a count of 1. A stored one keeps
    ``first_seen_at``, moves ``last_seen_at`` and counts one more upload. Its
    menu and analysis are replaced together, so the analysis always describes
    the menu beside it, and only by an upload that is not weaker
    (``menu_store.is_weaker_upload``, #688). The name, the city, the address,
    the place id and the origin are each replaced when the upload carries one,
    and the coordinates as a pair."""
    if old is None:
        return upload.replacing(source, platform_id, None, None)
    new = dict(old)
    # The menu and its analysis are replaced together; a weaker upload
    # only counts as a sighting (#688).
    if not menu_store.is_weaker_upload(
        dish_count=upload.dish_count,
        analysis_json=upload.analysis_json,
        stored_dish_count=int(old["dish_count"]),
        stored_analysis_json=old.get("analysis_json"),
    ):
        if not same_dishes(old["menu_json"], upload.menu):
            # It described the old dishes (D64).
            new["fit"] = None
        new["menu_json"] = upload.menu_json
        new["dish_count"] = upload.dish_count
        new["analysis_json"] = upload.analysis_json
        new["score"] = upload.score
    for key in ("venue_name", "city", "address", "place_id", "origin"):
        if getattr(upload, key) is not None:
            new[key] = getattr(upload, key)
    if upload.located:
        new["latitude"] = upload.latitude
        new["longitude"] = upload.longitude
    new["last_seen_at"] = upload.now
    new["submission_count"] = int(old["submission_count"]) + 1
    return new


def _with_counts(document: Document, rid: str) -> Document:
    """``document`` with its food-only counts recomputed (D21)."""
    counts = menu_store.food_counts(
        document["menu_json"], document.get("analysis_json")
    )
    document["counts"] = _counts_json(counts)
    document["food_score"] = None if counts is None else counts.score
    document["counts_version"] = menu_store.counts_version()
    document["restaurant_id"] = rid
    return document


async def _shown(
    transaction: Transaction,
    rid: str,
    restaurant: Mapping[str, Any],
    read: Mapping[str, Document | None],
) -> StoredMenuRecord | None:
    """The menu the map shows of ``restaurant`` (``app.store.base.chosen``),
    with its content: from the documents already ``read``, else one more
    read."""
    summary = chosen(
        summary_from(entry) for entry in (restaurant.get("menus") or {}).values()
    )
    if summary is None:
        return None
    path = menu_path(rid, summary.source)
    if path not in read:
        read = await transaction.get_many([path])
    document = read[path]
    return None if document is None else record_from(document)


async def _write_upload(
    transaction: Transaction,
    *,
    rid: str,
    source: str,
    platform_id: str,
    upload: Upload,
    mode: UploadMode,
) -> Upserted:
    """The one transaction behind an upload: what it may do to the
    restaurant is decided here (``app.store.uploads``), then the menu, its
    restaurant, its pin's tiles and their cluster cells are written."""
    rpath, mpath = restaurant_path(rid), menu_path(rid, source)
    found = await transaction.get_many([rpath, mpath])
    restaurant, old = found[rpath] or {}, found[mpath]
    shown = (
        None if mode == "merge" else await _shown(transaction, rid, restaurant, found)
    )
    if mode == "guarded" and shown is not None:
        if upload.changes(shown):
            return Upserted(
                created=False,
                submission_count=shown.submission_count,
                refused=True,
            )
        # A sighting of the menu shown, whichever source it came from.
        menu_doc = {**_document_of(shown), **upload.sighted(shown)}
        created = False
    else:
        created = old is None
        if mode == "replace":
            before = None if old is None else record_from(old)
            menu_doc = upload.replacing(source, platform_id, before, shown)
        else:
            menu_doc = _merged(upload, source, platform_id, old)
    return await _rewrite(
        transaction, rid=rid, menu_doc=menu_doc, restaurant=restaurant, created=created
    )


async def _recount(
    transaction: Transaction, *, rid: str, source: str
) -> Upserted | None:
    """The one transaction behind a counts refresh; None with no menu."""
    rpath, mpath = restaurant_path(rid), menu_path(rid, source)
    found = await transaction.get_many([rpath, mpath])
    stored = found[mpath]
    if stored is None:
        return None
    return await _rewrite(
        transaction,
        rid=rid,
        menu_doc=dict(stored),
        restaurant=found[rpath] or {},
        created=False,
    )


async def _rewrite(
    transaction: Transaction,
    *,
    rid: str,
    menu_doc: Document,
    restaurant: Mapping[str, Any],
    created: bool,
) -> Upserted:
    """Writes ``menu_doc`` with its counts, and with it its restaurant, its
    pin's tiles and their cluster cells."""
    source = str(menu_doc["source"])
    mpath, rpath = menu_path(rid, source), restaurant_path(rid)
    menu_doc = checked_document(mpath, _with_counts(menu_doc, rid))
    menus = dict(restaurant.get("menus") or {})
    menus[source] = _summary_json(menu_doc)
    pin = pin_of(rid, (summary_from(entry) for entry in menus.values()))
    tiles = _TileChange(rid, restaurant.get("cell"), pin)
    await tiles.read(transaction)

    # Every read is done: from here on, only writes.
    transaction.set(mpath, menu_doc)
    restaurant_doc = _restaurant_doc(restaurant, menus, pin, menu_doc["last_seen_at"])
    transaction.set(rpath, checked_document(rpath, restaurant_doc))
    tiles.write(transaction)

    return Upserted(
        created=created,
        submission_count=int(menu_doc["submission_count"]),
        cells=tiles.cells,
    )


class _TileChange:
    """The map tiles and cluster cells one restaurant's pin leaves and
    enters (``pin`` None: it leaves its old cell and enters none). Read
    inside a transaction before any write, then written; a cluster entry is
    recomputed from its tile's pins, never incremented."""

    def __init__(self, rid: str, old_cell: str | None, pin: Pin | None) -> None:
        self._rid = rid
        self._pin = pin
        self._new_cell = None if pin is None else tile_cell(pin)
        tile_cells = sorted({cell for cell in (old_cell, self._new_cell) if cell})
        cluster_cells = sorted(
            {cell[: geohash.CLUSTER_PRECISION] for cell in tile_cells}
        )
        self._tile_paths = {cell: f"{TILES}/{cell}" for cell in tile_cells}
        self._cluster_paths = {cell: f"{CLUSTERS}/{cell}" for cell in cluster_cells}
        self._current: dict[str, Document | None] = {}
        self._tiles: dict[str, list[Pin]] = {}

    @property
    def cells(self) -> frozenset[str]:
        """Every tile and cluster cell this change touches."""
        return frozenset([*self._tile_paths, *self._cluster_paths])

    async def read(self, transaction: Transaction) -> None:
        """Reads the cells and works out each tile's new pins."""
        if self._tile_paths:
            self._current = await transaction.get_many(
                [*self._tile_paths.values(), *self._cluster_paths.values()]
            )
        for cell, path in self._tile_paths.items():
            stored = self._current.get(path) or {}
            pins = [
                _pin_from(entry)
                for entry in stored.get("pins", [])
                if entry["id"] != self._rid
            ]
            if self._pin is not None and cell == self._new_cell:
                pins.append(self._pin)
            self._tiles[cell] = sorted(pins, key=lambda entry: entry.id)

    def write(self, transaction: Transaction) -> None:
        """Writes the tiles and cluster cells :meth:`read` worked out."""
        for cell, pins in self._tiles.items():
            path = self._tile_paths[cell]
            if pins:
                document = {"cell": cell, "pins": [_pin_json(entry) for entry in pins]}
                size = document_bytes(document)
                if size > TILE_WARN_BYTES:
                    logger.warning(
                        "map_tiles cell=%s pins=%d bytes=%d near the limit;"
                        " split it into geohash6",
                        cell,
                        len(pins),
                        size,
                    )
                transaction.set(path, checked_document(path, document))
            else:
                transaction.delete(path)
        for cell4, path in self._cluster_paths.items():
            children = dict((self._current.get(path) or {}).get("children") or {})
            for cell, pins in self._tiles.items():
                if cell.startswith(cell4):
                    entry = cluster_of(cell, pins)
                    if entry is None:
                        children.pop(cell, None)
                    else:
                        children[cell] = {
                            "count": entry.count,
                            "lat": entry.lat,
                            "lng": entry.lng,
                        }
            if children:
                transaction.set(path, {"cell": cell4, "children": children})
            else:
                transaction.delete(path)


async def _take_down(transaction: Transaction, rid: str) -> TakenDown:
    """The one transaction that takes restaurant ``rid`` off the map: its
    menus, the restaurant and its pin (#660). The diners' counts it carries
    stay, on a document with no ``menus``: the marks that make a diner count
    once outlive the menu, so counts that went with it could never be made
    again (#774)."""
    rpath = restaurant_path(rid)
    restaurant = (await transaction.get_many([rpath]))[rpath]
    if restaurant is None or not restaurant.get("menus"):
        return TakenDown(menus=0)
    menus = sorted(restaurant["menus"])
    tiles = _TileChange(rid, restaurant.get("cell"), None)
    await tiles.read(transaction)

    # Every read is done: from here on, only writes.
    for source in menus:
        transaction.delete(menu_path(rid, source))
    kept = _kept_fields(restaurant)
    if kept:
        transaction.set(rpath, checked_document(rpath, kept))
    else:
        transaction.delete(rpath)
    tiles.write(transaction)
    return TakenDown(menus=len(menus), cells=tiles.cells)


async def _correct_place(
    transaction: Transaction, rid: str, fields: Mapping[str, str]
) -> PlaceCorrected:
    """The one transaction that sets ``fields`` (``venue_name``,
    ``address``, ``city``) on every menu of restaurant ``rid`` and redraws
    its restaurant document and pin (#662)."""
    rpath = restaurant_path(rid)
    restaurant = (await transaction.get_many([rpath]))[rpath]
    if restaurant is None or not restaurant.get("menus"):
        return PlaceCorrected(menus=0)
    menus = dict(restaurant.get("menus") or {})
    paths = {source: menu_path(rid, source) for source in sorted(menus)}
    found = await transaction.get_many(list(paths.values())) if paths else {}
    changed: dict[str, Document] = {}
    for source, path in paths.items():
        stored = found.get(path)
        if stored is None:
            continue
        document = dict(stored)
        document.update(fields)
        changed[path] = checked_document(path, document)
        menus[source] = _summary_json(document)
    pin = pin_of(rid, (summary_from(entry) for entry in menus.values()))
    tiles = _TileChange(rid, restaurant.get("cell"), pin)
    await tiles.read(transaction)

    # Every read is done: from here on, only writes.
    for path, document in changed.items():
        transaction.set(path, document)
    restaurant_doc = _restaurant_doc(
        restaurant, menus, pin, restaurant.get("updated_at") or datetime.now(UTC)
    )
    transaction.set(rpath, checked_document(rpath, restaurant_doc))
    tiles.write(transaction)
    return PlaceCorrected(menus=len(changed), cells=tiles.cells)


async def _set_fit(
    transaction: Transaction,
    rid: str,
    source: str,
    menu: Mapping[str, Any],
    fit: dict[str, Any],
) -> frozenset[str]:
    """The one transaction that puts ``fit`` on a menu, its restaurant and
    its pin (D64); no cell when the stored menu has other dishes."""
    rpath, mpath = restaurant_path(rid), menu_path(rid, source)
    found = await transaction.get_many([rpath, mpath])
    restaurant, stored = found[rpath], found[mpath]
    if restaurant is None or stored is None:
        return frozenset()
    if not same_dishes(stored["menu_json"], menu):
        return frozenset()
    document = checked_document(mpath, {**stored, "fit": fit})
    menus = dict(restaurant.get("menus") or {})
    menus[source] = _summary_json(document)
    pin = pin_of(rid, (summary_from(entry) for entry in menus.values()))
    tiles = _TileChange(rid, restaurant.get("cell"), pin)
    await tiles.read(transaction)

    # Every read is done: from here on, only writes.
    transaction.set(mpath, document)
    restaurant_doc = _restaurant_doc(
        restaurant, menus, pin, restaurant.get("updated_at") or datetime.now(UTC)
    )
    transaction.set(rpath, checked_document(rpath, restaurant_doc))
    tiles.write(transaction)
    return tiles.cells


_RESTAURANT_FIELDS: Final = frozenset(
    {
        "menus",
        "name",
        "city",
        "address",
        "place_id",
        "lat",
        "lng",
        "geohash",
        "cell",
        "score",
        "green",
        "source",
        "updated_at",
    }
)
"""What an upload writes on a restaurant document."""


def _kept_fields(restaurant: Mapping[str, Any]) -> Document:
    """The fields of a restaurant document no upload writes: the
    confirmations' counts (``app.confirmations.repository``)."""
    return {
        key: value for key, value in restaurant.items() if key not in _RESTAURANT_FIELDS
    }


def _restaurant_doc(
    previous: Mapping[str, Any],
    menus: dict[str, Any],
    pin: Pin | None,
    updated_at: datetime,
) -> Document:
    """The restaurant document: its menus, and its pin's fields when it has
    one. ``lat`` is left out when it has none. Fields it does not write
    (later work's, such as ratings) are kept."""
    document = _kept_fields(previous)
    document["menus"] = menus
    document["updated_at"] = updated_at
    if pin is None:
        return document
    shown = chosen(summary_from(entry) for entry in menus.values())
    assert shown is not None  # the pin came from it
    document.update(
        {
            "name": pin.name,
            "city": shown.city,
            "address": shown.address,
            "place_id": shown.place_id,
            "lat": pin.lat,
            "lng": pin.lng,
            "geohash": geohash.encode(pin.lat, pin.lng, geohash.POINT_PRECISION),
            "cell": tile_cell(pin),
            "score": pin.score,
            "green": pin.green,
            "source": pin.source,
        }
    )
    return document


# --- the repositories ---------------------------------------------------------------


class FirestoreMenus:
    """:class:`app.store.base.MenuRepository` over ``restaurants``."""

    def __init__(self, documents: Documents) -> None:
        self._documents = documents

    async def upsert(
        self,
        *,
        source: str,
        platform_id: str,
        venue_name: str | None,
        city: str | None,
        menu: dict[str, Any],
        analysis: dict[str, Any] | None,
        now: datetime,
        latitude: float | None = None,
        longitude: float | None = None,
        address: str | None = None,
        place_id: str | None = None,
        origin: str | None = None,
        mode: UploadMode = "merge",
    ) -> Upserted:
        upload = menu_store.prepare_upload(
            venue_name=venue_name,
            city=city,
            menu=menu,
            analysis=analysis,
            now=now,
            latitude=latitude,
            longitude=longitude,
            address=address,
            place_id=place_id,
            origin=origin,
        )
        rid = restaurant_id(source, platform_id)

        async def body(transaction: Transaction) -> Upserted:
            return await _write_upload(
                transaction,
                rid=rid,
                source=source,
                platform_id=platform_id,
                upload=upload,
                mode=mode,
            )

        return await self._documents.transaction(body)

    async def get(self, source: str, platform_id: str) -> StoredMenuRecord | None:
        path = menu_path(restaurant_id(source, platform_id), source)
        document = (await self._documents.get_many([path]))[path]
        if document is None or document.get("platform_id") != platform_id:
            return None
        return record_from(document)

    async def restaurant(
        self, source: str, platform_id: str
    ) -> StoredMenuRecord | None:
        rid = restaurant_id(source, platform_id)
        rpath, mpath = restaurant_path(rid), menu_path(rid, source)
        found = await self._documents.get_many([rpath, mpath])
        menu = found[mpath]
        if (
            found[rpath] is None
            or menu is None
            or menu.get("platform_id") != platform_id
        ):
            return None
        record = record_from(menu)
        return record if record.located else None

    async def in_area(
        self,
        area: Area,
        *,
        min_score: float | None,
        verdict: str | None,
        sources: Sequence[str],
        limit: int,
        offset: int,
    ) -> list[MenuSummary]:
        middle = ((area.south + area.north) / 2, (area.west + area.east) / 2)
        clusters = geohash.covering(
            area.west,
            area.south,
            area.east,
            area.north,
            geohash.CLUSTER_PRECISION,
            AREA_MAX_CLUSTERS,
        )
        # Which tiles hold a pin at all, then the nearest of them.
        found = await self._documents.get_many([f"{CLUSTERS}/{c}" for c in clusters])
        occupied = [
            cell
            for document in found.values()
            for cell in ((document or {}).get("children") or {})
            if _meets(area, cell)
        ]
        cells = geohash.nearest(occupied, *middle, AREA_MAX_TILES)
        if len(cells) < len(occupied) or len(clusters) == AREA_MAX_CLUSTERS:
            logger.info(
                "restaurants area wide clusters=%d tiles=%d of=%d",
                len(clusters),
                len(cells),
                len(occupied),
            )
        tiles = await self._documents.get_many([f"{TILES}/{cell}" for cell in cells])
        pins = listed(
            (
                _pin_from(entry)
                for tile in tiles.values()
                for entry in (tile or {}).get("pins", [])
            ),
            area,
            min_score=min_score,
            verdict=verdict,
            sources=sources,
        )[offset : offset + limit]
        # One read for each restaurant answered.
        paths = [restaurant_path(pin.id) for pin in pins]
        restaurants = await self._documents.get_many(paths)
        summaries: list[MenuSummary] = []
        for path in paths:
            menus = (restaurants[path] or {}).get("menus") or {}
            shown = chosen(summary_from(entry) for entry in menus.values())
            if shown is not None:
                summaries.append(shown)
        return summaries

    async def set_fit(
        self,
        source: str,
        platform_id: str,
        *,
        menu: Mapping[str, Any],
        fit: dict[str, Any],
    ) -> frozenset[str]:
        rid = restaurant_id(source, platform_id)

        async def body(transaction: Transaction) -> frozenset[str]:
            return await _set_fit(transaction, rid, source, menu, fit)

        return await self._documents.transaction(body)

    async def take_down(self, source: str, platform_id: str) -> TakenDown:
        rid = restaurant_id(source, platform_id)

        async def body(transaction: Transaction) -> TakenDown:
            return await _take_down(transaction, rid)

        return await self._documents.transaction(body)

    async def correct_place(
        self,
        source: str,
        platform_id: str,
        *,
        name: str | None = None,
        address: str | None = None,
        city: str | None = None,
    ) -> PlaceCorrected:
        rid = restaurant_id(source, platform_id)
        fields = {
            key: value
            for key, value in (
                ("venue_name", name),
                ("address", address),
                ("city", city),
            )
            if value is not None
        }

        async def body(transaction: Transaction) -> PlaceCorrected:
            return await _correct_place(transaction, rid, fields)

        return await self._documents.transaction(body)

    async def refresh_counts(self) -> int:
        """Recompute every menu whose ``counts_version`` is not the current
        keto code's, with its restaurant, pin and tiles; how many. A menu
        that fails is counted, logged and left for the next start (#773)."""
        current = menu_store.counts_version()
        query = Query(
            MENUS,
            limit=REFRESH_PAGE,
            group=True,
            where=(Where("counts_version", "!=", current),),
        )
        refreshed = 0
        failed: Counter[str] = Counter()
        cursor: Any = None
        while True:
            page = await self._documents.query(query, cursor)
            for path, _ in page.documents:
                parts = path.split("/")
                rid, source = parts[1], parts[3]

                async def body(
                    transaction: Transaction, rid: str = rid, source: str = source
                ) -> Upserted | None:
                    return await _recount(transaction, rid=rid, source=source)

                try:
                    if await self._documents.transaction(body) is not None:
                        refreshed += 1
                except Exception as error:  # noqa: BLE001 - the others go on
                    failed[type(error).__name__] += 1
            # On from the last one, so a menu that failed is not met again.
            cursor = page.cursor
            if cursor is None:
                break
        if failed:
            logger.warning(
                "store refresh menus failed=%d errors=%s",
                failed.total(),
                ",".join(sorted(failed)),
            )
        return refreshed


class FirestoreTiles:
    """:class:`app.store.base.MapTileRepository`: one read a cell."""

    def __init__(self, documents: Documents) -> None:
        self._documents = documents

    async def tile(self, cell: str) -> list[Pin]:
        path = f"{TILES}/{cell}"
        document = (await self._documents.get_many([path]))[path] or {}
        return [_pin_from(entry) for entry in document.get("pins", [])]

    async def clusters(self, cell4: str) -> list[Cluster]:
        path = f"{CLUSTERS}/{cell4}"
        document = (await self._documents.get_many([path]))[path] or {}
        children: Mapping[str, Any] = document.get("children") or {}
        return [
            Cluster(
                cell=cell,
                count=int(children[cell]["count"]),
                lat=float(children[cell]["lat"]),
                lng=float(children[cell]["lng"]),
            )
            for cell in sorted(children)
        ]

    async def every_pin(self) -> list[Pin]:
        """One read per non-empty tile, a page at a time."""
        pins: list[Pin] = []
        query = Query(TILES, limit=REFRESH_PAGE)
        cursor: Any = None
        while True:
            page = await self._documents.query(query, cursor)
            for _path, document in page.documents:
                pins += [_pin_from(entry) for entry in document.get("pins", [])]
            if page.cursor is None:
                return sorted(pins, key=lambda pin: pin.id)
            cursor = page.cursor


class FirestoreAnalysisCache:
    """:class:`app.store.base.AnalysisCacheRepository`: one read a lookup.

    A cache never fails an answer: a read that fails is a miss and a write
    that fails is skipped, each one log line with the error's type."""

    def __init__(self, documents: Documents, ttl_seconds: int) -> None:
        self._documents = documents
        self._ttl = ttl_seconds

    async def read(
        self, key: str, ttl_seconds: int, now: datetime
    ) -> MenuAnalysed | None:
        path = f"{ANALYSIS_CACHE}/{key}"
        try:
            document = (await self._documents.get_many([path]))[path]
        except Exception as error:  # noqa: BLE001 - a miss, never a failure
            logger.warning("analysis_cache read failed error=%s", type(error).__name__)
            return None
        if document is None:
            return None
        if utc(now) - utc(document["created_at"]) > timedelta(seconds=ttl_seconds):
            return None
        try:
            return MenuAnalysed.model_validate_json(document["analysis_json"])
        except (ValidationError, KeyError, TypeError):
            return None

    async def write(self, key: str, analysis: MenuAnalysed, now: datetime) -> None:
        path = f"{ANALYSIS_CACHE}/{key}"
        text = json.dumps(
            to_json(analysis),
            ensure_ascii=False,
            separators=(",", ":"),
            allow_nan=False,
        )
        created_at = utc(now)
        document = {
            "analysis_json": text,
            "created_at": created_at,
            "expires_at": created_at + timedelta(seconds=self._ttl),
        }
        try:
            await self._documents.set(path, checked_document(path, document))
        except Exception as error:  # noqa: BLE001 - the answer goes out anyway
            logger.warning("analysis_cache write failed error=%s", type(error).__name__)


class FirestorePredictions:
    """:class:`app.store.base.PredictionRepository` over ``predictions``."""

    def __init__(self, documents: Documents) -> None:
        self._documents = documents

    async def add(self, document: Mapping[str, Any]) -> None:
        await self._documents.add(
            PREDICTIONS, checked_document(PREDICTIONS, dict(document))
        )

    async def read_all(self, *, page_size: int = 500) -> AsyncIterator[dict[str, Any]]:
        query = Query(PREDICTIONS, limit=page_size, order_by="created_at")
        cursor: Any = None
        while True:
            page = await self._documents.query(query, cursor)
            for _path, document in page.documents:
                yield document
            if page.cursor is None:
                return
            cursor = page.cursor


class FirestoreFactsCache:
    """:class:`app.store.base.FactsCacheRepository`: one read a lookup. An
    error reaches the caller, which decides that a cache never fails an
    answer (``app.services.facts``)."""

    def __init__(self, documents: Documents, ttl_seconds: int) -> None:
        self._documents = documents
        self._ttl = ttl_seconds

    async def read(
        self, key: str, ttl_seconds: int, now: datetime
    ) -> dict[str, Any] | None:
        path = f"{FACTS_CACHE}/{key}"
        document = (await self._documents.get_many([path]))[path]
        if document is None:
            return None
        if utc(now) - utc(document["created_at"]) > timedelta(seconds=ttl_seconds):
            return None
        return facts_payload(document.get("facts_json"))

    async def write(self, key: str, payload: Mapping[str, Any], now: datetime) -> None:
        path = f"{FACTS_CACHE}/{key}"
        created_at = utc(now)
        document = {
            "facts_json": facts_text(payload),
            "created_at": created_at,
            "expires_at": created_at + timedelta(seconds=self._ttl),
        }
        await self._documents.set(path, checked_document(path, document))


_SPEND_KEYS: Final = ("billed", "reserved", "requests", "warned_limit")


class FirestoreSpend:
    """:class:`app.store.base.SpendRepository`: one document a month, read
    and written in one transaction.

    One write at a time from this server. Every hold changes the same
    document, so holds made together would only undo each other's
    transactions until Firestore gives up on one. The transaction still
    keeps the limit between two servers.
    """

    def __init__(self, documents: Documents) -> None:
        self._documents = documents
        self._one_write = asyncio.Lock()

    async def reserve(self, month: str, amount: int, *, limit: int) -> SpendReserved:
        async def body(transaction: Transaction) -> SpendReserved:
            before = await self._month(transaction, month)
            result = spend_reserved(before, amount, limit)
            if result.spend != before:
                transaction.set(*self._document(result.spend))
            return result

        async with self._one_write:
            return await self._documents.transaction(body)

    async def settle(self, month: str, *, reserved: int, billed: int) -> MonthSpend:
        async def body(transaction: Transaction) -> MonthSpend:
            before = await self._month(transaction, month)
            after = spend_settled(before, reserved, billed)
            if after != before:
                transaction.set(*self._document(after))
            return after

        async with self._one_write:
            return await self._documents.transaction(body)

    async def read(self, month: str) -> MonthSpend:
        return await self._month(self._documents, month)

    @staticmethod
    async def _month(source: Documents | Transaction, month: str) -> MonthSpend:
        path = f"{MODEL_SPEND}/{month}"
        document = (await source.get_many([path]))[path] or {}
        return MonthSpend(
            month=month, **{key: int(document.get(key, 0)) for key in _SPEND_KEYS}
        )

    @staticmethod
    def _document(spend: MonthSpend) -> tuple[str, Document]:
        fields = {key: getattr(spend, key) for key in _SPEND_KEYS}
        return f"{MODEL_SPEND}/{spend.month}", fields


class FirestoreStore:
    """Every repository over one :class:`app.store.documents.Documents`."""

    def __init__(self, documents: Documents) -> None:
        self.documents = documents
        self._menus = FirestoreMenus(documents)
        self._tiles = FirestoreTiles(documents)
        self._analysis_cache = FirestoreAnalysisCache(
            documents, ANALYSIS_CACHE_TTL_SECONDS
        )
        self._predictions = FirestorePredictions(documents)
        self._facts_cache = FirestoreFactsCache(documents, FACTS_CACHE_TTL_SECONDS)
        self._spend = FirestoreSpend(documents)
        self._refresh: asyncio.Task[None] | None = None

    @property
    def menus(self) -> FirestoreMenus:
        return self._menus

    @property
    def tiles(self) -> FirestoreTiles:
        return self._tiles

    @property
    def analysis_cache(self) -> FirestoreAnalysisCache:
        return self._analysis_cache

    @property
    def predictions(self) -> FirestorePredictions:
        return self._predictions

    @property
    def facts_cache(self) -> FirestoreFactsCache:
        return self._facts_cache

    @property
    def spend(self) -> FirestoreSpend:
        return self._spend

    async def open(self) -> None:
        """Read one document, so a server whose store cannot be used stops
        here (:class:`~app.store.base.StoreUnusableError`), then start the
        counts refresh in the background; nothing waits on that."""
        try:
            await self.documents.get_many([STARTUP_CHECK])
        except Exception as error:
            raise StoreUnusableError(
                f"Firestore cannot be read ({type(error).__name__}), so the server"
                " does not start. Check FIRESTORE_PROJECT, FIRESTORE_DATABASE and"
                " that this server's account may use them. On a laptop with no"
                " cloud, set STORE_IN_MEMORY=true."
            ) from error
        self._refresh = asyncio.create_task(self._refresh_counts())

    async def _refresh_counts(self) -> None:
        try:
            refreshed = await self._menus.refresh_counts()
        except Exception as error:  # noqa: BLE001 - housekeeping, never fatal
            logger.warning("store refresh failed error=%s", type(error).__name__)
            return
        logger.info("store refresh menus=%d", refreshed)

    async def aclose(self) -> None:
        if self._refresh is not None:
            self._refresh.cancel()
            await asyncio.gather(self._refresh, return_exceptions=True)
            self._refresh = None
        await self.documents.aclose()
