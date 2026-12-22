"""Backend cache hygiene (#272): bounded in-memory maps, expired rows
deleted, retired tables and stored Wolt and 10bis menus dropped at startup
(D39), robots rules matched on normalised escapes. No network."""

from collections.abc import Iterator
from datetime import UTC, datetime, timedelta
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import Engine, func, inspect, select, text
from sqlalchemy.orm import Session

from app.config import Settings
from app.db import build_engine
from app.main import create_app
from app.models import AnalysisCache, Base, FactsCache, StoredMenu
from app.services import rate_limit, website_fetch
from app.services.cache_purge import (
    RETIRED_TABLES,
    drop_retired_tables,
    purge_expired,
)
from app.services.menu_store import delete_platform_rows
from app.services.rate_limit import RateLimiter
from app.services.website import RobotsRules, normalise_escapes, parse_robots

_NOW = datetime(2026, 11, 13, 12, 0, 0)


class FakeClock:
    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


# --- the rate limiter's map -------------------------------------------------------


def test_a_refused_id_with_no_hit_is_never_stored() -> None:
    limiter = RateLimiter(per_minute=0, per_day=10, clock=FakeClock())

    assert limiter.allow("a" * 32) is False
    assert len(limiter) == 0


def test_ids_idle_for_a_day_are_swept(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(rate_limit, "SWEEP_EVERY", 4)
    clock = FakeClock()
    limiter = RateLimiter(per_minute=10, per_day=100, clock=clock)
    for name in "abc":
        limiter.allow(name * 32)
    assert len(limiter) == 3

    clock.now += 86400
    limiter.allow("d" * 32)  # the fourth check sweeps

    assert len(limiter) == 1


def test_the_map_never_holds_more_than_max_ids() -> None:
    limiter = RateLimiter(per_minute=10, per_day=100, clock=FakeClock(), max_ids=3)
    for index in range(10):
        assert limiter.allow(f"{index:032x}") is True

    assert len(limiter) == 3


def test_a_limited_id_stays_limited_while_others_come_and_go() -> None:
    limiter = RateLimiter(per_minute=1, per_day=100, clock=FakeClock(), max_ids=3)
    assert limiter.allow("a" * 32) is True
    limiter.allow("b" * 32)
    # "a" asked again: it moves to the most recent end and is not evicted.
    assert limiter.allow("a" * 32) is False
    limiter.allow("c" * 32)

    assert limiter.allow("a" * 32) is False


# --- the robots cache -------------------------------------------------------------


def test_the_robots_cache_is_bounded(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(website_fetch, "ROBOTS_CACHE_MAX_HOSTS", 3)
    cache: dict[str, tuple[float, RobotsRules]] = {}
    for index in range(5):
        website_fetch._remember(
            cache, f"https://h{index}", (float(index), RobotsRules()), 10.0, 3600
        )

    assert list(cache) == ["https://h2", "https://h3", "https://h4"]


def test_expired_robots_entries_go_before_fresh_ones(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(website_fetch, "ROBOTS_CACHE_MAX_HOSTS", 3)
    cache: dict[str, tuple[float, RobotsRules]] = {
        "https://fresh": (5000.0, RobotsRules()),
        "https://old-1": (0.0, RobotsRules()),
        "https://old-2": (0.0, RobotsRules()),
    }

    website_fetch._remember(cache, "https://new", (5000.0, RobotsRules()), 5000.0, 3600)

    assert list(cache) == ["https://fresh", "https://new"]


# --- robots percent-escapes ---------------------------------------------------------


@pytest.mark.parametrize("path", ["/%6denu", "/%6Denu/today", "/men%75"])
def test_an_escaped_path_does_not_slip_past_a_disallow(path: str) -> None:
    rules = parse_robots("User-agent: *\nDisallow: /menu\n")

    assert rules.allows(path) is False


def test_an_escaped_rule_matches_the_plain_path() -> None:
    rules = parse_robots("User-agent: *\nDisallow: /%6Denu\n")

    assert rules.allows("/menu") is False
    assert rules.allows("/about") is True


def test_reserved_escapes_stay_escaped_and_compare_case_insensitively() -> None:
    rules = parse_robots("User-agent: *\nDisallow: /a%2fb\n")

    assert rules.allows("/a%2Fb") is False
    assert rules.allows("/a/b") is True
    assert normalise_escapes("/a%2fb") == "/a%2Fb"


def test_non_ascii_rules_match_their_utf8_escapes() -> None:
    rules = parse_robots("User-agent: *\nDisallow: /תפריט\n")

    assert rules.allows("/%D7%AA%D7%A4%D7%A8%D7%99%D7%98") is False
    assert normalise_escapes("/\ud800") == "/%ED%A0%80"


# --- expired rows -------------------------------------------------------------------


@pytest.fixture
def engine() -> Iterator[Engine]:
    built = build_engine(Settings(DATABASE_URL="sqlite:///:memory:"))
    Base.metadata.create_all(built)
    yield built
    built.dispose()


def _count(engine: Engine, model: type[Base]) -> int:
    with Session(engine) as session:
        return int(session.scalar(select(func.count()).select_from(model)) or 0)


def test_expired_rows_are_deleted_and_fresh_ones_kept(engine: Engine) -> None:
    settings = Settings(DATABASE_URL="sqlite:///:memory:")
    old = _NOW - timedelta(days=30)
    with Session(engine) as session, session.begin():
        for stamp, suffix in ((old, "old"), (_NOW, "new")):
            session.add(
                AnalysisCache(
                    key=f"analysis-{suffix}", analysis_json="{}", created_at=stamp
                )
            )

    removed = purge_expired(engine, settings, _NOW.replace(tzinfo=UTC))

    assert removed == 1
    assert _count(engine, AnalysisCache) == 1


def test_a_menus_facts_are_kept_for_ninety_days(engine: Engine) -> None:
    settings = Settings(DATABASE_URL="sqlite:///:memory:")
    with Session(engine) as session, session.begin():
        for days in (89, 91):
            stamp = _NOW - timedelta(days=days)
            session.add(FactsCache(key=f"{days}", facts_json="{}", created_at=stamp))

    assert purge_expired(engine, settings, _NOW.replace(tzinfo=UTC)) == 1
    assert _count(engine, FactsCache) == 1


# --- Gemini's completion cache is dropped (#557) -----------------------------------

_CHAT_CACHE = (
    "CREATE TABLE chat_cache (key VARCHAR(64) PRIMARY KEY, content TEXT, "
    "model VARCHAR(128), created_at DATETIME)"
)
"""``chat_cache`` as a server before #557 created it."""


def _tables(engine: Engine) -> set[str]:
    return set(inspect(engine).get_table_names())


def test_the_retired_chat_cache_is_dropped_and_nothing_else(engine: Engine) -> None:
    with engine.begin() as connection:
        connection.execute(text(_CHAT_CACHE))
        connection.execute(
            text("INSERT INTO chat_cache VALUES ('k', '{}', 'm', '2026-01-01')")
        )
    before = _tables(engine)
    assert "chat_cache" in before

    drop_retired_tables(engine)
    drop_retired_tables(engine)  # a second start finds nothing to drop

    assert _tables(engine) == before - {"chat_cache"}


def test_startup_drops_the_retired_chat_cache(tmp_path: Path) -> None:
    url = f"sqlite:///{(tmp_path / 'ketoclub.db').as_posix()}"
    old = build_engine(Settings(DATABASE_URL=url))
    with old.begin() as connection:
        connection.execute(text(_CHAT_CACHE))
    old.dispose()

    with TestClient(create_app(settings=Settings(DATABASE_URL=url))) as client:
        assert client.get("/v1/health").status_code == 200
        engine = client.app.state.engine  # type: ignore[attr-defined]
        tables = _tables(engine)

    assert "chat_cache" not in tables
    assert {"analysis_cache", "stored_menus"} <= tables


# --- the raw Wolt and 10bis menu cache is dropped (D39) ----------------------------

_MENU_CACHE = (
    "CREATE TABLE menu_cache (source VARCHAR, slug VARCHAR, status_code INTEGER, "
    "content_type VARCHAR, body TEXT, fetched_at DATETIME, "
    "PRIMARY KEY (source, slug))"
)
"""``menu_cache`` as a server before D39 created it: raw Wolt and 10bis
replies kept by the removed proxy, discovery and venue routes."""


def test_menu_cache_is_a_retired_table() -> None:
    assert "menu_cache" in RETIRED_TABLES


def test_startup_drops_the_raw_platform_menu_cache(tmp_path: Path) -> None:
    url = f"sqlite:///{(tmp_path / 'ketoclub.db').as_posix()}"
    old = build_engine(Settings(DATABASE_URL=url))
    with old.begin() as connection:
        connection.execute(text(_MENU_CACHE))
        connection.execute(
            text(
                "INSERT INTO menu_cache VALUES "
                "('wolt', 'x', 200, 'application/json', '{}', '2026-01-01')"
            )
        )
    old.dispose()

    with TestClient(create_app(settings=Settings(DATABASE_URL=url))) as client:
        assert client.get("/v1/health").status_code == 200
        tables = _tables(client.app.state.engine)  # type: ignore[attr-defined]

    assert "menu_cache" not in tables


# --- stored platform menus are deleted (D39, #603) ---------------------------------


def _stored(source: str, platform_id: str) -> StoredMenu:
    return StoredMenu(
        source=source,
        platform_id=platform_id,
        venue_name=None,
        city=None,
        menu_json="{}",
        analysis_json=None,
        dish_count=0,
        score=None,
        first_seen_at=_NOW,
        last_seen_at=_NOW,
        submission_count=1,
    )


def test_stored_platform_menus_are_deleted_and_nothing_else(
    engine: Engine,
) -> None:
    with Session(engine) as session, session.begin():
        for source, platform_id in (
            ("wolt", "inventa"),
            ("tenbis", "4242"),
            ("tabit", "site-1"),
            ("ontopo", "15171493"),
            ("scan", "scan/abc"),
            ("website", "https://example.com/menu"),
        ):
            session.add(_stored(source, platform_id))

    assert delete_platform_rows(engine) == 4
    assert delete_platform_rows(engine) == 0  # a second start finds none

    with Session(engine) as session:
        left = set(session.scalars(select(StoredMenu.source)))
    assert left == {"scan", "website"}


def test_startup_deletes_stored_platform_menus(tmp_path: Path) -> None:
    url = f"sqlite:///{(tmp_path / 'ketoclub.db').as_posix()}"
    old = build_engine(Settings(DATABASE_URL=url))
    Base.metadata.create_all(old)
    with Session(old) as session, session.begin():
        session.add(_stored("wolt", "inventa"))
        session.add(_stored("scan", "scan/abc"))
    old.dispose()

    with TestClient(create_app(settings=Settings(DATABASE_URL=url))) as client:
        assert client.get("/v1/health").status_code == 200
        engine = client.app.state.engine  # type: ignore[attr-defined]
        with Session(engine) as session:
            left = set(session.scalars(select(StoredMenu.source)))

    assert left == {"scan"}
