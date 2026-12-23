"""The few document-database calls the store makes (D47).

:class:`Documents` is the seam between the store's data model
(``app.store.firestore_store``: which documents exist, what they hold, what
one upload rewrites) and the database that keeps them. Two
implementations:

- ``app.store.firestore_documents.FirestoreDocuments``: Google's
  ``AsyncClient``, in the cloud and against the emulator.
- :class:`InMemoryDocuments` here: a dictionary with Firestore's rules for
  the calls below (missing fields never match a filter, an inequality
  orders by its field, a transaction reads everything before it writes),
  so the store's logic is tested on every run, emulator or not. It is also
  a local server's store when ``STORE_IN_MEMORY`` is true (D84): it forgets
  everything when the process ends.

:class:`CountingDocuments` wraps either and counts document reads the way
Firestore bills them (one per document asked for, found or not; one per
document a query returns, and at least one per query), for the read-budget
test.

A path is ``collection/id[/collection/id...]``; an id never holds ``/``.
Documents are plain dicts of JSON values and aware ``datetime`` objects.
"""

import asyncio
import copy
from collections.abc import Awaitable, Callable, Sequence
from dataclasses import dataclass, field
from datetime import datetime
from typing import Any, Literal, Protocol

Document = dict[str, Any]

Operator = Literal["==", "!=", "<", "<=", ">", ">="]


@dataclass(frozen=True, slots=True)
class Where:
    """One filter: ``field op value`` on a top-level field."""

    field: str
    op: Operator
    value: Any


@dataclass(frozen=True, slots=True)
class Query:
    """A query over one collection, or every collection of that name
    (``group``), with at most ``limit`` results."""

    collection: str
    limit: int
    where: tuple[Where, ...] = ()
    order_by: str | None = None
    group: bool = False


@dataclass(slots=True)
class Page:
    """One page of a query: ``(path, document)`` pairs and the cursor that
    asks for the next page (None when this page was the last)."""

    documents: list[tuple[str, Document]] = field(default_factory=list)
    cursor: Any = None


class Transaction(Protocol):
    """What a transaction's body may do: read first, then write."""

    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        """The documents at ``paths`` (None for one that does not exist)."""
        ...

    def set(self, path: str, document: Document) -> None:
        """Replace the document at ``path`` when the transaction commits."""
        ...

    def delete(self, path: str) -> None:
        """Delete the document at ``path`` when the transaction commits."""
        ...


class Documents(Protocol):
    """A document database: Firestore, or a stand-in with its rules."""

    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        """The documents at ``paths`` (None for one that does not exist)."""
        ...

    async def query(self, query: Query, start_after: Any = None) -> Page:
        """One page of ``query``, after the cursor of an earlier page."""
        ...

    async def transaction[T](self, body: Callable[[Transaction], Awaitable[T]]) -> T:
        """Run ``body`` in one transaction (retried on contention)."""
        ...

    async def add(self, collection: str, document: Document) -> str:
        """Add a document under an automatic id; its path."""
        ...

    async def set(self, path: str, document: Document) -> None:
        """Replace the document at ``path``."""
        ...

    async def aclose(self) -> None:
        """Release the connection."""
        ...


# --- the in-memory stand-in ---------------------------------------------------


def _comparable(left: Any, right: Any) -> bool:
    """Whether Firestore would compare the two values (same type class)."""
    if isinstance(left, bool) or isinstance(right, bool):
        return isinstance(left, bool) and isinstance(right, bool)
    if isinstance(left, int | float) and isinstance(right, int | float):
        return True
    for kind in (str, datetime):
        if isinstance(left, kind) and isinstance(right, kind):
            return True
    return False


def _passes(document: Document, where: Where) -> bool:
    if where.field not in document:
        return False
    value = document[where.field]
    if where.op == "==":
        return bool(_comparable(value, where.value) and value == where.value)
    if where.op == "!=":
        return value is not None and not (
            _comparable(value, where.value) and value == where.value
        )
    if value is None or not _comparable(value, where.value):
        return False
    if where.op == "<":
        return bool(value < where.value)
    if where.op == "<=":
        return bool(value <= where.value)
    if where.op == ">":
        return bool(value > where.value)
    return bool(value >= where.value)


def _in_collection(path: str, query: Query) -> bool:
    parts = path.split("/")
    if query.group:
        return len(parts) >= 2 and parts[-2] == query.collection
    return "/".join(parts[:-1]) == query.collection


class _MemoryTransaction:
    def __init__(self, documents: dict[str, Document]) -> None:
        self._documents = documents
        self.writes: list[tuple[str, Document | None]] = []

    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        if self.writes:
            raise RuntimeError("a transaction reads everything before it writes")
        return {path: copy.deepcopy(self._documents.get(path)) for path in paths}

    def set(self, path: str, document: Document) -> None:
        self.writes.append((path, copy.deepcopy(document)))

    def delete(self, path: str) -> None:
        self.writes.append((path, None))


class InMemoryDocuments:
    """:class:`Documents` over a dictionary, with Firestore's rules for the
    calls the store makes. Transactions run one at a time."""

    def __init__(self) -> None:
        self.documents: dict[str, Document] = {}
        self._lock = asyncio.Lock()
        self._next_id = 0

    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        return {path: copy.deepcopy(self.documents.get(path)) for path in paths}

    async def query(self, query: Query, start_after: Any = None) -> Page:
        order = query.order_by or next(
            (where.field for where in query.where if where.op != "=="), None
        )
        found = [
            (path, document)
            for path, document in self.documents.items()
            if _in_collection(path, query)
            and all(_passes(document, where) for where in query.where)
            and (order is None or order in document)
        ]

        def key(item: tuple[str, Document]) -> tuple[Any, str]:
            return (item[1][order] if order else "", item[0])

        found.sort(key=key)
        if start_after is not None:
            found = [item for item in found if key(item) > start_after]
        page = found[: query.limit]
        cursor = key(page[-1]) if len(page) == query.limit and page else None
        return Page([(path, copy.deepcopy(doc)) for path, doc in page], cursor)

    async def transaction[T](self, body: Callable[[Transaction], Awaitable[T]]) -> T:
        async with self._lock:
            transaction = _MemoryTransaction(self.documents)
            result = await body(transaction)
            for path, document in transaction.writes:
                if document is None:
                    self.documents.pop(path, None)
                else:
                    self.documents[path] = document
            return result

    async def add(self, collection: str, document: Document) -> str:
        self._next_id += 1
        path = f"{collection}/auto{self._next_id:020d}"
        self.documents[path] = copy.deepcopy(document)
        return path

    async def set(self, path: str, document: Document) -> None:
        self.documents[path] = copy.deepcopy(document)

    async def aclose(self) -> None:
        """Nothing to release."""


# --- counting reads -------------------------------------------------------------


@dataclass(slots=True)
class ReadCount:
    """Document reads and writes, as Firestore bills them."""

    reads: int = 0
    writes: int = 0


class _CountingTransaction:
    def __init__(self, inner: Transaction, count: ReadCount) -> None:
        self._inner = inner
        self._count = count

    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        self._count.reads += len(paths)
        return await self._inner.get_many(paths)

    def set(self, path: str, document: Document) -> None:
        self._count.writes += 1
        self._inner.set(path, document)

    def delete(self, path: str) -> None:
        self._count.writes += 1
        self._inner.delete(path)


class CountingDocuments:
    """Wraps a :class:`Documents` and counts what it is billed for."""

    def __init__(self, inner: Documents) -> None:
        self.inner = inner
        self.count = ReadCount()

    async def get_many(self, paths: Sequence[str]) -> dict[str, Document | None]:
        self.count.reads += len(paths)
        return await self.inner.get_many(paths)

    async def query(self, query: Query, start_after: Any = None) -> Page:
        page = await self.inner.query(query, start_after)
        self.count.reads += max(1, len(page.documents))
        return page

    async def transaction[T](self, body: Callable[[Transaction], Awaitable[T]]) -> T:
        async def counted(transaction: Transaction) -> T:
            return await body(_CountingTransaction(transaction, self.count))

        return await self.inner.transaction(counted)

    async def add(self, collection: str, document: Document) -> str:
        self.count.writes += 1
        return await self.inner.add(collection, document)

    async def set(self, path: str, document: Document) -> None:
        self.count.writes += 1
        await self.inner.set(path, document)

    async def aclose(self) -> None:
        await self.inner.aclose()
