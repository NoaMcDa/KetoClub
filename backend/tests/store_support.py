"""Shared helpers for the store tests (D47): the stores themselves, what
they hold, and a menu and analyses whose food-only counts are known.

``open_store(kind)`` opens the store over one of:

- ``firestore-memory``: ``InMemoryDocuments``, Firestore's rules in a
  dictionary (always runs);
- ``firestore-emulator``: the real client against the emulator at
  ``FIRESTORE_EMULATOR_HOST``, in a project of its own so no two tests share
  data; skipped when the variable is unset (a failure instead when
  ``FIRESTORE_EMULATOR_REQUIRED`` is set, as in CI).
"""

import asyncio
import os
import uuid
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from datetime import datetime
from typing import Any, Final

import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.keto.models import MenuAnalysed
from app.store.base import ANALYSIS_CACHE_TTL_SECONDS
from app.store.documents import Document, Documents, InMemoryDocuments
from app.store.firestore_store import FirestoreAnalysisCache, FirestoreStore
from tests.constants import settings_with

STORE_KINDS: Final = ("firestore-memory", "firestore-emulator")

EMULATOR: Final = os.environ.get("FIRESTORE_EMULATOR_HOST", "")

needs_emulator = pytest.mark.skipif(
    not EMULATOR, reason="FIRESTORE_EMULATOR_HOST is not set (no emulator)"
)

TEL_AVIV: Final = (32.08, 34.78)
JAFFA: Final = (32.05, 34.755)
HAIFA: Final = (32.79, 34.99)


def store_settings(**overrides: object) -> Settings:
    return settings_with(**overrides)


def documents_of(client: TestClient) -> InMemoryDocuments:
    """What ``client``'s app keeps, which is in memory."""
    store = client.app.state.store  # type: ignore[attr-defined]
    assert isinstance(store, FirestoreStore)
    assert isinstance(store.documents, InMemoryDocuments)
    return store.documents


def kept_in(client: TestClient, collection: str) -> list[Document]:
    """Every document of ``collection`` in ``client``'s app, wherever it is:
    ``menus`` is every restaurant's."""
    return [
        document
        for path, document in documents_of(client).documents.items()
        if path.split("/")[-2] == collection
    ]


def everything_in(client: TestClient) -> str:
    """Every path and document ``client``'s app keeps, as text: for "the
    install id is nowhere"."""
    return repr(documents_of(client).documents)


def analysis_cache_over(documents: Documents) -> FirestoreAnalysisCache:
    """The analysis cache alone, over ``documents``."""
    return FirestoreAnalysisCache(documents, ANALYSIS_CACHE_TTL_SECONDS)


def write_analysis(
    documents: Documents, key: str, analysis: MenuAnalysed, now: datetime
) -> None:
    asyncio.run(analysis_cache_over(documents).write(key, analysis, now))


def read_analysis(
    documents: Documents, key: str, ttl_seconds: int, now: datetime
) -> MenuAnalysed | None:
    return asyncio.run(analysis_cache_over(documents).read(key, ttl_seconds, now))


def require_emulator() -> None:
    """Skips the test where no emulator runs, or fails it where one must."""
    if EMULATOR:
        return
    if os.environ.get("FIRESTORE_EMULATOR_REQUIRED"):
        pytest.fail("FIRESTORE_EMULATOR_REQUIRED but no emulator host")
    pytest.skip("FIRESTORE_EMULATOR_HOST is not set (no emulator)")


def emulator_documents() -> Documents:
    """The real client against the emulator, in a project of its own."""
    from app.store.firestore_documents import FirestoreDocuments

    # Longer than production's: the emulator lets contending transactions wait
    # on each other's locks, and one test makes eight contend (#809).
    return FirestoreDocuments(
        project=f"demo-ketoclub-{uuid.uuid4().hex[:12]}",
        database="(default)",
        timeout_seconds=40.0,
    )


@asynccontextmanager
async def open_store(kind: str) -> AsyncIterator[FirestoreStore]:
    """An open store of ``kind`` (module docstring), closed afterwards."""
    if kind == "firestore-memory":
        store = FirestoreStore(InMemoryDocuments())
    elif kind == "firestore-emulator":
        require_emulator()
        store = FirestoreStore(emulator_documents())
    else:  # pragma: no cover - a typo in a test
        raise ValueError(kind)
    try:
        yield store
    finally:
        await store.aclose()


def dish(dish_id: str, name: str) -> dict[str, Any]:
    return {"id": dish_id, "name": name, "description": "", "price": 50, "options": []}


def menu() -> dict[str, Any]:
    """Three mains and a drink, in Hebrew."""
    return {
        "venueRef": {"source": "scan", "platformId": "pending"},
        "currency": "ILS",
        "fetchedAt": "2026-12-01T12:00:00.000Z",
        "categories": [
            {
                "id": "c1",
                "name": "עיקריות",
                "dishes": [
                    dish("d1", "סטייק אנטריקוט"),
                    dish("d2", "שניצל עוף"),
                    dish("d3", "פסטה ברוטב שמנת"),
                ],
            },
            {"id": "c2", "name": "שתייה", "dishes": [dish("d4", "קוקה קולה")]},
        ],
    }


def analysis(*verdicts: str) -> dict[str, Any]:
    """An analysis of :func:`menu`: ``verdicts`` for d1..d4 in order."""
    return {
        "dishes": [
            {
                "dishId": f"d{index}",
                "name": f"d{index}",
                "verdict": verdict,
                "why": "סיבה",
                "modification": "בלי" if verdict == "modifiable" else None,
                "hiddenCarbs": [],
            }
            for index, verdict in enumerate(verdicts, start=1)
        ],
        "unclassified": [],
        "engine": {"kind": "model", "model": "keton", "version": "0.5.1"},
        "analysedAt": "2026-12-01T12:00:00.000Z",
        "schemaVersion": 1,
    }


# Food-only (the drink never counts): 1 green, 1 yellow, 1 red, score 5.0.
MIXED: Final = analysis("orderAsIs", "modifiable", "nonKeto", "orderAsIs")
# 3 green, score 10.0.
ALL_GREEN: Final = analysis("orderAsIs", "orderAsIs", "orderAsIs", "nonKeto")
# 0 green, score 0.0.
ALL_RED: Final = analysis("nonKeto", "nonKeto", "nonKeto", "orderAsIs")
