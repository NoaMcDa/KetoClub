"""Tests for the shared menu store's rules (#310, ``app.services.menu_store``),
over the store in memory and with no HTTP at all."""

import json
from datetime import UTC, datetime, timedelta, timezone
from typing import Any

import pytest

from app.services import menu_store
from app.store.base import StoredMenuRecord
from app.store.documents import InMemoryDocuments
from app.store.firestore_store import FirestoreStore, menu_path

_T0 = datetime(2026, 10, 8, 12, 0, tzinfo=UTC)
_MENU: dict[str, Any] = {
    "categories": [
        {"name": "Mains", "dishes": [{"name": "Steak"}, {"name": "Salmon"}]},
        {"name": "Salads", "dishes": [{"name": "Greek"}]},
    ]
}


@pytest.fixture
def documents() -> InMemoryDocuments:
    return InMemoryDocuments()


@pytest.fixture
def store(documents: InMemoryDocuments) -> FirestoreStore:
    return FirestoreStore(documents)


async def _upsert(store: FirestoreStore, **overrides: Any) -> tuple[bool, int]:
    fields: dict[str, Any] = {
        "source": "website",
        "platform_id": "inventa",
        "venue_name": "Inventa",
        "city": "Tel Aviv",
        "menu": _MENU,
        "analysis": {"score": 72.5, "dishes": []},
        "now": _T0,
    }
    fields.update(overrides)
    stored = await store.menus.upsert(**fields)
    return stored.created, stored.submission_count


async def _row(store: FirestoreStore) -> StoredMenuRecord:
    row = await store.menus.get("website", "inventa")
    assert row is not None
    return row


async def test_a_menu_document_holds_no_install_id(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    await _upsert(store)

    path = menu_path("ref_website_inventa", "website")
    assert set(documents.documents[path]) == {
        "source",
        "platform_id",
        "venue_name",
        "city",
        "menu_json",
        "analysis_json",
        "dish_count",
        "score",
        "first_seen_at",
        "last_seen_at",
        "submission_count",
        # #652: the restaurant's place, and the server's food-only counts.
        "latitude",
        "longitude",
        "address",
        "place_id",
        "counts",
        "food_score",
        "counts_version",
        "restaurant_id",
        # D47: what the upload said the menu came from, for its pin.
        "origin",
        # D64: how many dishes suit each dietary preference.
        "fit",
    }


async def test_insert_stamps_both_times_and_counts_one(store: FirestoreStore) -> None:
    assert await _upsert(store) == (True, 1)

    row = await _row(store)
    assert row.first_seen_at == row.last_seen_at == _T0
    assert row.submission_count == 1
    assert row.dish_count == 3
    assert row.score == 72.5
    assert row.venue_name == "Inventa"
    assert row.city == "Tel Aviv"
    assert json.loads(row.menu_json) == _MENU


async def test_update_keeps_first_seen_and_advances_last_seen(
    store: FirestoreStore,
) -> None:
    await _upsert(store)
    later = _T0 + timedelta(hours=3)
    new_menu = {"categories": [{"dishes": [{"name": "Only"}]}]}

    assert await _upsert(store, menu=new_menu, now=later) == (False, 2)
    assert await _upsert(store, now=later + timedelta(minutes=1)) == (False, 3)

    row = await _row(store)
    assert row.first_seen_at == _T0
    assert row.last_seen_at == later + timedelta(minutes=1)
    assert row.submission_count == 3


async def test_menu_is_replaced_with_its_analysis(store: FirestoreStore) -> None:
    await _upsert(store)
    new_menu = {"categories": [{"dishes": [{"name": "Only"}]}]}
    await _upsert(store, menu=new_menu, analysis={"score": 40, "dishes": []})

    row = await _row(store)
    assert json.loads(row.menu_json) == new_menu
    assert row.dish_count == 1
    assert row.score == 40.0


async def test_a_menu_without_analysis_keeps_the_analysed_pair(
    store: FirestoreStore,
) -> None:
    """#688: a new menu is never paired with an analysis of the old one."""
    await _upsert(store)
    new_menu = {"categories": [{"dishes": [{"name": "Only"}]}]}

    assert await _upsert(store, menu=new_menu, analysis=None) == (False, 2)

    row = await _row(store)
    assert json.loads(row.menu_json) == _MENU
    assert row.dish_count == 3
    assert row.score == 72.5


async def test_a_menu_without_analysis_replaces_an_unanalysed_one(
    store: FirestoreStore,
) -> None:
    await _upsert(store, analysis=None)
    new_menu = {"categories": [{"dishes": [{"name": "Only"}]}]}
    await _upsert(store, menu=new_menu, analysis=None)

    row = await _row(store)
    assert json.loads(row.menu_json) == new_menu
    assert row.analysis_json is None


async def test_an_empty_menu_never_replaces_one_with_dishes(
    store: FirestoreStore,
) -> None:
    """#688, defence in depth below the route's own refusal."""
    await _upsert(store, analysis=None)
    await _upsert(store, menu={"categories": []}, analysis=None)
    await _upsert(store, menu={"categories": []}, analysis={"score": 1})

    row = await _row(store)
    assert json.loads(row.menu_json) == _MENU
    assert row.dish_count == 3
    assert row.analysis_json is None
    assert row.submission_count == 3


async def test_null_name_city_and_analysis_never_overwrite(
    store: FirestoreStore,
) -> None:
    await _upsert(store)
    await _upsert(store, venue_name=None, city=None, analysis=None)

    row = await _row(store)
    assert row.venue_name == "Inventa"
    assert row.city == "Tel Aviv"
    assert row.analysis_json is not None
    assert json.loads(row.analysis_json)["score"] == 72.5
    assert row.score == 72.5


async def test_non_null_values_replace(store: FirestoreStore) -> None:
    await _upsert(store)
    await _upsert(store, venue_name="Inventa 2", city="Haifa", analysis={"score": 10})

    row = await _row(store)
    assert row.venue_name == "Inventa 2"
    assert row.city == "Haifa"
    assert row.score == 10.0


async def test_keys_are_the_pair_not_the_id_alone(store: FirestoreStore) -> None:
    await _upsert(store)
    assert await _upsert(store, source="scan") == (True, 1)
    assert await store.menus.get("tabit", "inventa") is None


async def test_an_aware_non_utc_now_is_stored_as_utc(store: FirestoreStore) -> None:
    plus_three = timezone(timedelta(hours=3))
    await _upsert(store, now=datetime(2026, 10, 8, 15, 0, tzinfo=plus_three))
    assert (await _row(store)).first_seen_at == _T0


async def test_a_naive_now_is_taken_as_utc(store: FirestoreStore) -> None:
    await _upsert(store, now=datetime(2026, 10, 8, 12, 0))
    assert (await _row(store)).first_seen_at == _T0


async def test_nan_is_refused(store: FirestoreStore) -> None:
    with pytest.raises(ValueError):
        await _upsert(store, menu={"categories": [], "x": float("nan")})
    assert await store.menus.get("website", "inventa") is None


@pytest.mark.parametrize(
    ("menu", "expected"),
    [
        ({}, 0),
        ({"categories": "nope"}, 0),
        ({"categories": ["nope", {"dishes": "nope"}, {"name": "empty"}]}, 0),
        ({"categories": [{"dishes": [1, 2]}, {"dishes": []}]}, 2),
    ],
)
def test_count_dishes_is_tolerant(menu: dict[str, Any], expected: int) -> None:
    assert menu_store.count_dishes(menu) == expected


@pytest.mark.parametrize(
    ("analysis", "expected"),
    [
        (None, None),
        ({}, None),
        ({"score": "80"}, None),
        ({"score": True}, None),
        ({"score": float("inf")}, None),
        ({"score": 80}, 80.0),
        ({"score": 61.5}, 61.5),
        ({"summary": {"score": 50}}, None),
    ],
)
def test_score_is_only_a_top_level_number(
    analysis: dict[str, Any] | None, expected: float | None
) -> None:
    assert menu_store.score_of(analysis) == expected


def test_from_json_reads_a_non_object_as_empty() -> None:
    assert menu_store.from_json("[1, 2]") == {}
    assert menu_store.from_json('{"a": 1}') == {"a": 1}
