"""Tests for ``tools/export_map_file.py`` (#823, D72): the file holds what
the public tiles route answers, field by field, and nothing else."""

import asyncio
import io
import json
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import pytest

from app.store.base import StoreUnusableError
from app.store.documents import InMemoryDocuments
from app.store.firestore_store import FirestoreStore
from tests.store_support import HAIFA, TEL_AVIV, analysis, menu, store_settings
from tools.export_map_file import main

NOW = datetime(2026, 12, 23, 10, 0, tzinfo=UTC)


@pytest.fixture
def store(monkeypatch: pytest.MonkeyPatch) -> FirestoreStore:
    """What the tool reads as Firestore."""
    kept = FirestoreStore(InMemoryDocuments())
    monkeypatch.setattr("tools.export_map_file.build_kept_store", lambda _: kept)
    return kept


async def _fill(store: FirestoreStore) -> None:
    for key, name, at in (
        ("place/osm:node/1", "גריל לדוגמה", TEL_AVIV),
        ("place/osm:node/2", "Example cafe", HAIFA),
        ("scan/private", "Not on the map", None),
    ):
        await store.menus.upsert(
            source="scan",
            platform_id=key,
            venue_name=name,
            city="Tel Aviv",
            menu=menu(),
            analysis=analysis("orderAsIs", "modifiable", "nonKeto", "orderAsIs"),
            now=NOW,
            latitude=None if at is None else at[0],
            longitude=None if at is None else at[1],
            address="1 Example Street",
            place_id=key,
            origin=None,
        )


def _export(folder: Path) -> tuple[dict[str, Any], str]:
    out, said = folder / "made" / "map_restaurants.json", io.StringIO()
    argv = ["--out", str(out)]
    assert main(argv, settings=store_settings(), now=NOW, stdout=said) == 0
    assert [entry.name for entry in out.parent.iterdir()] == [out.name]
    return json.loads(out.read_text(encoding="utf-8")), said.getvalue()


def test_the_file_holds_only_what_the_public_map_shows(
    tmp_path: Path, store: FirestoreStore
) -> None:
    asyncio.run(_fill(store))

    made, said = _export(tmp_path)

    assert set(made) == {"version", "made_at", "pins"}
    assert (made["version"], made["made_at"]) == (1, "2026-12-23T10:00:00Z")
    grill, cafe = made["pins"]
    # Every field, by name: a new one on a pin fails here first.
    assert set(grill) == {"id", "name", "lat", "lng", "score", "green", "source"}
    assert set(cafe) == set(grill)
    assert grill["id"] == "place_osm:node%2F1"
    assert grill["name"] == "גריל לדוגמה"
    assert (grill["lat"], grill["lng"]) == TEL_AVIV
    assert isinstance(grill["score"], float)
    assert (grill["green"], grill["source"]) == (1, "scan")
    # The menu, the address and a menu that is not on the map stay out.
    text = json.dumps(made, ensure_ascii=False)
    for private in ("Example Street", "סטייק", "Not on the map", "Tel Aviv"):
        assert private not in text
    assert "wrote 2 restaurants" in said


def test_an_empty_map_is_a_file_with_no_pins(
    tmp_path: Path, store: FirestoreStore
) -> None:
    assert _export(tmp_path)[0]["pins"] == []


def test_a_store_in_memory_is_refused_and_no_file_is_written(tmp_path: Path) -> None:
    """The stand-in is always empty here: its map would hide the real one."""
    out = tmp_path / "map_restaurants.json"

    with pytest.raises(StoreUnusableError):
        main(["--out", str(out)], settings=store_settings(), stdout=io.StringIO())

    assert not out.exists()
