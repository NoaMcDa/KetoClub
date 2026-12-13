"""``app.store.documents.Documents`` over Google's Firestore ``AsyncClient``.

The only module that imports ``google.cloud.firestore``, and only inside
:meth:`FirestoreDocuments._client`, on the first call: building a
:class:`FirestoreDocuments` opens nothing and imports nothing, so a server
on the SQL store (the default) and every test never load the library, and
an app on Firestore makes no request before its first one.

The client authenticates as the service's own identity (Application
Default Credentials: on Cloud Run, the runtime service account, which holds
``roles/datastore.user`` only). With ``FIRESTORE_EMULATOR_HOST`` set the
library talks to the emulator with no credentials at all.

Every call is bounded by ``timeout_seconds`` as a whole (a transaction's
retries included); past it ``TimeoutError`` reaches the caller.
"""

import asyncio
from collections.abc import Awaitable, Callable, Sequence
from typing import Any

from app.store.documents import Document, Page, Query, Transaction


class _FirestoreTransaction:
    """:class:`app.store.documents.Transaction` over an ``AsyncTransaction``."""

    def __init__(self, client: Any, transaction: Any) -> None:
        self._client = client
        self._transaction = transaction

    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        references = [self._client.document(path) for path in paths]
        found: dict[str, Document | None] = dict.fromkeys(paths)
        # Through the client: ``AsyncTransaction.get_all`` awaits the
        # client's async generator and fails (google-cloud-firestore 2.x).
        stream = self._client.get_all(references, transaction=self._transaction)
        async for snapshot in stream:
            if snapshot.exists:
                found[snapshot.reference.path] = snapshot.to_dict()
        return found

    def set(self, path: str, document: Document) -> None:
        self._transaction.set(self._client.document(path), document)

    def delete(self, path: str) -> None:
        self._transaction.delete(self._client.document(path))


class FirestoreDocuments:
    """:class:`app.store.documents.Documents` over Firestore."""

    def __init__(
        self, *, project: str, database: str, timeout_seconds: float = 10.0
    ) -> None:
        """Remember where to connect; nothing is opened or imported yet."""
        self._project = project or None
        self._database = database or "(default)"
        self._timeout = timeout_seconds
        self._async_client: Any = None

    def _client(self) -> Any:
        if self._async_client is None:
            from google.cloud.firestore import AsyncClient

            self._async_client = AsyncClient(
                project=self._project, database=self._database
            )
        return self._async_client

    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        client = self._client()
        found: dict[str, Document | None] = dict.fromkeys(paths)
        async with asyncio.timeout(self._timeout):
            references = [client.document(path) for path in paths]
            async for snapshot in client.get_all(references):
                if snapshot.exists:
                    found[snapshot.reference.path] = snapshot.to_dict()
        return found

    async def query(self, query: Query, start_after: Any = None) -> Page:
        from google.cloud.firestore import FieldFilter

        client = self._client()
        built = (
            client.collection_group(query.collection)
            if query.group
            else client.collection(query.collection)
        )
        for where in query.where:
            built = built.where(filter=FieldFilter(where.field, where.op, where.value))
        if query.order_by is not None:
            built = built.order_by(query.order_by)
        if start_after is not None:
            built = built.start_after(start_after)
        built = built.limit(query.limit)
        page = Page()
        last = None
        async with asyncio.timeout(self._timeout):
            async for snapshot in built.stream():
                page.documents.append((snapshot.reference.path, snapshot.to_dict()))
                last = snapshot
        if len(page.documents) == query.limit:
            page.cursor = last
        return page

    async def transaction[T](self, body: Callable[[Transaction], Awaitable[T]]) -> T:
        from google.cloud.firestore import async_transactional

        client = self._client()

        @async_transactional
        async def run(transaction: Any) -> T:
            return await body(_FirestoreTransaction(client, transaction))

        async with asyncio.timeout(self._timeout):
            result: T = await run(client.transaction())
        return result

    async def add(self, collection: str, document: Document) -> str:
        async with asyncio.timeout(self._timeout):
            _, reference = await self._client().collection(collection).add(document)
        return str(reference.path)

    async def set(self, path: str, document: Document) -> None:
        async with asyncio.timeout(self._timeout):
            await self._client().document(path).set(document)

    async def aclose(self) -> None:
        """Close the client's channel, if one was ever opened."""
        client, self._async_client = self._async_client, None
        if client is None:
            return
        transport = getattr(getattr(client, "_firestore_api", None), "transport", None)
        close = getattr(transport, "close", None)
        if close is not None:
            result = close()
            if asyncio.iscoroutine(result):
                await result
