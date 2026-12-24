"""The storage interface (D47): one set of repositories, two implementations.

Everything the routes and services keep lives behind the protocols here:
the shared menu store and the map built from it (:class:`MenuRepository`,
:class:`MapTileRepository`), the analysis cache
(:class:`AnalysisCacheRepository`), Keton's prediction log
(:class:`PredictionRepository`), the dish facts a paid model read
(:class:`FactsCacheRepository`) and what that model cost each month
(:class:`SpendRepository`, D64). ``app.store.sql`` implements them over
SQLAlchemy (today's tables, for local development and the tests) and
``app.store.firestore_store`` over Firestore (the cloud);
``STORE_BACKEND`` picks one (``app.store.build_store``).

Records are plain frozen dataclasses, never ORM rows or Firestore
snapshots, so a caller cannot tell the implementations apart. Timestamps
are aware UTC. Nothing here takes an install id (D24).

The map's shapes are pure functions here too, so both implementations
answer a tile or a cluster cell byte for byte the same:

- **A restaurant's id** (:func:`restaurant_id`): ``place_<place id>`` for a
  menu keyed by its place (D46, ``place/<id>``), with ``%`` and ``/``
  percent-encoded (Firestore forbids ``/`` in a document id), so
  ``place/osm:node/123`` is ``place_osm:node%2F123``; a menu keyed any
  other way is ``ref_<source>_<encoded platform id>``. A client gets the
  menu's key back by URL-decoding what follows the prefix. An id longer
  than Firestore's 1,500 bytes is ``<prefix>h_<sha256>`` instead.
- **A pin** (:func:`pin_of`): of a restaurant's menus that have
  coordinates, the one seen last (ties by source name) gives the pin its
  name, place, score, green count, source and fit (D64).
- **A cluster** (:func:`clusters_of`): per non-empty geohash5 child, the
  number of pins and the mean of their coordinates.
"""

import hashlib
import json
from collections.abc import AsyncIterator, Iterable, Mapping, Sequence
from dataclasses import dataclass, replace
from datetime import UTC, datetime
from typing import TYPE_CHECKING, Any, Final, Literal, Protocol
from urllib.parse import quote, unquote

from app.facts.fit import readable_fit
from app.keto.models import MenuAnalysed
from app.keto.score import VerdictCounts
from app.store import geohash

if TYPE_CHECKING:
    from app.store.uploads import UploadMode

PinSource = Literal["scan", "paste", "website", "pdf", "seed"]
"""Where a pin's menu came from, as the map shows it: the stored source,
or what an upload said more precisely (``paste``, ``pdf``). ``seed`` is
Komeet's own script (D49) and is never accepted from an upload."""

PIN_SOURCES: Final[tuple[str, ...]] = ("scan", "paste", "website", "pdf", "seed")

ANALYSIS_CACHE_TTL_SECONDS: Final = 7 * 24 * 3600
"""How long the analysis cache keeps one Keton analysis (#333). A changed dish
is another key, so the time only clears out what nobody opens."""

FACTS_CACHE_TTL_SECONDS: Final = 90 * 24 * 3600
"""How long a menu's facts are kept (D64). They do not go stale, and each day
longer is a day a menu is not paid for again."""

PLACE_KEY_PREFIX: Final = "place/"
"""A stored menu keyed by its restaurant's place (D46)."""

MAX_DOCUMENT_ID_BYTES: Final = 1500
"""Firestore's limit on a document id."""


@dataclass(frozen=True, slots=True)
class Area:
    """A box on the map: ``south <= latitude <= north`` and ``west <=
    longitude <= east``. It never crosses the antimeridian."""

    west: float
    south: float
    east: float
    north: float

    def holds(self, latitude: float, longitude: float) -> bool:
        """Whether the point lies in the box, edges included."""
        return (
            self.south <= latitude <= self.north and self.west <= longitude <= self.east
        )


@dataclass(frozen=True, slots=True)
class MenuSummary:
    """One stored menu as the map lists it: no menu, no analysis.

    ``counts`` and ``food_score`` are the server's food-only reduction of the
    served analysis (D21), both None when it has none it can read.
    ``score`` is the client's own top-level score, kept as uploaded.
    """

    source: str
    platform_id: str
    venue_name: str | None
    city: str | None
    address: str | None
    place_id: str | None
    latitude: float | None
    longitude: float | None
    dish_count: int
    score: float | None
    counts: VerdictCounts | None
    food_score: float | None
    first_seen_at: datetime
    last_seen_at: datetime
    submission_count: int
    origin: str | None = None
    """What the upload said the menu came from (``paste``, ``pdf``,
    ``seed``...), or None: the pin then shows ``source``."""
    fit: dict[str, Any] | None = None
    """How many food dishes suit which preferences (``app.facts.fit``, D64),
    or None while nobody read the menu's facts."""

    @property
    def located(self) -> bool:
        """Whether it has both coordinates: only then is it on the map."""
        return self.latitude is not None and self.longitude is not None


@dataclass(frozen=True, slots=True)
class StoredMenuRecord(MenuSummary):
    """One stored menu with its content: the menu and analysis as the JSON
    text they were stored as (``app.services.menu_store.to_json``)."""

    menu_json: str = "{}"
    analysis_json: str | None = None


@dataclass(frozen=True, slots=True)
class Upserted:
    """What one upload did: whether the menu is new, how many uploads it
    has had, and the map cells whose answer it may have changed (tiles
    and their cluster cells), for the routes' in-memory cache."""

    created: bool
    submission_count: int
    cells: frozenset[str] = frozenset()
    refused: bool = False
    """A ``guarded`` upload that would have changed what the map shows of
    the restaurant (``app.store.uploads``, D62): nothing was written, and
    ``submission_count`` is the shown menu's."""


@dataclass(frozen=True, slots=True)
class Pin:
    """One restaurant on a map tile, exactly the wire shape of
    ``GET /v1/map/tiles/{cell}``."""

    id: str
    name: str
    lat: float
    lng: float
    score: float | None
    green: int
    source: str
    fit: dict[str, Any] | None = None
    # What ``GET /v1/restaurants`` filters and orders by, kept with the pin
    # and never on the wire of a tile.
    yellow: int = 0
    seen: datetime | None = None
    menu_source: str | None = None
    """The stored source of the menu shown (``source`` may say it finer)."""

    def as_json(self) -> dict[str, Any]:
        """The pin as the route answers it; ``fit`` only when it has one."""
        pin = {
            "id": self.id,
            "name": self.name,
            "lat": self.lat,
            "lng": self.lng,
            "score": self.score,
            "green": self.green,
            "source": self.source,
        }
        return pin if self.fit is None else {**pin, "fit": self.fit}


@dataclass(frozen=True, slots=True)
class Cluster:
    """One non-empty geohash5 child of a cluster request."""

    cell: str
    count: int
    lat: float
    lng: float

    def as_json(self) -> dict[str, Any]:
        """The cluster as the route answers it."""
        return {
            "cell": self.cell,
            "count": self.count,
            "lat": self.lat,
            "lng": self.lng,
        }


@dataclass(frozen=True, slots=True)
class TakenDown:
    """What taking a restaurant off the map did (#660): how many stored
    menus went, and the map cells whose answer changed, for the routes'
    in-memory cache."""

    menus: int
    cells: frozenset[str] = frozenset()


@dataclass(frozen=True, slots=True)
class PlaceCorrected:
    """What correcting a restaurant's name or place did (#662): how many
    stored menus changed, and the map cells whose answer changed."""

    menus: int
    cells: frozenset[str] = frozenset()


class StoreFullError(Exception):
    """A write would make a document bigger than Firestore allows (1 MiB),
    or a map tile bigger than its share of that. Nothing was written."""


class MenuRepository(Protocol):
    """The anonymous shared store of opened menus (D24), keyed by
    ``(source, platform_id)``, and the restaurants it puts on the map."""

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
        mode: "UploadMode" = "merge",
    ) -> Upserted:
        """Insert or refresh one menu, and with it its restaurant's summary
        and its pin on the map, in one transaction. ``mode`` says what the
        upload may do to a restaurant already on the map
        (``app.store.uploads``), decided in that same transaction.
        ``ValueError`` for NaN/Infinity; :class:`StoreFullError` past a
        document limit."""
        ...

    async def get(self, source: str, platform_id: str) -> StoredMenuRecord | None:
        """The stored menu, or None."""
        ...

    async def restaurant(
        self, source: str, platform_id: str
    ) -> StoredMenuRecord | None:
        """The stored menu when it is on the map (it has coordinates), else
        None: the restaurant page."""
        ...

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
        """The menu shown of each restaurant whose pin is inside ``area``,
        in :func:`listed`'s order; ``GET /v1/restaurants``. A store that is
        billed by the read may answer only the middle of a wide area
        (``app.store.firestore_store``)."""
        ...

    async def set_fit(
        self,
        source: str,
        platform_id: str,
        *,
        menu: Mapping[str, Any],
        fit: dict[str, Any],
    ) -> frozenset[str]:
        """Puts ``fit`` (``app.facts.fit``, D64) on the stored menu and its
        pin, in one transaction, and answers the map cells it changed. Does
        nothing unless the stored menu has ``menu``'s very dishes
        (:func:`same_dishes`). A later upload of other dishes drops it."""
        ...

    async def take_down(self, source: str, platform_id: str) -> TakenDown:
        """Takes the restaurant of ``(source, platform_id)`` off the map in
        one transaction (#660, an upheld report): every menu of a place
        (``place/<id>``, under every source), else that one menu, with its
        restaurant and its pin. The diners' counts stay (#774). Nothing
        there: ``TakenDown(menus=0)``."""
        ...

    async def held(self, source: str, platform_id: str) -> int:
        """How many menus :meth:`take_down` would take down now."""
        ...

    async def correct_place(
        self,
        source: str,
        platform_id: str,
        *,
        name: str | None = None,
        address: str | None = None,
        city: str | None = None,
    ) -> PlaceCorrected:
        """Sets the name, address or city (each one given) of every menu
        of the restaurant of ``(source, platform_id)``, the way
        :meth:`take_down` finds them, in one transaction, and redraws its
        pin (#662, an approved correction). The menus, their analyses and
        their times are kept. Nothing there: ``PlaceCorrected(menus=0)``."""
        ...


class MapTileRepository(Protocol):
    """The map, read a tile at a time (``GET /v1/map/...``)."""

    async def tile(self, cell: str) -> list[Pin]:
        """The pins of a geohash5 cell, by id."""
        ...

    async def clusters(self, cell4: str) -> list[Cluster]:
        """The non-empty geohash5 children of a geohash4 cell, by cell."""
        ...

    async def every_pin(self) -> list[Pin]:
        """Every pin of the map, by id: for the file shipped with the web
        app (``tools/export_map_file.py``, D72) and for the search by name,
        which keeps them in memory (``app.services.tile_cache``, D101). A
        document store reads every tile that is not empty, so never call it
        for each request."""
        ...


class AnalysisCacheRepository(Protocol):
    """The D25 analysis cache: one Keton analysis per key (#333)."""

    async def read(
        self, key: str, ttl_seconds: int, now: datetime
    ) -> MenuAnalysed | None:
        """The analysis for ``key`` if fresh and still valid, else None."""
        ...

    async def write(self, key: str, analysis: MenuAnalysed, now: datetime) -> None:
        """Insert or replace the analysis for ``key``."""
        ...


class PredictionRepository(Protocol):
    """Keton's prediction log (#535): one document per analysis."""

    async def add(self, document: Mapping[str, Any]) -> None:
        """Keep one prediction document (``app.services.prediction_log``)."""
        ...

    def read_all(self, *, page_size: int = 500) -> AsyncIterator[dict[str, Any]]:
        """Every kept document, oldest first, a page at a time."""
        ...


@dataclass(frozen=True, slots=True)
class MonthSpend:
    """What the paid model cost in one UTC calendar month (D64), in whole
    millionths of a dollar, so no sum ever rounds."""

    month: str
    """``YYYY-MM``."""
    billed: int = 0
    """The bills that are known."""
    reserved: int = 0
    """What is held for requests with no bill: those in flight, and those
    whose bill never became known, which hold their money all month."""
    requests: int = 0
    """How many reservations were made."""
    warned_limit: int = 0
    """The limit the 80% warning was last given for, 0 for none: a raised
    limit is warned about again."""

    @property
    def committed(self) -> int:
        """What counts against the month's limit."""
        return self.billed + self.reserved


@dataclass(frozen=True, slots=True)
class SpendReserved:
    """What one :meth:`SpendRepository.reserve` did."""

    allowed: bool
    """Whether the money is held; false: it would pass the limit, and
    nothing was held."""
    near: bool
    """Whether this call is the month's first to reach
    :data:`SPEND_WARN_PERCENT` of the limit (or be refused by it)."""
    spend: MonthSpend
    """The month after the call."""


SPEND_WARN_PERCENT: Final = 80
"""The share of the month's limit that is worth one warning."""


class SpendRepository(Protocol):
    """The paid model's monthly bill (D64). It is in the store, not in
    memory, so a restart never starts a month's money again. Every call is
    one transaction, so two callers can never both take the last of it."""

    async def reserve(
        self, month: str, amount: int, *, limit: int, kept: int = 0
    ) -> SpendReserved:
        """Hold ``amount`` if the month's committed total then stays within
        ``limit``, less the ``kept`` that this caller may not use (D105)."""
        ...

    async def settle(self, month: str, *, reserved: int, billed: int) -> MonthSpend:
        """Exchange ``reserved``, held by an earlier :meth:`reserve` of
        ``month``, for the ``billed`` amount."""
        ...

    async def read(self, month: str) -> MonthSpend:
        """The month so far; zeros when nothing was reserved in it."""
        ...


class FactsCacheRepository(Protocol):
    """The dish facts a paid model read, by key (D64,
    ``app.services.facts``)."""

    async def read(
        self, key: str, ttl_seconds: int, now: datetime
    ) -> dict[str, Any] | None:
        """The payload kept under ``key`` if fresh and readable, else None."""
        ...

    async def write(self, key: str, payload: Mapping[str, Any], now: datetime) -> None:
        """Insert or replace the payload under ``key``.
        :class:`StoreFullError` past a document limit."""
        ...


class Store(Protocol):
    """Every repository of one backing store, and its lifetime."""

    @property
    def menus(self) -> MenuRepository:
        """The shared menu store and its restaurants."""
        ...

    @property
    def tiles(self) -> MapTileRepository:
        """The map's tiles and clusters."""
        ...

    @property
    def analysis_cache(self) -> AnalysisCacheRepository:
        """The analysis cache."""
        ...

    @property
    def predictions(self) -> PredictionRepository:
        """Keton's prediction log."""
        ...

    @property
    def facts_cache(self) -> FactsCacheRepository:
        """The dish facts a paid model read (D64)."""
        ...

    @property
    def spend(self) -> SpendRepository:
        """The paid model's monthly bill (D64)."""
        ...

    async def open(self) -> None:
        """Get ready to serve (the lifespan's start)."""
        ...

    async def purge_expired(self, now: datetime) -> int:
        """Delete what has outlived its time; how many went."""
        ...

    async def aclose(self) -> None:
        """Release connections (the lifespan's end)."""
        ...


# --- pure shapes, shared by both implementations ------------------------------


def spend_reserved(
    month: MonthSpend, amount: int, limit: int, kept: int = 0
) -> SpendReserved:
    """:meth:`SpendRepository.reserve`'s decision, from the month as read. The
    warning is about the whole limit, whatever is kept."""
    allowed = month.committed + amount <= limit - kept
    after = (
        replace(month, reserved=month.reserved + amount, requests=month.requests + 1)
        if allowed
        else month
    )
    refused = month.committed + amount > limit
    reached = refused or after.committed * 100 >= limit * SPEND_WARN_PERCENT
    near = reached and month.warned_limit != limit
    if near:
        after = replace(after, warned_limit=limit)
    return SpendReserved(allowed=allowed, near=near, spend=after)


def spend_settled(month: MonthSpend, reserved: int, billed: int) -> MonthSpend:
    """:meth:`SpendRepository.settle`'s result, from the month as read."""
    return replace(
        month,
        reserved=max(0, month.reserved - reserved),
        billed=month.billed + billed,
    )


def facts_payload(text: Any) -> dict[str, Any] | None:
    """A cached payload's JSON text as a dict; None when it does not read."""
    try:
        payload = json.loads(text)
    except (TypeError, ValueError):
        return None
    return payload if isinstance(payload, dict) else None


def facts_text(payload: Mapping[str, Any]) -> str:
    """``payload`` as the JSON text both stores keep."""
    return json.dumps(
        payload, ensure_ascii=False, separators=(",", ":"), allow_nan=False
    )


def same_dishes(menu_json: str, menu: Mapping[str, Any]) -> bool:
    """Whether the stored ``menu_json`` lists exactly ``menu``'s categories
    and dishes; its venue, time and currency may differ."""
    try:
        stored = json.loads(menu_json)
    except ValueError:
        return False
    return isinstance(stored, dict) and stored.get("categories") == menu.get(
        "categories"
    )


def _encoded(text: str) -> str:
    return quote(text, safe=":,")


def restaurant_id(source: str, platform_id: str) -> str:
    """The id of the restaurant a stored menu belongs to (module docstring).

    Menus of one place under two sources (a website and a scan) share it,
    so they are one restaurant and one pin; any other key is its own.
    """
    if platform_id.startswith(PLACE_KEY_PREFIX):
        prefix, rest = "place_", platform_id[len(PLACE_KEY_PREFIX) :]
    else:
        prefix, rest = f"ref_{source}_", platform_id
    candidate = prefix + _encoded(rest)
    if len(candidate.encode("utf-8")) <= MAX_DOCUMENT_ID_BYTES:
        return candidate
    digest = hashlib.sha256(rest.encode("utf-8")).hexdigest()
    return f"{prefix}h_{digest}"


def menu_key(pin: Pin) -> tuple[str, str] | None:
    """The ``(source, platform_id)`` of the menu ``pin`` shows, read back from
    its id. An id that was too long to hold it gives a key no menu has."""
    source = pin.menu_source or pin.source
    for prefix, start in (("place_", PLACE_KEY_PREFIX), (f"ref_{source}_", "")):
        if pin.id.startswith(prefix):
            return source, start + unquote(pin.id[len(prefix) :])
    return None


def pin_source(summary: MenuSummary) -> str:
    """What a pin says its menu came from: the upload's ``origin`` when it
    names a pin source, else the stored ``source``."""
    if summary.origin in PIN_SOURCES:
        return summary.origin
    return summary.source


def chosen[S: MenuSummary](summaries: Iterable[S]) -> S | None:
    """The menu a restaurant's pin shows: of those with coordinates, the
    one seen last, ties broken by the larger source name; None if none
    has coordinates."""
    located = [summary for summary in summaries if summary.located]
    if not located:
        return None
    return max(located, key=lambda summary: (summary.last_seen_at, summary.source))


def pin_of(rid: str, summaries: Iterable[MenuSummary]) -> Pin | None:
    """The pin of restaurant ``rid`` (module docstring), or None when none
    of its menus has coordinates."""
    summary = chosen(summaries)
    if summary is None:
        return None
    assert summary.latitude is not None and summary.longitude is not None
    return Pin(
        id=rid,
        name=summary.venue_name or summary.address or "",
        lat=summary.latitude,
        lng=summary.longitude,
        score=None if summary.counts is None else summary.food_score,
        green=0 if summary.counts is None else summary.counts.green,
        source=pin_source(summary),
        fit=readable_fit(summary.fit),
        yellow=0 if summary.counts is None else summary.counts.yellow,
        seen=summary.last_seen_at,
        menu_source=summary.source,
    )


def tile_cell(pin: Pin) -> str:
    """The geohash5 cell a pin is filed under."""
    return geohash.encode(pin.lat, pin.lng, geohash.TILE_PRECISION)


def pin_cells(pin: Pin | None) -> frozenset[str]:
    """The tile and cluster cells that hold ``pin``; none without one."""
    if pin is None:
        return frozenset()
    cell = tile_cell(pin)
    return frozenset({cell, cell[: geohash.CLUSTER_PRECISION]})


def cluster_of(cell: str, pins: Sequence[Pin]) -> Cluster | None:
    """One geohash5 cell's cluster entry, or None when it has no pin."""
    if not pins:
        return None
    return Cluster(
        cell=cell,
        count=len(pins),
        lat=sum(pin.lat for pin in pins) / len(pins),
        lng=sum(pin.lng for pin in pins) / len(pins),
    )


def clusters_of(pins: Iterable[Pin]) -> list[Cluster]:
    """Pins grouped by geohash5 cell, as cluster entries sorted by cell."""
    by_cell: dict[str, list[Pin]] = {}
    for pin in pins:
        by_cell.setdefault(tile_cell(pin), []).append(pin)
    entries = (cluster_of(cell, by_cell[cell]) for cell in sorted(by_cell))
    return [entry for entry in entries if entry is not None]


def _listing_key(pin: Pin) -> tuple[Any, ...]:
    return (
        pin.score is None,
        -(pin.score or 0.0),
        0.0 if pin.seen is None else -pin.seen.timestamp(),
        pin.menu_source or "",
        pin.id,
    )


def listed(
    pins: Iterable[Pin],
    area: Area,
    *,
    min_score: float | None,
    verdict: str | None,
    sources: Sequence[str],
) -> list[Pin]:
    """The pins ``GET /v1/restaurants`` lists, in its order: those inside
    ``area`` that pass its filters, best food score first (none last), then
    newest, then by source and id, so a page boundary is stable.

    ``min_score`` keeps a food score at least it (so a restaurant with no
    score is left out); ``verdict`` keeps one with a food dish of that
    verdict (``orderAsIs``: green, ``modifiable``: yellow); ``sources``, when
    not empty, keeps menus of those stored sources."""
    kept = [
        pin
        for pin in pins
        if area.holds(pin.lat, pin.lng)
        and (min_score is None or (pin.score is not None and pin.score >= min_score))
        and (verdict != "orderAsIs" or pin.green > 0)
        and (verdict != "modifiable" or pin.yellow > 0)
        and (not sources or pin.menu_source in sources)
    ]
    return sorted(kept, key=_listing_key)


def utc(moment: datetime) -> datetime:
    """``moment`` as an aware UTC time; a naive one is taken as UTC."""
    if moment.tzinfo is None:
        return moment.replace(tzinfo=UTC)
    return moment.astimezone(UTC)
