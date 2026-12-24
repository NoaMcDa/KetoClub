"""The SQL store (D47): today's SQLAlchemy tables behind the interface.

``STORE_BACKEND=sql``, the default: local development and the tests. The
SQL itself is unchanged and stays where it was, in
``app.services.menu_store`` (``stored_menus``), ``app.services.analysis_cache``
(``analysis_cache``) and ``app.services.cache_purge``; this module only puts
the interface of ``app.store.base`` in front of it, runs it off the event
loop and turns rows into records. The module functions are looked up at
call time, so a test that replaces one (``menu_store.upsert``) still
reaches it.

**One transaction per upload.** A menu's restaurant summary and its pin are
not kept apart in SQL: both are read from the ``stored_menus`` row itself
(its coordinates, name, counts and score), so the one row an upload writes
is the whole transaction, and what an upload may do (``app.store.uploads``)
is decided in it. A tile (:meth:`SqlTiles.tile`) is a box query over the
rows, reduced to pins with the same pure functions the Firestore store
writes its tiles with, so both answer the same.

**Keton's prediction log** is the ``predictions`` table, written on a
one-thread executor of its own so a stuck database never takes the threads
the event loop's other work needs. Expired rows go in the periodic purge.

**The paid model's bill** (D64) is one ``model_spend`` row a month. A change
is written only if the row's ``version`` is still the one it was read at,
else read again: no lost update, whoever else writes, without a lock the
database would have to know.

**Startup** (:meth:`SqlStore.open`): the engine is built, every table
created, columns a model gained added, retired tables and platform menus
dropped and stale counts refreshed, exactly as the lifespan did before.
"""

import asyncio
import json
import threading
import uuid
from collections.abc import AsyncIterator, Callable, Mapping, Sequence
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from typing import Any, Final, cast

from sqlalchemy import CursorResult, Engine, select, tuple_, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool

from app.config import Settings
from app.db import add_missing_columns, build_engine
from app.keto.models import MenuAnalysed
from app.models import Base, FactsCache, ModelSpend, Prediction, StoredMenu
from app.services import analysis_cache, cache_purge, menu_store
from app.store import geohash
from app.store.base import (
    PLACE_KEY_PREFIX,
    Area,
    Cluster,
    MenuSummary,
    MonthSpend,
    Pin,
    PlaceCorrected,
    SpendReserved,
    StoredMenuRecord,
    TakenDown,
    Upserted,
    chosen,
    clusters_of,
    facts_payload,
    facts_text,
    listed,
    pin_cells,
    pin_of,
    restaurant_id,
    same_dishes,
    spend_reserved,
    spend_settled,
    tile_cell,
    utc,
)
from app.store.uploads import UploadMode

MAX_PINS_PER_QUERY: Final = 6000
"""The most rows one tile or cluster cell reads: a Firestore tile's
capacity (about 6,000 pins under 1 MiB), so the two stores stop at the same
size."""

EngineRef = Callable[[], Engine]
"""How a repository reaches the engine, which exists only once the store
is open."""


def summary_of(row: StoredMenu) -> MenuSummary:
    """A ``stored_menus`` row as a :class:`MenuSummary`."""
    return MenuSummary(**menu_store.summary_fields(row))


def _cells_of(rows: Sequence[StoredMenu]) -> frozenset[str]:
    """The tile and cluster cells of the pin one restaurant's ``rows``
    give, if any."""
    if not rows:
        return frozenset()
    rid = restaurant_id(rows[0].source, rows[0].platform_id)
    return pin_cells(pin_of(rid, [summary_of(row) for row in rows]))


def restaurants_in(engine: Engine, area: Area) -> dict[str, tuple[Pin, MenuSummary]]:
    """Every restaurant with a menu inside ``area``: its pin, which may lie
    outside it, and the menu the pin shows, by id."""
    rows = menu_store.located_in(engine, area, limit=MAX_PINS_PER_QUERY)
    # A place's other menus may lie outside the box: read them too, so the
    # pin is chosen from all of them, as Firestore's summary is.
    places = [
        row.platform_id for row in rows if row.platform_id.startswith(PLACE_KEY_PREFIX)
    ]
    extra = menu_store.with_platform_ids(engine, places)
    menus: dict[str, dict[tuple[str, str], MenuSummary]] = {}
    for row in [*rows, *extra]:
        rid = restaurant_id(row.source, row.platform_id)
        menus.setdefault(rid, {})[(row.source, row.platform_id)] = summary_of(row)
    found: dict[str, tuple[Pin, MenuSummary]] = {}
    for rid, summaries in menus.items():
        pin, summary = pin_of(rid, summaries.values()), chosen(summaries.values())
        if pin is not None and summary is not None:
            found[rid] = (pin, summary)
    return found


class SqlMenus:
    """:class:`app.store.base.MenuRepository` over ``stored_menus``."""

    def __init__(self, engine: EngineRef) -> None:
        self._engine = engine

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
        """``menu_store.upsert``."""
        return await run_in_threadpool(
            lambda: menu_store.upsert(
                self._engine(),
                source=source,
                platform_id=platform_id,
                mode=mode,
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
        )

    async def get(self, source: str, platform_id: str) -> StoredMenuRecord | None:
        row = await run_in_threadpool(
            menu_store.get, self._engine(), source, platform_id
        )
        return None if row is None else menu_store.record_of(row)

    async def restaurant(
        self, source: str, platform_id: str
    ) -> StoredMenuRecord | None:
        record = await self.get(source, platform_id)
        return record if record is not None and record.located else None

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
        shown = await run_in_threadpool(restaurants_in, self._engine(), area)
        pins = listed(
            [pin for pin, _ in shown.values()],
            area,
            min_score=min_score,
            verdict=verdict,
            sources=sources,
        )
        return [shown[pin.id][1] for pin in pins[offset : offset + limit]]

    async def set_fit(
        self,
        source: str,
        platform_id: str,
        *,
        menu: Mapping[str, Any],
        fit: dict[str, Any],
    ) -> frozenset[str]:
        """Sets ``fit_json`` on the row that has ``menu``'s dishes."""

        def _set() -> frozenset[str]:
            with Session(self._engine()) as session, session.begin():
                row = session.get(StoredMenu, (source, platform_id))
                if row is None or not same_dishes(row.menu_json, menu):
                    return frozenset()
                row.fit_json = facts_text(fit)
                rows = list(
                    session.scalars(menu_store.restaurant_rows(source, platform_id))
                )
                return _cells_of(rows)

        return await run_in_threadpool(_set)

    async def take_down(self, source: str, platform_id: str) -> TakenDown:
        """Deletes the restaurant's rows (a place's under every source)."""
        statement = menu_store.restaurant_rows(source, platform_id)

        def _delete() -> TakenDown:
            with Session(self._engine()) as session, session.begin():
                rows = list(session.scalars(statement))
                cells = _cells_of(rows)
                for row in rows:
                    session.delete(row)
                return TakenDown(menus=len(rows), cells=cells)

        return await run_in_threadpool(_delete)

    async def held(self, source: str, platform_id: str) -> int:
        """How many rows the restaurant has."""
        statement = menu_store.restaurant_rows(source, platform_id)

        def _count() -> int:
            with Session(self._engine()) as session:
                return len(session.scalars(statement).all())

        return await run_in_threadpool(_count)

    async def correct_place(
        self,
        source: str,
        platform_id: str,
        *,
        name: str | None = None,
        address: str | None = None,
        city: str | None = None,
    ) -> PlaceCorrected:
        """Sets the given fields on the restaurant's rows (a place's
        under every source)."""
        statement = menu_store.restaurant_rows(source, platform_id)
        fields = {
            key: value
            for key, value in (
                ("venue_name", name),
                ("address", address),
                ("city", city),
            )
            if value is not None
        }

        def _correct() -> PlaceCorrected:
            with Session(self._engine()) as session, session.begin():
                rows = list(session.scalars(statement))
                for row in rows:
                    for key, value in fields.items():
                        setattr(row, key, value)
                return PlaceCorrected(menus=len(rows), cells=_cells_of(rows))

        return await run_in_threadpool(_correct)


class SqlTiles:
    """:class:`app.store.base.MapTileRepository` computed from
    ``stored_menus`` on every read (the routes cache the answer)."""

    def __init__(self, engine: EngineRef) -> None:
        self._engine = engine

    async def _pins_in(self, cell: str) -> list[Pin]:
        """Every pin whose tile cell starts with ``cell``."""
        west, south, east, north = geohash.bounds(cell)
        area = Area(west=west, south=south, east=east, north=north)
        shown = await run_in_threadpool(restaurants_in, self._engine(), area)
        pins = [pin for pin, _ in shown.values() if tile_cell(pin).startswith(cell)]
        return sorted(pins, key=lambda pin: pin.id)

    async def tile(self, cell: str) -> list[Pin]:
        return await self._pins_in(cell)

    async def clusters(self, cell4: str) -> list[Cluster]:
        return clusters_of(await self._pins_in(cell4))

    async def every_pin(self) -> list[Pin]:
        world = Area(west=-180, south=-90, east=180, north=90)
        shown = await run_in_threadpool(restaurants_in, self._engine(), world)
        return sorted((pin for pin, _ in shown.values()), key=lambda pin: pin.id)


class SqlAnalysisCache:
    """:class:`app.store.base.AnalysisCacheRepository` over
    ``analysis_cache`` (``app.services.analysis_cache``'s functions)."""

    def __init__(self, engine: EngineRef) -> None:
        self._engine = engine

    async def read(
        self, key: str, ttl_seconds: int, now: datetime
    ) -> MenuAnalysed | None:
        return await run_in_threadpool(
            analysis_cache.read_cached, self._engine(), key, ttl_seconds, now
        )

    async def write(self, key: str, analysis: MenuAnalysed, now: datetime) -> None:
        await run_in_threadpool(
            analysis_cache.write_cached, self._engine(), key, analysis, now
        )


def _naive(moment: datetime) -> datetime:
    return utc(moment).replace(tzinfo=None)


def _json_ready(value: Any) -> Any:
    """``value`` with every ``datetime`` as ISO 8601 text."""
    if isinstance(value, datetime):
        return utc(value).isoformat()
    if isinstance(value, Mapping):
        return {key: _json_ready(item) for key, item in value.items()}
    if isinstance(value, list | tuple):
        return [_json_ready(item) for item in value]
    return value


class SqlPredictions:
    """:class:`app.store.base.PredictionRepository` over ``predictions``,
    written on its own one-thread executor."""

    def __init__(self, engine: EngineRef) -> None:
        self._engine = engine
        self._executor: ThreadPoolExecutor | None = None

    def _writer(self) -> ThreadPoolExecutor:
        if self._executor is None:
            self._executor = ThreadPoolExecutor(
                max_workers=1, thread_name_prefix="prediction-log"
            )
        return self._executor

    async def add(self, document: Mapping[str, Any]) -> None:
        created_at = _naive(document["created_at"])
        expires_at = _naive(document["expires_at"])
        text = json.dumps(
            _json_ready(document), ensure_ascii=False, separators=(",", ":")
        )
        engine = self._engine()

        def _write() -> None:
            with Session(engine) as session, session.begin():
                session.add(
                    Prediction(
                        id=uuid.uuid4().hex,
                        created_at=created_at,
                        expires_at=expires_at,
                        document_json=text,
                    )
                )

        await asyncio.get_running_loop().run_in_executor(self._writer(), _write)

    async def read_all(self, *, page_size: int = 500) -> AsyncIterator[dict[str, Any]]:
        engine = self._engine()
        after: tuple[datetime, str] | None = None
        while True:
            statement = select(Prediction).order_by(
                Prediction.created_at, Prediction.id
            )
            if after is not None:
                statement = statement.where(
                    tuple_(Prediction.created_at, Prediction.id) > after
                )
            statement = statement.limit(page_size)

            def _page(query: Any = statement) -> list[Prediction]:
                with Session(engine) as session:
                    return list(session.scalars(query))

            rows = await run_in_threadpool(_page)
            for row in rows:
                document: dict[str, Any] = json.loads(row.document_json)
                document["created_at"] = utc(row.created_at)
                document["expires_at"] = utc(row.expires_at)
                yield document
            if len(rows) < page_size:
                return
            after = (rows[-1].created_at, rows[-1].id)

    def close(self) -> None:
        """Stop the writer's thread; a write still waiting is dropped."""
        if self._executor is not None:
            self._executor.shutdown(wait=False, cancel_futures=True)
            self._executor = None


class SqlFactsCache:
    """:class:`app.store.base.FactsCacheRepository` over ``facts_cache``."""

    def __init__(self, engine: EngineRef) -> None:
        self._engine = engine

    async def read(
        self, key: str, ttl_seconds: int, now: datetime
    ) -> dict[str, Any] | None:
        engine = self._engine()

        def _read() -> dict[str, Any] | None:
            with Session(engine) as session:
                row = session.get(FactsCache, key)
                if row is None:
                    return None
                if utc(now) - utc(row.created_at) > timedelta(seconds=ttl_seconds):
                    return None
                return facts_payload(row.facts_json)

        return await run_in_threadpool(_read)

    async def write(self, key: str, payload: Mapping[str, Any], now: datetime) -> None:
        row = FactsCache(
            key=key, facts_json=facts_text(payload), created_at=_naive(now)
        )
        engine = self._engine()

        def _write() -> None:
            with Session(engine) as session, session.begin():
                session.merge(row)

        await run_in_threadpool(_write)


class SqlSpend:
    """:class:`app.store.base.SpendRepository` over ``model_spend`` (module
    docstring)."""

    MAX_TRIES: Final = 100
    """How often a change that lost the race is tried again."""

    def __init__(self, engine: EngineRef) -> None:
        self._engine = engine
        # An in-memory SQLite is one connection for every thread, and two
        # transactions on one connection are one.
        self._lock = threading.Lock()

    async def reserve(
        self, month: str, amount: int, *, limit: int, kept: int = 0
    ) -> SpendReserved:
        def step(before: MonthSpend) -> tuple[MonthSpend, SpendReserved]:
            result = spend_reserved(before, amount, limit, kept)
            return result.spend, result

        return await run_in_threadpool(self._change, month, step)

    async def settle(self, month: str, *, reserved: int, billed: int) -> MonthSpend:
        def step(before: MonthSpend) -> tuple[MonthSpend, MonthSpend]:
            after = spend_settled(before, reserved, billed)
            return after, after

        return await run_in_threadpool(self._change, month, step)

    async def read(self, month: str) -> MonthSpend:
        def _read() -> MonthSpend:
            with self._lock, Session(self._engine()) as session:
                return self._row(session, month)[0]

        return await run_in_threadpool(_read)

    @staticmethod
    def _row(session: Session, month: str) -> tuple[MonthSpend, int | None]:
        """The month, and its row's version; None when it has no row."""
        row = session.get(ModelSpend, month)
        if row is None:
            return MonthSpend(month=month), None
        spend = MonthSpend(
            month=month,
            billed=row.billed,
            reserved=row.reserved,
            requests=row.requests,
            warned_limit=row.warned_limit,
        )
        return spend, row.version

    def _change[T](
        self, month: str, step: Callable[[MonthSpend], tuple[MonthSpend, T]]
    ) -> T:
        """Applies ``step`` to the month as read, and writes it only if
        nobody else wrote in between."""
        for _ in range(self.MAX_TRIES):
            with self._lock, Session(self._engine()) as session:
                before, version = self._row(session, month)
                after, result = step(before)
                if after == before or self._written(session, after, version):
                    return result
        raise RuntimeError("model_spend is too contended")

    @staticmethod
    def _written(session: Session, after: MonthSpend, version: int | None) -> bool:
        fields = {
            "billed": after.billed,
            "reserved": after.reserved,
            "requests": after.requests,
            "warned_limit": after.warned_limit,
            "version": (version or 0) + 1,
        }
        if version is None:
            session.add(ModelSpend(month=after.month, **fields))
            try:
                session.commit()
            except IntegrityError:
                return False
            return True
        changed = session.execute(
            update(ModelSpend)
            .where(ModelSpend.month == after.month, ModelSpend.version == version)
            .values(**fields)
            .execution_options(synchronize_session=False)
        )
        session.commit()
        return cast(CursorResult[Any], changed).rowcount == 1


class SqlStore:
    """Every repository over one SQLAlchemy engine (``DATABASE_URL``).

    Building it opens nothing: :meth:`open` builds the engine and prepares
    the tables, :meth:`aclose` disposes of it, as the lifespan did.
    """

    def __init__(self, settings: Settings) -> None:
        self._settings = settings
        self._engine: Engine | None = None
        self._menus = SqlMenus(lambda: self.engine)
        self._tiles = SqlTiles(lambda: self.engine)
        self._analysis_cache = SqlAnalysisCache(lambda: self.engine)
        self._predictions = SqlPredictions(lambda: self.engine)
        self._facts_cache = SqlFactsCache(lambda: self.engine)
        self._spend = SqlSpend(lambda: self.engine)

    @property
    def engine(self) -> Engine:
        """The engine; only between :meth:`open` and :meth:`aclose`."""
        if self._engine is None:
            raise RuntimeError("the SQL store is not open")
        return self._engine

    @property
    def menus(self) -> SqlMenus:
        return self._menus

    @property
    def tiles(self) -> SqlTiles:
        return self._tiles

    @property
    def analysis_cache(self) -> SqlAnalysisCache:
        return self._analysis_cache

    @property
    def predictions(self) -> SqlPredictions:
        return self._predictions

    @property
    def facts_cache(self) -> SqlFactsCache:
        return self._facts_cache

    @property
    def spend(self) -> SqlSpend:
        return self._spend

    async def open(self) -> None:
        """Build the engine and prepare the tables (once per lifespan)."""
        engine = build_engine(self._settings)
        Base.metadata.create_all(engine)
        # Columns a model gained after an older server made its table (#652).
        add_missing_columns(engine, Base.metadata)
        # Tables an older server created and nothing reads now.
        cache_purge.drop_retired_tables(engine)
        # Platform menus an older server stored (D39, #603).
        menu_store.delete_platform_rows(engine)
        # The stored menus' food-only counts, for rows written before #652
        # or under older keto code.
        menu_store.refresh_counts(engine)
        self._engine = engine

    async def open_read_only(self) -> None:
        """Build the engine and nothing else: no table is created, altered
        or purged (``tools/prediction_stats.py`` reads with it)."""
        self._engine = build_engine(self._settings)

    async def purge_expired(self, now: datetime) -> int:
        """Expired cache rows and predictions (``cache_purge``)."""
        return await run_in_threadpool(cache_purge.purge_expired, self.engine, now)

    async def aclose(self) -> None:
        self._predictions.close()
        if self._engine is not None:
            self._engine.dispose()
            self._engine = None
