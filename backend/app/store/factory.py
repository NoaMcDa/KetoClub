"""``build_store``: the store ``STORE_BACKEND`` names (D47)."""

from app.config import Settings
from app.store.base import Store


def build_store(settings: Settings) -> Store:
    """The SQL store (``sql``, the default) or the Firestore store
    (``firestore``). Building either opens nothing and sends nothing:
    the SQL engine is built by ``open``, and the Firestore client (and the
    library itself) on the first call."""
    if settings.STORE_BACKEND == "firestore":
        from app.store.firestore_documents import FirestoreDocuments
        from app.store.firestore_store import FirestoreStore

        return FirestoreStore(
            FirestoreDocuments(
                project=settings.FIRESTORE_PROJECT,
                database=settings.FIRESTORE_DATABASE,
                timeout_seconds=settings.FIRESTORE_TIMEOUT_SECONDS,
            ),
            settings,
        )
    from app.store.sql import SqlStore

    return SqlStore(settings)
