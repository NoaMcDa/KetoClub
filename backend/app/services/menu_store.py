"""The anonymous shared store of opened menus (#310).

One row per ``(source, platform_id)``: a venue's menu on one platform. An
upload inserts the row or refreshes it; nothing here ever sees who uploaded
it. The route requires an install id for rate limiting only and never passes
it in (D12, #164), so no signature below has a parameter that could carry
one.

**No Wolt, 10bis, Tabit or Ontopo menu is stored (architecture.md D39,
#603).** Those sources are not :data:`app.schemas.MenuStoreSource` values, so
an upload naming one is refused before it reaches here, and
:func:`delete_platform_rows` removes any row an older server stored, once at
startup.

The read/write shape is ``app.services.analysis_cache``'s: sync functions
over a session obtained from ``app.db.get_session``, called from the async
route through ``run_in_threadpool``. Timestamps are stored naive UTC, and
``now`` is always passed in so tests move time without sleeping.

**Behind the store interface (D47).** The SQL functions here are the SQL
store's (``app.store.sql``); routes and services reach them only through
``app.store.base.MenuRepository``. The pure helpers (``to_json``,
``served_analysis``, ``counts_version``...) serve both stores.

**The map (#652).** A row may carry its restaurant's place (coordinates,
address, place id), which only an upload supplies. Every write also reduces
the served analysis to food-only counts and a score through
:meth:`app.keto.score.VerdictCounts.of` (D21) and keeps them on the row, so
:func:`in_area` filters and orders in SQL; :func:`refresh_counts` redoes that
at startup for every row written under older keto code.
"""

import hashlib
import json
import math
from collections.abc import Callable, Sequence
from datetime import UTC, datetime
from functools import cache
from pathlib import Path
from typing import Any, Final

from pydantic import TypeAdapter, ValidationError
from sqlalchemy import Engine, Select, delete, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.db import get_session
from app.keto.models import AnalysisEngine, Menu, MenuAnalysed
from app.keto.score import VerdictCounts
from app.models import StoredMenu
from app.store.base import (
    PLACE_KEY_PREFIX,
    StoredMenuRecord,
    Upserted,
    facts_payload,
    facts_text,
    pin_cells,
    pin_of,
    restaurant_id,
    same_dishes,
    utc,
)
from app.store.base import Area as Area
from app.store.base import chosen as shown_menu
from app.store.uploads import Upload, UploadMode

_ENGINE: Final = TypeAdapter[Any](AnalysisEngine)


def _run_in_session[T](engine: Engine, fn: Callable[[Session], T]) -> T:
    """Run ``fn`` over one session obtained from ``get_session``.

    Duplicated from ``app.services.analysis_cache`` rather than shared: the
    services stay independent of one another.
    """
    generator = get_session(engine)
    session = next(generator)
    try:
        result = fn(session)
    except Exception:
        generator.close()
        raise
    try:
        next(generator)
    except StopIteration:
        pass
    return result


def _naive_utc(moment: datetime) -> datetime:
    """``moment`` as a naive UTC timestamp; a naive input is taken as UTC."""
    if moment.tzinfo is None:
        return moment
    return moment.astimezone(UTC).replace(tzinfo=None)


def to_json(value: dict[str, Any]) -> str:
    """``value`` as compact JSON text, or ``ValueError`` for NaN/Infinity.

    Python's parser accepts ``NaN`` in a request body, but no JSON reader
    the app uses does, so such a menu is refused rather than stored in a
    form a later ``GET`` could not answer.
    """
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def count_dishes(menu: dict[str, Any]) -> int:
    """The number of dishes across ``menu["categories"][*]["dishes"]``.

    Tolerant: a missing or mis-shaped ``categories`` list, a category that is
    not an object or a ``dishes`` that is not a list each count as zero
    rather than failing the upload.
    """
    categories = menu.get("categories")
    if not isinstance(categories, list):
        return 0
    total = 0
    for category in categories:
        if not isinstance(category, dict):
            continue
        dishes = category.get("dishes")
        if isinstance(dishes, list):
            total += len(dishes)
    return total


def score_of(analysis: dict[str, Any] | None) -> float | None:
    """A top-level finite numeric ``score`` in ``analysis``, else None.

    The backend computes no score of its own; it only keeps the one the
    client's analysis carries. ``True``/``False`` are not numbers here.
    """
    if analysis is None:
        return None
    score = analysis.get("score")
    if isinstance(score, bool) or not isinstance(score, int | float):
        return None
    try:
        as_float = float(score)
    except OverflowError:
        # An integer too large for a float (#270): no usable score.
        return None
    return as_float if math.isfinite(as_float) else None


_KETO_DIR: Final = Path(__file__).resolve().parent.parent / "keto"


@cache
def counts_version() -> str:
    """A fingerprint of the code the food-only counts are computed with.

    The SHA-256 of every source file and ``vocabulary.json`` in
    ``app/keto`` (sorted by name), cut to 16 hex characters. Any change
    there, the dish-kind vocabulary or the score weights included, gives a
    new version, so :func:`refresh_counts` recomputes every row at the next
    start. It over-triggers on a change that moves no count, which costs
    one pass over the table and nothing else.
    """
    digest = hashlib.sha256()
    for path in sorted(_KETO_DIR.glob("*")):
        if path.suffix in {".py", ".json"}:
            digest.update(path.name.encode())
            digest.update(path.read_bytes())
    return digest.hexdigest()[:16]


def food_counts(menu_json: str, analysis_json: str | None) -> VerdictCounts | None:
    """The food-only verdict counts of a stored row (D21), or None.

    The analysis is the one ``GET`` serves (:func:`served_analysis`), so a
    retired engine counts nothing. None when there is no such analysis, or
    when the menu or the analysis does not read as the Dart ``Menu`` /
    ``MenuAnalysed`` (an upload is stored as-is and need not); the counts
    are :meth:`VerdictCounts.of`'s, never a formula of this module's.
    """
    analysis = served_analysis(analysis_json)
    if analysis is None:
        return None
    try:
        menu = Menu.model_validate(from_json(menu_json))
        analysed = MenuAnalysed.model_validate(analysis)
    except ValidationError:
        return None
    return VerdictCounts.of(menu, analysed)


def _set_counts(row: StoredMenu) -> None:
    """Recompute ``row``'s food-only columns from its menu and analysis."""
    counts = food_counts(row.menu_json, row.analysis_json)
    row.food_green = None if counts is None else counts.green
    row.food_yellow = None if counts is None else counts.yellow
    row.food_hidden_carb_yellow = None if counts is None else counts.hidden_carb_yellow
    row.food_red = None if counts is None else counts.red
    row.food_score = None if counts is None else counts.score
    row.counts_version = counts_version()


def stored_counts(row: StoredMenu) -> VerdictCounts | None:
    """The food-only counts :func:`_set_counts` kept on ``row``, or None."""
    if (
        row.food_green is None
        or row.food_yellow is None
        or row.food_hidden_carb_yellow is None
        or row.food_red is None
    ):
        return None
    return VerdictCounts(
        green=row.food_green,
        yellow=row.food_yellow,
        hidden_carb_yellow=row.food_hidden_carb_yellow,
        red=row.food_red,
    )


def is_weaker_upload(
    *,
    dish_count: int,
    analysis_json: str | None,
    stored_dish_count: int,
    stored_analysis_json: str | None,
) -> bool:
    """Whether an upload of a menu with ``dish_count`` dishes and
    ``analysis_json`` is weaker than the stored row, and so must leave its
    menu and analysis alone, only counting as a sighting (#688).

    Weaker is a menu with no dishes where the row has some, or no analysis
    where the row has one ``GET`` serves (:func:`served_analysis`; a retired
    engine's (#557) counts as none). Both stores apply this one rule.
    """
    if dish_count == 0 < stored_dish_count:
        return True
    return analysis_json is None and served_analysis(stored_analysis_json) is not None


def _existing(session: Session, source: str, platform_id: str) -> StoredMenu | None:
    """The stored row for the key, if any. A seam for the insert-race test."""
    return session.get(StoredMenu, (source, platform_id))


def summary_fields(row: StoredMenu) -> dict[str, Any]:
    """A row's :class:`~app.store.base.MenuSummary` fields."""
    counts = stored_counts(row)
    return {
        "source": row.source,
        "platform_id": row.platform_id,
        "venue_name": row.venue_name,
        "city": row.city,
        "address": row.address,
        "place_id": row.place_id,
        "latitude": row.latitude,
        "longitude": row.longitude,
        "dish_count": row.dish_count,
        "score": row.score,
        "counts": counts,
        "food_score": None if counts is None else row.food_score,
        "first_seen_at": utc(row.first_seen_at),
        "last_seen_at": utc(row.last_seen_at),
        "submission_count": row.submission_count,
        "origin": row.origin,
        "fit": None if row.fit_json is None else facts_payload(row.fit_json),
    }


def record_of(row: StoredMenu) -> StoredMenuRecord:
    """A ``stored_menus`` row as a :class:`~app.store.base.StoredMenuRecord`."""
    return StoredMenuRecord(
        **summary_fields(row),
        menu_json=row.menu_json,
        analysis_json=row.analysis_json,
    )


def restaurant_rows(source: str, platform_id: str) -> Select[tuple[StoredMenu]]:
    """The rows of the restaurant ``(source, platform_id)`` is a menu of: a
    place's under every source, any other key's own row alone
    (``app.store.base.restaurant_id``)."""
    statement = select(StoredMenu).where(StoredMenu.platform_id == platform_id)
    if platform_id.startswith(PLACE_KEY_PREFIX):
        return statement
    return statement.where(StoredMenu.source == source)


def _cells(session: Session, source: str, platform_id: str) -> frozenset[str]:
    """The map cells of the restaurant's pin as its rows stand now."""
    rows = session.scalars(restaurant_rows(source, platform_id))
    rid = restaurant_id(source, platform_id)
    return pin_cells(pin_of(rid, [record_of(row) for row in rows]))


def _write_fields(row: StoredMenu, fields: dict[str, Any]) -> None:
    """Sets the menu fields ``app.store.uploads`` answered on ``row``."""
    for name, value in fields.items():
        if name == "fit":
            row.fit_json = None if value is None else facts_text(value)
        elif isinstance(value, datetime):
            setattr(row, name, _naive_utc(value))
        else:
            setattr(row, name, value)


def _merge(row: StoredMenu, upload: Upload) -> None:
    """The ``merge`` rules on an existing row (:func:`upsert`)."""
    # A weaker upload only counts as a sighting: replacing the menu alone
    # would empty the row or pair the new menu with an analysis of the
    # old one (#688).
    if not is_weaker_upload(
        dish_count=upload.dish_count,
        analysis_json=upload.analysis_json,
        stored_dish_count=row.dish_count,
        stored_analysis_json=row.analysis_json,
    ):
        if not same_dishes(row.menu_json, upload.menu):
            # It described the old dishes (D64).
            row.fit_json = None
        row.menu_json = upload.menu_json
        row.dish_count = upload.dish_count
        row.analysis_json = upload.analysis_json
        row.score = upload.score
    for name in ("venue_name", "city", "address", "place_id", "origin"):
        if getattr(upload, name) is not None:
            setattr(row, name, getattr(upload, name))
    if upload.located:
        row.latitude = upload.latitude
        row.longitude = upload.longitude
    row.last_seen_at = _naive_utc(upload.now)
    row.submission_count += 1


def _shown_and_old(
    session: Session, source: str, platform_id: str
) -> tuple[StoredMenuRecord | None, StoredMenuRecord | None]:
    """The menu the map shows of the restaurant, and this source's own."""
    records = [
        record_of(row) for row in session.scalars(restaurant_rows(source, platform_id))
    ]
    old = next((record for record in records if record.source == source), None)
    return shown_menu(records), old


def prepare_upload(
    *,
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
) -> Upload:
    """One upload as both stores read it. ``ValueError`` when ``menu`` or
    ``analysis`` holds NaN/Infinity. Coordinates count only as a pair."""
    located = latitude is not None and longitude is not None
    return Upload(
        menu=menu,
        menu_json=to_json(menu),
        analysis_json=None if analysis is None else to_json(analysis),
        dish_count=count_dishes(menu),
        score=score_of(analysis),
        now=utc(now),
        venue_name=venue_name,
        city=city,
        address=address,
        place_id=place_id,
        latitude=latitude if located else None,
        longitude=longitude if located else None,
        origin=origin,
    )


def upsert(
    engine: Engine,
    *,
    source: str,
    platform_id: str,
    mode: UploadMode = "merge",
    **given: Any,
) -> Upserted:
    """Insert or refresh the row for ``(source, platform_id)`` from what
    :func:`prepare_upload` takes (``given``).

    ``mode`` (``app.store.uploads``) says what the upload may do to a
    restaurant already on the map. ``guarded`` stores it when the restaurant
    shows no menu yet, as ``merge`` does, counts one that changes nothing
    as a sighting of the menu shown, and otherwise writes nothing
    (``refused``); ``replace`` makes it the menu shown. ``merge``:

    A new row starts with ``first_seen_at = last_seen_at = now`` and a count
    of 1. An existing row keeps ``first_seen_at``, moves ``last_seen_at`` to
    ``now`` and counts one more upload. The menu and its analysis are
    replaced together, so a stored analysis always describes the stored
    menu (#688): an upload with an analysis replaces ``menu_json``,
    ``dish_count``, ``analysis_json`` and ``score``; one without replaces the
    menu only while the row has no served analysis either
    (:func:`is_weaker_upload`), dropping a retired one (#557) with it; and a
    menu with no dishes never replaces one with some. ``venue_name`` and
    ``city`` are replaced whenever this upload carries them. The place (#652)
    is kept the same way: ``latitude`` and ``longitude`` are replaced
    together when this upload carries them, ``address`` and ``place_id`` each
    when it carries one, and ``origin`` (D47) likewise. In every mode the
    food-only counts are recomputed from the row as written.

    Two first uploads of one venue racing each other both see no row; the
    loser's insert fails the primary key and is retried once as an update.
    """
    upload = prepare_upload(**given)

    def _write(session: Session) -> Upserted:
        before = _cells(session, source, platform_id)
        shown: StoredMenuRecord | None = None
        old: StoredMenuRecord | None = None
        if mode != "merge":
            shown, old = _shown_and_old(session, source, platform_id)
        target = source
        if mode == "guarded" and shown is not None:
            if upload.changes(shown):
                return Upserted(
                    created=False,
                    submission_count=shown.submission_count,
                    refused=True,
                )
            target = shown.source
        row = _existing(session, target, platform_id)
        created = row is None
        if row is None:
            row = StoredMenu()
            fields = upload.replacing(source, platform_id, None, shown)
            _write_fields(row, fields)
            session.add(row)
        elif mode == "replace":
            _write_fields(row, upload.replacing(source, platform_id, old, shown))
        elif shown is not None:
            _write_fields(row, upload.sighted(shown))
        else:
            _merge(row, upload)
        _set_counts(row)
        session.flush()
        return Upserted(
            created=created,
            submission_count=row.submission_count,
            cells=before | _cells(session, source, platform_id),
        )

    try:
        return _run_in_session(engine, _write)
    except IntegrityError:
        return _run_in_session(engine, _write)


def get(engine: Engine, source: str, platform_id: str) -> StoredMenu | None:
    """The stored row for ``(source, platform_id)``, detached, or None.

    The row is expunged before the session commits, so its loaded
    attributes stay readable after the session is gone.
    """

    def _read(session: Session) -> StoredMenu | None:
        row = _existing(session, source, platform_id)
        if row is not None:
            session.expunge(row)
        return row

    return _run_in_session(engine, _read)


_REFRESH_BATCH: Final = 200


def refresh_counts(engine: Engine) -> int:
    """Recompute the food-only columns of every row whose
    ``counts_version`` is not :func:`counts_version`; return how many.

    Runs once, at startup: it fills the columns of rows stored before
    #652 added them, and of every row after a change to the keto code or
    vocabulary. Rows are read in batches of 200 keys.
    """
    current = counts_version()
    stale = or_(
        StoredMenu.counts_version.is_(None), StoredMenu.counts_version != current
    )
    with Session(engine) as session:
        keys = session.execute(
            select(StoredMenu.source, StoredMenu.platform_id).where(stale)
        ).all()
    for start in range(0, len(keys), _REFRESH_BATCH):
        with Session(engine) as session, session.begin():
            for source, platform_id in keys[start : start + _REFRESH_BATCH]:
                row = session.get(StoredMenu, (source, platform_id))
                if row is not None:
                    _set_counts(row)
    return len(keys)


def in_area(
    engine: Engine,
    area: Area,
    *,
    min_score: float | None,
    verdict: str | None,
    sources: Sequence[str],
    limit: int,
    offset: int,
) -> list[StoredMenu]:
    """Rows inside ``area``, detached, best ``food_score`` first.

    Only rows with both coordinates are ever answered. ``min_score`` keeps
    rows whose food score is at least it (so a row with no score is left
    out); ``verdict`` keeps rows with at least one food dish of that verdict
    (``orderAsIs``: green, ``modifiable``: yellow); ``sources``, when not
    empty, keeps those sources. Rows with no score come last, then newer
    first, then by key, so a page boundary is stable. At most ``limit``
    rows after skipping ``offset``.
    """
    statement = (
        select(StoredMenu)
        .where(
            StoredMenu.latitude.is_not(None),
            StoredMenu.longitude.is_not(None),
            StoredMenu.latitude.between(area.south, area.north),
            StoredMenu.longitude.between(area.west, area.east),
        )
        .order_by(
            StoredMenu.food_score.is_(None),
            StoredMenu.food_score.desc(),
            StoredMenu.last_seen_at.desc(),
            StoredMenu.source,
            StoredMenu.platform_id,
        )
        .limit(limit)
        .offset(offset)
    )
    if min_score is not None:
        statement = statement.where(StoredMenu.food_score >= min_score)
    if verdict == "orderAsIs":
        statement = statement.where(StoredMenu.food_green > 0)
    elif verdict == "modifiable":
        statement = statement.where(StoredMenu.food_yellow > 0)
    if sources:
        statement = statement.where(StoredMenu.source.in_(sources))

    def _read(session: Session) -> list[StoredMenu]:
        rows = list(session.scalars(statement))
        for row in rows:
            session.expunge(row)
        return rows

    return _run_in_session(engine, _read)


def located_in(engine: Engine, area: Area, *, limit: int) -> list[StoredMenu]:
    """Rows with coordinates inside ``area`` (edges included), detached, at
    most ``limit``, in key order: what a map tile or cluster cell is built
    from (D47). No filter, no score order: the tile holds every pin."""
    statement = (
        select(StoredMenu)
        .where(
            StoredMenu.latitude.is_not(None),
            StoredMenu.longitude.is_not(None),
            StoredMenu.latitude.between(area.south, area.north),
            StoredMenu.longitude.between(area.west, area.east),
        )
        .order_by(StoredMenu.source, StoredMenu.platform_id)
        .limit(limit)
    )

    def _read(session: Session) -> list[StoredMenu]:
        rows = list(session.scalars(statement))
        for row in rows:
            session.expunge(row)
        return rows

    return _run_in_session(engine, _read)


def with_platform_ids(engine: Engine, platform_ids: Sequence[str]) -> list[StoredMenu]:
    """Every row whose ``platform_id`` is one of ``platform_ids``, under any
    source, detached: the other menus of the places a tile holds (D47)."""
    if not platform_ids:
        return []
    statement = select(StoredMenu).where(
        StoredMenu.platform_id.in_(sorted(set(platform_ids)))
    )

    def _read(session: Session) -> list[StoredMenu]:
        rows = list(session.scalars(statement))
        for row in rows:
            session.expunge(row)
        return rows

    return _run_in_session(engine, _read)


def from_json(text: str) -> dict[str, Any]:
    """A stored ``menu_json``/``analysis_json`` back as an object.

    Only ever called on text ``to_json`` wrote, so it is an object; anything
    else (a hand-edited row) reads as an empty one rather than a 500.
    """
    value = json.loads(text)
    return value if isinstance(value, dict) else {}


def served_analysis(text: str | None) -> dict[str, Any] | None:
    """A stored ``analysis_json`` as ``GET /v1/menus/...`` serves it.

    None when there is none, and None when it names an ``engine`` this
    server no longer has (#557): a ``kind`` that is neither ``rules`` nor
    ``model``, or one whose fields do not validate. An analysis with no
    ``engine`` key is served as stored: the upload never required one.
    """
    if text is None:
        return None
    analysis = from_json(text)
    if "engine" in analysis:
        try:
            _ENGINE.validate_python(analysis["engine"])
        except ValidationError:
            return None
    return analysis


RETIRED_SOURCES: Final[tuple[str, ...]] = ("wolt", "tenbis", "tabit", "ontopo")
"""Sources the store no longer keeps (architecture.md D39, #603): Wolt's,
10bis's, Tabit's and Ontopo's terms forbid copying and storing their
content."""


def delete_platform_rows(engine: Engine) -> int:
    """Delete every stored menu whose source is in :data:`RETIRED_SOURCES`.

    Runs once, at startup, so a database an older server filled with Wolt,
    10bis, Tabit or Ontopo menus keeps none of them. Returns how many rows
    went.
    """
    with Session(engine) as session, session.begin():
        result = session.execute(
            delete(StoredMenu).where(StoredMenu.source.in_(RETIRED_SOURCES))
        )
        return int(getattr(result, "rowcount", 0) or 0)
