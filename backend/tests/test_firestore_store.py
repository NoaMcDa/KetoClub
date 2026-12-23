"""The store's own rules (D47): the documents it writes, its limits, its
counts refresh, its failure handling and when it refuses to be used (D84),
over ``InMemoryDocuments`` (and the emulator where the test says so).

What the routes rely on is ``test_store_contract.py``'s.
"""

import logging
import subprocess
import sys
import textwrap
from collections.abc import AsyncIterator, Sequence
from datetime import UTC, datetime, timedelta
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.keto.models import MenuAnalysed
from app.main import create_app
from app.services import menu_store
from app.store import firestore_store, geohash
from app.store.base import (
    ANALYSIS_CACHE_TTL_SECONDS,
    MAX_DOCUMENT_ID_BYTES,
    Area,
    StoreFullError,
    StoreUnusableError,
    restaurant_id,
)
from app.store.documents import (
    CountingDocuments,
    Document,
    InMemoryDocuments,
    Page,
    Query,
)
from app.store.factory import build_kept_store, build_store
from app.store.firestore_documents import FirestoreDocuments
from app.store.firestore_store import (
    FirestoreStore,
    document_bytes,
    menu_path,
    restaurant_path,
)
from tests.store_support import (
    ALL_GREEN,
    HAIFA,
    MIXED,
    TEL_AVIV,
    menu,
    open_store,
    store_settings,
)

NOW = datetime(2026, 12, 1, 12, 0, tzinfo=UTC)
FIRESTORE_KINDS = ("firestore-memory", "firestore-emulator")


@pytest.fixture
def documents() -> InMemoryDocuments:
    return InMemoryDocuments()


@pytest.fixture
async def store(documents: InMemoryDocuments) -> AsyncIterator[FirestoreStore]:
    opened = FirestoreStore(documents)
    yield opened
    await opened.aclose()


async def _put(
    store: FirestoreStore,
    platform_id: str,
    *,
    source: str = "scan",
    at: tuple[float, float] | None = TEL_AVIV,
    analysis: dict[str, Any] | None = MIXED,
    now: datetime = NOW,
    dishes: dict[str, Any] | None = None,
) -> Any:
    return await store.menus.upsert(
        source=source,
        platform_id=platform_id,
        venue_name="Hamosad",
        city="Tel Aviv",
        menu=dishes or menu(),
        analysis=analysis,
        now=now,
        latitude=None if at is None else at[0],
        longitude=None if at is None else at[1],
        address="Dizengoff 1",
        place_id="osm:1",
    )


# --- the documents one upload writes ------------------------------------------------


async def test_one_upload_writes_menu_restaurant_tile_and_cluster(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    await _put(store, "place/osm:1")
    rid = "place_osm:1"
    cell = geohash.encode(*TEL_AVIV, 5)

    assert sorted(documents.documents) == sorted(
        [
            f"restaurants/{rid}",
            f"restaurants/{rid}/menus/scan",
            f"map_tiles/{cell}",
            f"map_clusters/{cell[:4]}",
        ]
    )
    restaurant = documents.documents[f"restaurants/{rid}"]
    assert restaurant["name"] == "Hamosad"
    assert (restaurant["lat"], restaurant["lng"]) == TEL_AVIV
    assert restaurant["cell"] == cell
    assert restaurant["geohash"] == geohash.encode(*TEL_AVIV, 9)
    assert restaurant["source"] == "scan"
    assert restaurant["green"] == 1
    assert set(restaurant["menus"]) == {"scan"}
    assert "menu_json" not in restaurant["menus"]["scan"]
    menu_doc = documents.documents[f"restaurants/{rid}/menus/scan"]
    assert menu_doc["restaurant_id"] == rid
    assert menu_doc["counts_version"] == menu_store.counts_version()
    assert menu_doc["counts"] == {
        "green": 1,
        "yellow": 1,
        "hidden_carb_yellow": 0,
        "red": 1,
    }
    tile = documents.documents[f"map_tiles/{cell}"]
    assert tile == {"cell": cell, "pins": [tile["pins"][0]]}
    assert tile["pins"][0]["id"] == rid
    cluster = documents.documents[f"map_clusters/{cell[:4]}"]
    assert cluster == {
        "cell": cell[:4],
        "children": {cell: {"count": 1, "lat": TEL_AVIV[0], "lng": TEL_AVIV[1]}},
    }


async def test_nothing_holds_an_install_id_or_an_ip(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    await _put(store, "place/osm:1")

    text = repr(documents.documents).lower()
    assert "install" not in text
    assert "ip_address" not in text


async def test_a_restaurant_with_no_place_is_off_the_map(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    await _put(store, "scan/a", at=None)

    restaurant = documents.documents["restaurants/ref_scan_scan%2Fa"]
    assert "lat" not in restaurant
    assert not any(path.startswith("map_") for path in documents.documents)


async def test_a_move_deletes_the_emptied_tile_and_cluster(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    await _put(store, "scan/a")
    await _put(store, "scan/a", at=HAIFA, now=NOW + timedelta(minutes=1))

    old = geohash.encode(*TEL_AVIV, 5)
    new = geohash.encode(*HAIFA, 5)
    assert f"map_tiles/{old}" not in documents.documents
    assert f"map_clusters/{old[:4]}" not in documents.documents
    assert f"map_tiles/{new}" in documents.documents
    assert f"map_clusters/{new[:4]}" in documents.documents


async def test_a_cluster_keeps_its_other_children(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    cell = geohash.encode(*TEL_AVIV, 5)
    neighbour = next(c for c in geohash.children(cell[:4]) if c != cell)
    w2, s2, e2, n2 = geohash.bounds(neighbour)
    await _put(store, "scan/a")
    await _put(store, "scan/b", at=((s2 + n2) / 2, (w2 + e2) / 2))
    await _put(store, "scan/a", at=HAIFA, now=NOW + timedelta(minutes=1))

    children = documents.documents[f"map_clusters/{cell[:4]}"]["children"]
    assert set(children) == {neighbour}


async def test_later_fields_on_a_restaurant_are_kept(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    await _put(store, "place/osm:1")
    documents.documents["restaurants/place_osm:1"]["rating"] = 4.5

    await _put(store, "place/osm:1", now=NOW + timedelta(minutes=1))

    assert documents.documents["restaurants/place_osm:1"]["rating"] == 4.5


async def test_a_menu_under_another_key_with_the_same_id_is_not_served(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    await _put(store, "place/osm:1")
    path = menu_path("place_osm:1", "scan")
    documents.documents[path]["platform_id"] = "place/other"

    assert await store.menus.get("scan", "place/osm:1") is None
    assert await store.menus.restaurant("scan", "place/osm:1") is None


async def test_paths() -> None:
    assert restaurant_path("r") == "restaurants/r"
    assert menu_path("r", "scan") == "restaurants/r/menus/scan"


# --- limits -------------------------------------------------------------------------


async def test_a_menu_over_a_mebibyte_is_refused_and_nothing_written(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    huge = menu()
    huge["categories"][0]["dishes"][0]["description"] = "x" * 1_100_000

    with pytest.raises(StoreFullError):
        await _put(store, "scan/huge", dishes=huge)

    assert documents.documents == {}


async def test_a_tile_near_its_limit_logs_a_warning(
    store: FirestoreStore,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    monkeypatch.setattr(firestore_store, "TILE_WARN_BYTES", 10)

    with caplog.at_level(logging.WARNING, logger="ketoclub.store"):
        await _put(store, "scan/a")

    assert any("geohash6" in record.getMessage() for record in caplog.records)


async def test_a_prediction_over_the_limit_is_refused(store: FirestoreStore) -> None:
    with pytest.raises(StoreFullError):
        await store.predictions.add({"created_at": NOW, "dishes": ["x" * 1_100_000]})


def test_document_bytes_follows_firestore_sizes() -> None:
    assert document_bytes(None) == 1
    assert document_bytes(True) == 1
    assert document_bytes(7) == 8
    assert document_bytes(1.5) == 8
    assert document_bytes(NOW) == 8
    assert document_bytes("אב") == 5
    assert document_bytes({"ab": "c"}) == 3 + 2
    assert document_bytes([1, "a"]) == 8 + 2
    assert document_bytes(b"xyz") == len(str(b"xyz")) + 1


def test_a_restaurant_id_is_encoded_and_bounded() -> None:
    assert restaurant_id("scan", "place/osm:node/123") == "place_osm:node%2F123"
    assert restaurant_id("website", "place/osm:node/123") == "place_osm:node%2F123"
    assert restaurant_id("scan", "scan/ab%") == "ref_scan_scan%2Fab%25"
    assert restaurant_id("scan", "scan/a b") == "ref_scan_scan%2Fa%20b"
    long_id = restaurant_id("scan", "place/" + "א" * 1000)
    assert long_id.startswith("place_h_")
    assert len(long_id.encode()) <= MAX_DOCUMENT_ID_BYTES
    assert restaurant_id("scan", "x" * 2000).startswith("ref_scan_h_")


# --- the counts refresh -------------------------------------------------------------


@pytest.mark.parametrize("kind", FIRESTORE_KINDS)
async def test_menus_under_older_keto_code_are_recounted(
    kind: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    async with open_store(kind) as opened:
        assert isinstance(opened, FirestoreStore)
        monkeypatch.setattr(menu_store, "counts_version", lambda: "old")
        await _put(opened, "place/a", analysis=MIXED)  # type: ignore[arg-type]
        await _put(opened, "place/b", analysis=ALL_GREEN)  # type: ignore[arg-type]
        monkeypatch.setattr(menu_store, "counts_version", lambda: "new")

        assert await opened.menus.refresh_counts() == 2
        assert await opened.menus.refresh_counts() == 0
        record = await opened.menus.get("scan", "place/b")
        assert record is not None and record.counts is not None
        assert record.counts.green == 3
        [path] = [menu_path("place_b", "scan")]
        found = await opened.documents.get_many([path])
        assert found[path] is not None
        assert found[path]["counts_version"] == "new"


async def test_open_refreshes_in_the_background(
    documents: InMemoryDocuments, monkeypatch: pytest.MonkeyPatch
) -> None:
    store = FirestoreStore(documents)
    monkeypatch.setattr(menu_store, "counts_version", lambda: "old")
    await _put(store, "scan/a")
    monkeypatch.setattr(menu_store, "counts_version", lambda: "new")

    await store.open()
    assert store._refresh is not None
    await store._refresh

    path = menu_path("ref_scan_scan%2Fa", "scan")
    assert documents.documents[path]["counts_version"] == "new"
    await store.aclose()
    assert store._refresh is None


async def test_a_failed_refresh_is_logged_and_never_raised(
    caplog: pytest.LogCaptureFixture,
) -> None:
    class Broken(InMemoryDocuments):
        async def query(self, query: Query, start_after: Any = None) -> Page:
            raise TimeoutError

    store = FirestoreStore(Broken())
    with caplog.at_level(logging.WARNING, logger="ketoclub.store"):
        await store.open()
        assert store._refresh is not None
        await store._refresh
    await store.aclose()

    assert any("TimeoutError" in record.getMessage() for record in caplog.records)


async def test_a_refresh_skips_a_vanished_menu(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    class Vanishing(InMemoryDocuments):
        async def query(self, query: Query, start_after: Any = None) -> Page:
            return Page([("restaurants/r/menus/scan", {})], None)

    other = FirestoreStore(Vanishing())
    assert await other.menus.refresh_counts() == 0


async def _listed(store: FirestoreStore, area: Area, limit: int = 50) -> list[str]:
    found = await store.menus.in_area(
        area, min_score=None, verdict=None, sources=(), limit=limit, offset=0
    )
    return [summary.platform_id for summary in found]


async def test_an_area_costs_its_cells_and_what_it_answers() -> None:
    """#763: it read every restaurant of the box's latitude band."""
    documents = CountingDocuments(InMemoryDocuments())
    store = FirestoreStore(documents)
    for index in range(40):
        await _put(store, f"scan/{index}", at=(TEL_AVIV[0], 34.6 + index / 100))
    around = Area(west=34.77, south=32.07, east=34.79, north=32.09)
    empty = Area(west=35.5, south=32.07, east=35.6, north=32.09)
    whole = Area(west=34.2, south=29.4, east=35.9, north=33.4)

    documents.count.reads = 0
    assert len(await _listed(store, around)) == 3
    assert documents.count.reads <= 2 + 2 + 3

    documents.count.reads = 0
    assert await _listed(store, empty) == []
    assert documents.count.reads <= 2

    documents.count.reads = 0
    assert len(await _listed(store, whole, limit=2)) == 2
    assert documents.count.reads <= (
        firestore_store.AREA_MAX_CLUSTERS + firestore_store.AREA_MAX_TILES + 2
    )


async def test_a_wide_area_answers_the_tiles_nearest_its_middle(
    store: FirestoreStore,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    monkeypatch.setattr(firestore_store, "AREA_MAX_TILES", 1)
    await _put(store, "scan/middle", at=(32.08, 34.78))
    await _put(store, "scan/edge", at=(32.08, 34.95))
    area = Area(west=34.6, south=31.9, east=34.96, north=32.26)

    with caplog.at_level(logging.INFO, logger="ketoclub.store"):
        assert await _listed(store, area) == ["scan/middle"]

    assert any("area wide" in record.getMessage() for record in caplog.records)


# --- the analysis cache never fails an answer ---------------------------------------


class _Failing(InMemoryDocuments):
    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        raise TimeoutError

    async def set(self, path: str, document: Document) -> None:
        raise TimeoutError


async def test_a_failing_cache_is_a_miss_and_a_skipped_write(
    caplog: pytest.LogCaptureFixture,
) -> None:
    store = FirestoreStore(_Failing())
    analysis = MenuAnalysed.model_validate(MIXED)

    with caplog.at_level(logging.WARNING, logger="ketoclub.store"):
        await store.analysis_cache.write("k", analysis, NOW)
        assert await store.analysis_cache.read("k", 60, NOW) is None

    messages = [record.getMessage() for record in caplog.records]
    assert "analysis_cache write failed error=TimeoutError" in messages
    assert "analysis_cache read failed error=TimeoutError" in messages


async def test_an_unreadable_cache_entry_is_a_miss(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    documents.documents["analysis_cache/k"] = {
        "analysis_json": '{"engine": {"kind": "llm"}}',
        "created_at": NOW,
    }

    assert await store.analysis_cache.read("k", 60, NOW) is None


async def test_a_cache_entry_carries_its_expiry(
    store: FirestoreStore, documents: InMemoryDocuments
) -> None:
    await store.analysis_cache.write("k", MenuAnalysed.model_validate(MIXED), NOW)

    entry = documents.documents["analysis_cache/k"]
    ttl = ANALYSIS_CACHE_TTL_SECONDS
    assert entry["created_at"] == NOW
    assert entry["expires_at"] == NOW + timedelta(seconds=ttl)


# --- the factory and the client stay lazy ---------------------------------------------


def test_the_factory_builds_firestore_or_the_stand_in(
    caplog: pytest.LogCaptureFixture,
) -> None:
    with caplog.at_level(logging.WARNING, logger="ketoclub.store"):
        kept = build_store(
            store_settings(STORE_IN_MEMORY=False, FIRESTORE_PROJECT="demo-x")
        )
        assert isinstance(kept.documents, FirestoreDocuments)
        assert caplog.text == ""

        assert isinstance(build_store(store_settings()).documents, InMemoryDocuments)

    [line] = [record.getMessage() for record in caplog.records]
    assert "everything stored is lost" in line


def test_a_paid_model_with_its_bill_in_memory_is_warned_about(
    caplog: pytest.LogCaptureFixture,
) -> None:
    with caplog.at_level(logging.WARNING, logger="ketoclub.store"):
        build_store(store_settings(FACTS_ENGINE="model", FACTS_MODEL="any"))

    assert "FACTS_MONTHLY_BUDGET_USD" in caplog.text


def test_cloud_run_never_keeps_its_store_in_memory(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("K_SERVICE", "any")

    with pytest.raises(StoreUnusableError, match="STORE_IN_MEMORY=false"):
        create_app(store_settings())


def test_a_named_project_never_means_memory() -> None:
    with pytest.raises(StoreUnusableError, match="FIRESTORE_PROJECT is set"):
        build_store(store_settings(FIRESTORE_PROJECT="demo-x"))


def test_a_tool_never_reads_the_stand_in() -> None:
    with pytest.raises(StoreUnusableError, match="reads Firestore"):
        build_kept_store(store_settings())


def test_a_server_that_cannot_read_firestore_does_not_start() -> None:
    class Refusing(InMemoryDocuments):
        async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
            raise PermissionError("a project and an account")

    app = create_app(store_settings())
    app.state.store = FirestoreStore(Refusing())

    with pytest.raises(StoreUnusableError) as refused, TestClient(app):
        pass

    said = str(refused.value)
    assert "PermissionError" in said and "does not start" in said
    assert "FIRESTORE_PROJECT" in said and "STORE_IN_MEMORY=true" in said
    assert "a project" not in said


def test_building_the_store_imports_no_client_library() -> None:
    script = textwrap.dedent(
        """
        import sys
        from app.config import Settings
        from app.store.factory import build_kept_store, build_store
        store = build_store(Settings(STORE_IN_MEMORY=False,
                                     FIRESTORE_PROJECT="demo-x"))
        assert "google.cloud.firestore" not in sys.modules, "imported"
        print("lazy")
        """
    )
    result = subprocess.run(
        [sys.executable, "-c", script], capture_output=True, text=True, check=False
    )

    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == "lazy"


async def test_closing_an_unused_client_does_nothing() -> None:
    documents = FirestoreDocuments(project="demo-x", database="")
    await documents.aclose()
    assert documents._async_client is None


@pytest.mark.parametrize("asynchronous", [True, False])
async def test_closing_a_used_client_closes_its_channel(asynchronous: bool) -> None:
    closed: list[bool] = []

    class Transport:
        def close(self) -> Any:
            closed.append(True)
            if asynchronous:

                async def done() -> None:
                    return None

                return done()
            return None

    class Api:
        transport = Transport()

    class Client:
        _firestore_api = Api()

    documents = FirestoreDocuments(project="demo-x", database="(default)")
    documents._async_client = Client()

    await documents.aclose()

    assert closed == [True]
    assert documents._async_client is None
