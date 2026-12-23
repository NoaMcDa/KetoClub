"""``build_store``: Firestore, or the stand-in in memory (D47, D84)."""

import logging
import os

from app.config import Settings
from app.store.base import StoreUnusableError
from app.store.documents import Documents, InMemoryDocuments
from app.store.firestore_documents import FirestoreDocuments
from app.store.firestore_store import FirestoreStore

logger = logging.getLogger("ketoclub.store")


def _in_memory(settings: Settings) -> Documents:
    """The stand-in, refused where someone counts on the data being kept."""
    if os.environ.get("K_SERVICE"):
        raise StoreUnusableError(
            "STORE_IN_MEMORY is true on Cloud Run, where everything stored would"
            " be lost each time the server stops. Set STORE_IN_MEMORY=false and"
            " FIRESTORE_PROJECT; the server does not start without them."
        )
    if settings.FIRESTORE_PROJECT:
        raise StoreUnusableError(
            "FIRESTORE_PROJECT is set, but STORE_IN_MEMORY is true (its default),"
            " so nothing would be kept in Firestore. Set STORE_IN_MEMORY=false to"
            " use Firestore, or empty FIRESTORE_PROJECT to keep everything in"
            " memory; the server does not start with both."
        )
    logger.warning(
        "store in memory (STORE_IN_MEMORY): everything stored is lost when the"
        " server stops"
    )
    if settings.FACTS_ENGINE == "model":
        logger.warning(
            "store in memory: each start begins FACTS_MONTHLY_BUDGET_USD again;"
            " set the model provider's own limit"
        )
    return InMemoryDocuments()


def build_store(settings: Settings) -> FirestoreStore:
    """The store over Firestore, or over the stand-in in memory when
    ``STORE_IN_MEMORY`` is true. Building either sends nothing and imports no
    Firestore library: ``open`` does. :class:`StoreUnusableError` for a
    stand-in on Cloud Run, or beside a ``FIRESTORE_PROJECT``."""
    if settings.STORE_IN_MEMORY:
        return FirestoreStore(_in_memory(settings))
    return build_kept_store(settings)


def build_kept_store(settings: Settings) -> FirestoreStore:
    """The store over Firestore, never the stand-in: for a tool that reads
    what a server kept. :class:`StoreUnusableError` when the settings name the
    stand-in, which is empty in every process but the server's."""
    if settings.STORE_IN_MEMORY:
        raise StoreUnusableError(
            "This tool reads Firestore. Set STORE_IN_MEMORY=false and"
            " FIRESTORE_PROJECT (or FIRESTORE_EMULATOR_HOST as well, for the"
            " emulator)."
        )
    return FirestoreStore(
        FirestoreDocuments(
            project=settings.FIRESTORE_PROJECT,
            database=settings.FIRESTORE_DATABASE,
        )
    )
