"""Delete expired cache rows, so the database does not grow forever (#272).

Every cache read treats a row past its TTL as a miss, and a write replaces
only its own key, so a key never asked for again stayed in
``analysis_cache`` for good.
``purge_expired`` deletes them: ``create_app``'s lifespan runs it at
startup and then every ``PURGE_INTERVAL_SECONDS``, through the SQL store
(``app.store.sql``; D47). It also deletes Keton's prediction log rows
whose ``expires_at`` has passed, as Firestore's TTL policy does there, and
the dish facts (``facts_cache``, D64) past ``FACTS_CACHE_TTL_SECONDS``.
``stored_menus`` (D24) is a store, not a cache, and is never purged here.

A table no code reads any more is dropped at startup by
``drop_retired_tables``.
"""

from datetime import UTC, datetime, timedelta
from typing import Final

from sqlalchemy import Engine, delete, text
from sqlalchemy.orm import Session

from app.config import Settings
from app.models import AnalysisCache, FactsCache, Prediction

PURGE_INTERVAL_SECONDS: Final = 3600.0

RETIRED_TABLES: Final[tuple[str, ...]] = ("chat_cache", "menu_cache")
"""Tables an older server created and nothing reads now: ``chat_cache``,
a completion cache of the removed ``/v1/chat`` route (#103, #557), and
``menu_cache``, the raw Wolt and 10bis menus and venue lists the removed
proxy, discovery and venue routes kept (D39)."""


def drop_retired_tables(engine: Engine) -> None:
    """Drop every table in :data:`RETIRED_TABLES` that exists.

    Each was a cache no code reads, so nothing is lost. Runs once, at
    startup; a database
    that never had the table is left as it is.
    """
    with engine.begin() as connection:
        for table in RETIRED_TABLES:
            connection.execute(text(f'DROP TABLE IF EXISTS "{table}"'))


def purge_expired(engine: Engine, settings: Settings, now: datetime) -> int:
    """Delete every row older than its table's TTL, and every prediction
    past its ``expires_at``; return how many went.

    Timestamps are naive UTC.
    """
    moment = now.astimezone(UTC).replace(tzinfo=None) if now.tzinfo else now
    statement = delete(AnalysisCache).where(
        AnalysisCache.created_at
        < moment - timedelta(seconds=settings.ANALYSIS_CACHE_TTL_SECONDS)
    )
    expired = delete(Prediction).where(Prediction.expires_at < moment)
    facts = delete(FactsCache).where(
        FactsCache.created_at
        < moment - timedelta(seconds=settings.FACTS_CACHE_TTL_SECONDS)
    )
    with Session(engine) as session, session.begin():
        gone = [session.execute(each) for each in (statement, expired, facts)]
        return sum(int(getattr(result, "rowcount", 0) or 0) for result in gone)
