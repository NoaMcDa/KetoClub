"""The dish confirmations' counts and marks (#656): one contract over both
stores (D47), and what each keeps."""

from collections.abc import AsyncIterator
from dataclasses import dataclass
from datetime import UTC, datetime

import pytest
from sqlalchemy import create_engine, inspect, select
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.confirmations import repository as confirmations
from app.confirmations.repository import (
    MAX_DISH_COUNTS,
    NO_CONFIRMATIONS,
    ConfirmationMarkRow,
    ConfirmationRepository,
    ConfirmationsFullError,
    DishCount,
    DocumentConfirmationRepository,
    RestaurantMissingError,
    SqlConfirmationRepository,
    confirmation_repository_for,
    marks_for,
)
from app.db import Base
from app.store.base import Store, restaurant_id
from app.store.documents import InMemoryDocuments
from app.store.firestore_store import FirestoreStore
from tests.store_support import (
    MIXED,
    STORE_KINDS,
    TEL_AVIV,
    menu,
    open_store,
    store_settings,
)

_NOW = datetime(2026, 12, 16, 12, 0, tzinfo=UTC)
_INSTALL_A = "a" * 32
_INSTALL_B = "b" * 32
_KEY = "place/osm:node/1"
_RID = restaurant_id("scan", _KEY)


@dataclass
class _Opened:
    store: Store
    confirmations: ConfirmationRepository


@pytest.fixture(params=STORE_KINDS)
async def opened(request: pytest.FixtureRequest) -> AsyncIterator[_Opened]:
    """A store holding one restaurant on the map, and its confirmations."""
    async with open_store(request.param) as store:
        await store.menus.upsert(
            source="scan",
            platform_id=_KEY,
            venue_name="Hamosad",
            city="Tel Aviv",
            menu=menu(),
            analysis=MIXED,
            now=_NOW,
            latitude=TEL_AVIV[0],
            longitude=TEL_AVIV[1],
            place_id="osm:node/1",
        )
        yield _Opened(store, confirmation_repository_for(store))


async def _confirm(
    repository: ConfirmationRepository,
    install_id: str,
    name: str = "סטייק אנטריקוט",
    *,
    category: str = "עיקריות",
    rid: str = _RID,
) -> confirmations.Confirmed:
    return await repository.confirm(
        rid=rid,
        category=category,
        name=name,
        marks=marks_for(install_id, rid, category, name),
    )


async def test_nothing_confirmed_reads_as_none(opened: _Opened) -> None:
    assert await opened.confirmations.counts(_RID) == NO_CONFIRMATIONS
    assert await opened.confirmations.counts("place_nowhere") == NO_CONFIRMATIONS


async def test_a_confirmation_counts_the_dish_and_the_restaurant(
    opened: _Opened,
) -> None:
    result = await _confirm(opened.confirmations, _INSTALL_A)

    assert (result.counted, result.dish_diners, result.restaurant_diners) == (
        True,
        1,
        1,
    )
    counts = await opened.confirmations.counts(_RID)
    assert counts.diners == 1
    assert counts.dishes == (DishCount("עיקריות", "סטייק אנטריקוט", 1),)


async def test_a_repeat_from_one_install_counts_once(opened: _Opened) -> None:
    await _confirm(opened.confirmations, _INSTALL_A)
    again = await _confirm(opened.confirmations, _INSTALL_A)

    assert (again.counted, again.dish_diners, again.restaurant_diners) == (
        False,
        1,
        1,
    )
    assert (await opened.confirmations.counts(_RID)).diners == 1


async def test_a_second_dish_raises_the_dish_but_not_the_diners(
    opened: _Opened,
) -> None:
    await _confirm(opened.confirmations, _INSTALL_A)
    second = await _confirm(opened.confirmations, _INSTALL_A, "שניצל עוף")

    assert (second.counted, second.dish_diners, second.restaurant_diners) == (
        True,
        1,
        1,
    )


async def test_two_installs_are_two_diners_most_confirmed_first(
    opened: _Opened,
) -> None:
    await _confirm(opened.confirmations, _INSTALL_A, "שניצל עוף")
    await _confirm(opened.confirmations, _INSTALL_A)
    result = await _confirm(opened.confirmations, _INSTALL_B)

    assert (result.dish_diners, result.restaurant_diners) == (2, 2)
    counts = await opened.confirmations.counts(_RID)
    assert counts.diners == 2
    assert counts.dishes == (
        DishCount("עיקריות", "סטייק אנטריקוט", 2),
        DishCount("עיקריות", "שניצל עוף", 1),
    )


async def test_the_same_name_under_another_heading_is_another_dish(
    opened: _Opened,
) -> None:
    await _confirm(opened.confirmations, _INSTALL_A)
    other = await _confirm(opened.confirmations, _INSTALL_A, category="ספיישלים")

    assert (other.counted, other.dish_diners) == (True, 1)
    assert len((await opened.confirmations.counts(_RID)).dishes) == 2


async def test_a_restaurant_counts_at_most_the_cap_of_dishes(
    opened: _Opened, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(confirmations, "MAX_DISH_COUNTS", 2)
    await _confirm(opened.confirmations, _INSTALL_A, "one")
    await _confirm(opened.confirmations, _INSTALL_A, "two")

    with pytest.raises(ConfirmationsFullError):
        await _confirm(opened.confirmations, _INSTALL_A, "three")
    # A dish already counted still counts a new diner.
    kept = await _confirm(opened.confirmations, _INSTALL_B, "two")
    assert (kept.counted, kept.dish_diners) == (True, 2)
    assert len((await opened.confirmations.counts(_RID)).dishes) == 2


async def test_a_new_menu_upload_keeps_the_counts(opened: _Opened) -> None:
    await _confirm(opened.confirmations, _INSTALL_A)
    await opened.store.menus.upsert(
        source="scan",
        platform_id=_KEY,
        venue_name="Hamosad",
        city="Tel Aviv",
        menu=menu(),
        analysis=MIXED,
        now=_NOW.replace(hour=13),
        latitude=TEL_AVIV[0],
        longitude=TEL_AVIV[1],
        place_id="osm:node/1",
    )

    assert (await opened.confirmations.counts(_RID)).diners == 1


async def test_the_counts_outlive_a_take_down(opened: _Opened) -> None:
    """#774: the marks do, so counts that went with the menu could never be
    made again by the diners they counted."""
    await _confirm(opened.confirmations, _INSTALL_A)

    taken = await opened.store.menus.take_down("scan", _KEY)
    assert taken.menus == 1
    assert await opened.store.menus.restaurant("scan", _KEY) is None
    # Off the map it is gone for every other write too.
    assert (await opened.store.menus.take_down("scan", _KEY)).menus == 0
    corrected = await opened.store.menus.correct_place("scan", _KEY, name="X")
    assert corrected.menus == 0

    back = await opened.store.menus.upsert(
        source="website",
        platform_id=_KEY,
        venue_name="Hamosad",
        city="Tel Aviv",
        menu=menu(),
        analysis=MIXED,
        now=_NOW.replace(hour=14),
        latitude=TEL_AVIV[0],
        longitude=TEL_AVIV[1],
        place_id="osm:node/1",
        mode="guarded",
    )

    assert (back.created, back.submission_count) == (True, 1)
    assert (await opened.confirmations.counts(_RID)).diners == 1
    again = await _confirm(opened.confirmations, _INSTALL_A)
    assert (again.counted, again.dish_diners, again.restaurant_diners) == (False, 1, 1)
    other = await _confirm(opened.confirmations, _INSTALL_B)
    assert (other.counted, other.dish_diners, other.restaurant_diners) == (True, 2, 2)


async def test_a_place_shares_its_counts_across_sources(opened: _Opened) -> None:
    await _confirm(opened.confirmations, _INSTALL_A)

    website_rid = restaurant_id("website", _KEY)
    assert website_rid == _RID
    assert (await opened.confirmations.counts(website_rid)).diners == 1


def test_marks_are_one_way_and_apart() -> None:
    first = marks_for(_INSTALL_A, _RID, "a", "b")

    assert _INSTALL_A not in first.dish
    assert _INSTALL_A not in first.restaurant
    assert len(first.dish) == len(first.restaurant) == 64
    assert first.dish != first.restaurant
    # Another dish, restaurant or install is another dish mark.
    assert marks_for(_INSTALL_A, _RID, "a", "c").dish != first.dish
    assert marks_for(_INSTALL_B, _RID, "a", "b").dish != first.dish
    assert marks_for(_INSTALL_A, "place_x", "a", "b").dish != first.dish
    # The parts never run together.
    assert (
        marks_for(_INSTALL_A, _RID, "ab", "").dish
        != marks_for(_INSTALL_A, _RID, "a", "b").dish
    )
    # One restaurant mark for every dish there.
    assert marks_for(_INSTALL_A, _RID, "x", "y").restaurant == first.restaurant


# --- what each store keeps ------------------------------------------------------


async def test_a_firestore_mark_is_empty_and_counts_sit_on_the_restaurant() -> None:
    documents = InMemoryDocuments()
    store = FirestoreStore(documents, store_settings())
    await store.menus.upsert(
        source="scan",
        platform_id=_KEY,
        venue_name="Hamosad",
        city=None,
        menu=menu(),
        analysis=MIXED,
        now=_NOW,
        latitude=TEL_AVIV[0],
        longitude=TEL_AVIV[1],
    )
    repository = DocumentConfirmationRepository(documents)

    await _confirm(repository, _INSTALL_A)

    marks = {
        path: document
        for path, document in documents.documents.items()
        if path.startswith("confirmation_marks/")
    }
    assert len(marks) == 2
    assert all(document == {} for document in marks.values())
    restaurant = documents.documents[f"restaurants/{_RID}"]
    assert restaurant["confirmed_diners"] == 1
    assert restaurant["dish_stats"] == [
        {"category": "עיקריות", "name": "סטייק אנטריקוט", "diners": 1}
    ]
    for document in documents.documents.values():
        assert _INSTALL_A not in repr(document)


async def test_firestore_refuses_a_restaurant_taken_down_and_keeps_only_counts() -> (
    None
):
    documents = InMemoryDocuments()
    store = FirestoreStore(documents, store_settings())
    for key in (_KEY, "place/osm:node/2"):
        await store.menus.upsert(
            source="scan",
            platform_id=key,
            venue_name="Hamosad",
            city=None,
            menu=menu(),
            analysis=MIXED,
            now=_NOW,
            latitude=TEL_AVIV[0],
            longitude=TEL_AVIV[1],
        )
    repository = DocumentConfirmationRepository(documents)
    await _confirm(repository, _INSTALL_A)
    for key in (_KEY, "place/osm:node/2"):
        await store.menus.take_down("scan", key)

    with pytest.raises(RestaurantMissingError):
        await _confirm(repository, _INSTALL_B)
    kept = {k: v for k, v in documents.documents.items() if k.startswith("rest")}
    # Nothing of the menu or the place, and no document where none counted.
    assert list(kept) == [f"restaurants/{_RID}"]
    assert set(kept[f"restaurants/{_RID}"]) == {"dish_stats", "confirmed_diners"}


async def test_firestore_refuses_a_restaurant_it_does_not_hold() -> None:
    repository = DocumentConfirmationRepository(InMemoryDocuments())

    with pytest.raises(RestaurantMissingError):
        await _confirm(repository, _INSTALL_A)


async def test_firestore_reads_a_damaged_entry_as_none() -> None:
    documents = InMemoryDocuments()
    documents.documents[f"restaurants/{_RID}"] = {
        "dish_stats": [
            "junk",
            {"category": "c", "name": "n", "diners": True},
            {"category": "c", "name": "m", "diners": 3},
        ],
        "confirmed_diners": "many",
    }
    counts = await DocumentConfirmationRepository(documents).counts(_RID)

    assert counts.diners == 0
    assert counts.dishes == (DishCount("c", "m", 3),)


def _sql() -> SqlConfirmationRepository:
    engine = create_engine(
        "sqlite:///:memory:",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    return SqlConfirmationRepository(engine)


async def test_a_sql_mark_is_a_digest_and_nothing_else() -> None:
    repository = _sql()
    await _confirm(repository, _INSTALL_A)
    await _confirm(repository, _INSTALL_A)

    assert repository.mark_count() == 2
    engine = repository._engine
    columns = {
        column["name"] for column in inspect(engine).get_columns("confirmation_marks")
    }
    assert columns == {"digest"}
    with Session(engine) as session:
        digests = session.scalars(select(ConfirmationMarkRow.digest)).all()
    assert all(_INSTALL_A not in digest for digest in digests)


async def test_a_sql_race_on_one_mark_reads_as_a_repeat(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    from sqlalchemy.exc import IntegrityError

    repository = _sql()
    real = repository._confirm
    calls = 0

    def racing(*args: object) -> confirmations.Confirmed:
        nonlocal calls
        calls += 1
        if calls == 1:
            # Another request kept the same mark first.
            real(*args)  # type: ignore[arg-type]
            raise IntegrityError("insert", {}, Exception("unique"))
        return real(*args)  # type: ignore[arg-type]

    monkeypatch.setattr(repository, "_confirm", racing)
    result = await _confirm(repository, _INSTALL_A)

    assert result.counted is False
    assert result.dish_diners == 1


async def test_the_repository_follows_the_store() -> None:
    async with open_store("sql") as sql:
        assert isinstance(confirmation_repository_for(sql), SqlConfirmationRepository)
    async with open_store("firestore-memory") as firestore:
        assert isinstance(
            confirmation_repository_for(firestore), DocumentConfirmationRepository
        )
    with pytest.raises(TypeError):
        confirmation_repository_for(object())  # type: ignore[arg-type]


def test_the_cap_keeps_a_restaurant_well_inside_one_document() -> None:
    # 200 entries of two 300-character Hebrew texts (2 bytes a character).
    assert MAX_DISH_COUNTS * (2 * 300 * 2 + 64) < 300_000
