"""SQLAlchemy ORM models.

``stored_menus`` (#310) and ``analysis_cache`` (#333) are the tables so
far; ``app.services.cache_purge`` drops a table an older server created and
nothing reads now (``menu_cache``, the raw Wolt and 10bis replies the removed
proxy routes kept, D39). Future issues declare more
tables here against ``app.db.Base`` — ``venues`` and
``ratings``/``dish_feedback`` (#105, #106), ``submissions`` (#107) — so one
``Base.metadata.create_all`` call in the lifespan creates every table.

No table holds an install id (D12, #164): the id keys the in-memory rate
limiter and nothing else. ``stored_menus`` in particular is keyed by venue.
"""

from datetime import datetime

from sqlalchemy import BigInteger, DateTime, Float, Index, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base

__all__ = [
    "AnalysisCache",
    "Base",
    "FactsCache",
    "ModelSpend",
    "Prediction",
    "StoredMenu",
]


class StoredMenu(Base):
    """One opened menu in the anonymous shared store (#310).

    Keyed by ``(source, platform_id)`` — where a menu came from
    (``"scan"``, ``"website"``; never ``"wolt"`` or ``"tenbis"``, D39, nor
    ``"tabit"`` or ``"ontopo"``, #603) and its own id there — so a row
    describes a venue's menu, never who opened it. There is deliberately no
    install-id column: the id that ``POST /v1/menus`` requires keys the rate limiter
    only (D12, #164), and it never reaches this table or a log line beside
    its content.

    ``menu_json`` is the client's normalised menu as JSON text, replaced on
    every upload. ``analysis_json`` is the client's analysis, replaced only
    when an upload carries one; ``venue_name`` and ``city`` likewise keep
    their last non-null value. ``dish_count`` is counted from the menu's
    ``categories[*].dishes``; ``score`` is copied from a top-level numeric
    ``score`` in the analysis and is otherwise null; the backend computes
    no verdicts, and its own food-only score is ``food_score`` below.
    ``first_seen_at`` / ``last_seen_at`` are
    naive UTC timestamps and
    ``submission_count`` counts uploads, not distinct installs.

    **The map's columns (#652).** ``latitude``, ``longitude``, ``address``
    and ``place_id`` name the restaurant's place. The server learns none of
    them on its own (D39: it reads nothing from Wolt or 10bis): only an
    upload carries them, and like ``venue_name`` a null never erases a stored
    value. A row with no coordinates is never served by ``/v1/restaurants``.
    ``food_green``, ``food_yellow``, ``food_hidden_carb_yellow``,
    ``food_red`` and ``food_score`` are the served analysis reduced through
    ``app.keto.score.VerdictCounts.of`` (food only, D21), so the area query
    can filter and order in SQL. They are derived, never sent by a client,
    and recomputed whenever ``counts_version`` differs from the current
    keto code's (``app.services.menu_store.COUNTS_VERSION``), so a change of
    vocabulary reaches every row at the next start. A dish's kind is still
    computed, never stored.
    """

    __tablename__ = "stored_menus"
    __table_args__ = (Index("ix_stored_menus_location", "latitude", "longitude"),)

    source: Mapped[str] = mapped_column(String(16), primary_key=True)
    platform_id: Mapped[str] = mapped_column(String(512), primary_key=True)
    venue_name: Mapped[str | None] = mapped_column(String(200), nullable=True)
    city: Mapped[str | None] = mapped_column(String(200), nullable=True)
    menu_json: Mapped[str] = mapped_column(Text, nullable=False)
    analysis_json: Mapped[str | None] = mapped_column(Text, nullable=True)
    dish_count: Mapped[int] = mapped_column(Integer, nullable=False)
    score: Mapped[float | None] = mapped_column(Float, nullable=True)
    first_seen_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    last_seen_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    submission_count: Mapped[int] = mapped_column(Integer, nullable=False)
    # --- #652: the restaurant's place, from the upload only -------------------
    latitude: Mapped[float | None] = mapped_column(Float, nullable=True)
    longitude: Mapped[float | None] = mapped_column(Float, nullable=True)
    address: Mapped[str | None] = mapped_column(String(300), nullable=True)
    place_id: Mapped[str | None] = mapped_column(String(200), nullable=True)
    # --- #652: food-only counts and score, derived on the server --------------
    food_green: Mapped[int | None] = mapped_column(Integer, nullable=True)
    food_yellow: Mapped[int | None] = mapped_column(Integer, nullable=True)
    food_hidden_carb_yellow: Mapped[int | None] = mapped_column(Integer, nullable=True)
    food_red: Mapped[int | None] = mapped_column(Integer, nullable=True)
    food_score: Mapped[float | None] = mapped_column(Float, nullable=True)
    counts_version: Mapped[str | None] = mapped_column(String(16), nullable=True)
    # --- D47: what the upload said the menu came from, for the map's pin ------
    # ("paste", "pdf"; "seed" only from KetoClub's own script, never an
    # upload). Null: the pin shows ``source``. Like the name, a null never
    # erases a stored value.
    origin: Mapped[str | None] = mapped_column(String(16), nullable=True)
    # --- D64: which preferences its dishes suit (app.facts.fit), as JSON ------
    # Made by the server from facts it read; null until then, and again when
    # an upload brings other dishes.
    fit_json: Mapped[str | None] = mapped_column(Text, nullable=True)


class AnalysisCache(Base):
    """A complete Keton analysis of one menu, keyed by request hash (D25,
    #333, #527).

    ``key`` is ``analysis_cache.cache_key``'s sha256 hex digest over the
    menu's dish text, the model (``keton-<version>+<copy fingerprint>``),
    the analysis schema version and, for a key that holds them, the options
    (Keton's holds none, #552): every caller of the same menu shares one
    inference. Only an analysis that counts (``counts_as_analysis``) is ever
    written here, never a rules fallback; a row that no longer validates as
    a ``MenuAnalysed`` is a miss and ages out. ``analysis_json`` is the Dart
    ``MenuAnalysed`` JSON, options snapshot included: dish ids, verdicts and
    their text, never an install id. ``created_at`` is a naive UTC timestamp: a
    row older than
    ``Settings.ANALYSIS_CACHE_TTL_SECONDS`` is a miss and is replaced.
    """

    __tablename__ = "analysis_cache"

    key: Mapped[str] = mapped_column(String(64), primary_key=True)
    analysis_json: Mapped[str] = mapped_column(Text, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)


class Prediction(Base):
    """One Keton analysis in the prediction log (#535, D47): every dish of
    one fresh answer in one row, as ``app.services.prediction_log``
    builds it.

    The SQL store's copy of Firestore's ``predictions`` collection, for
    local development and the tests. ``document_json`` is the document as
    JSON text, its two times written as ISO 8601; ``created_at`` and
    ``expires_at`` are naive UTC columns, so the periodic purge
    (``app.services.cache_purge``) deletes a row once ``expires_at`` has
    passed, as Firestore's TTL policy does. ``id`` is a random hex id, like
    Firestore's automatic one. Nothing here names who asked (D24).
    """

    __tablename__ = "predictions"
    __table_args__ = (Index("ix_predictions_created_at", "created_at", "id"),)

    id: Mapped[str] = mapped_column(String(32), primary_key=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    document_json: Mapped[str] = mapped_column(Text, nullable=False)


class FactsCache(Base):
    """One menu's dish facts as a paid model read them (D64), keyed by
    ``app.services.facts.facts_key``'s sha256 hex digest over the dishes'
    text, the record's schema version, the model and the prompt.

    ``facts_json`` holds fact records by dish id and the ids the model gave
    up on: no install id, address, venue or menu name. ``created_at`` is naive
    UTC; a row older than ``Settings.FACTS_CACHE_TTL_SECONDS`` is a miss
    and is purged.
    """

    __tablename__ = "facts_cache"

    key: Mapped[str] = mapped_column(String(64), primary_key=True)
    facts_json: Mapped[str] = mapped_column(Text, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)


class ModelSpend(Base):
    """What the paid model cost in one UTC calendar month (D64), in whole
    millionths of a dollar: ``app.store.base.MonthSpend``'s fields.

    One row a month, kept for good: money and counts, nothing about who
    asked. ``version`` goes up with every change, so two writers can never
    both build on the same reading (``app.store.sql.SqlSpend``).
    """

    __tablename__ = "model_spend"

    month: Mapped[str] = mapped_column(String(7), primary_key=True)
    billed: Mapped[int] = mapped_column(BigInteger, nullable=False)
    reserved: Mapped[int] = mapped_column(BigInteger, nullable=False)
    requests: Mapped[int] = mapped_column(BigInteger, nullable=False)
    warned_limit: Mapped[int] = mapped_column(BigInteger, nullable=False)
    version: Mapped[int] = mapped_column(BigInteger, nullable=False)
