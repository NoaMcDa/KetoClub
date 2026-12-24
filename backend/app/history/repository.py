"""One record per account: its history, or a note that it was deleted (D104).

A :class:`HistoryRecord` holds the items, a random ``copy_id`` made with the
copy, and when the copy is deleted. The ``copy_id`` tells a device whether the
copy it knew is still there: after one ran out, the device sends everything
again rather than believing that an empty copy means nothing was ever kept.

Deleting the copy from one device leaves a record with no items and
``stopped`` set, so that the person's other devices stop too and do not send it
all back. Deleting the account removes the record.

The two stores (D47) keep the same: :class:`SqlHistoryRepository` one
``user_history`` row, :class:`DocumentHistoryRepository` one
``user_history/{uid}`` document. The items are one JSON text, so Firestore
indexes none of them. A copy past ``expires_at`` reads as absent at once; the
SQL store deletes it at the next purge and Firestore's TTL policy within a
day or so. The SQL half goes when the SQL store does (D84).
"""

import uuid
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, replace
from datetime import UTC, datetime
from typing import Protocol
from urllib.parse import quote

from sqlalchemy import Boolean, DateTime, Engine, String, Text, delete
from sqlalchemy.orm import Mapped, Session, mapped_column
from starlette.concurrency import run_in_threadpool

from app.accounts.users import UID_MAX_LENGTH
from app.db import Base
from app.history.items import HistoryItem, dump_items, load_items, merge
from app.store.base import Store
from app.store.documents import Document, Documents, Transaction


@dataclass(frozen=True, slots=True)
class HistoryRecord:
    """What is kept for one account (module docstring)."""

    copy_id: str
    items: tuple[HistoryItem, ...]
    stopped: bool
    expires_at: datetime | None


Change = Callable[[HistoryRecord | None], HistoryRecord | None]
"""Turns the current record into the one to write, or None to write nothing."""


def with_changes(
    changes: tuple[HistoryItem, ...],
    *,
    start: bool,
    keep_until: datetime | None,
    now: datetime,
) -> Change:
    """The change one ``POST /v1/me/history`` makes: ``changes`` merged in, a
    new copy when there is none. A stopped record changes only when the person
    asked to ``start`` again."""

    def change(current: HistoryRecord | None) -> HistoryRecord | None:
        if current is not None and current.stopped and not start:
            return None
        fresh = current is None or current.stopped
        base = (
            HistoryRecord(uuid.uuid4().hex, (), stopped=False, expires_at=keep_until)
            if current is None or current.stopped
            else current
        )
        merged = merge(base.items, changes, now)
        if not fresh and not merged.changed and base.expires_at == keep_until:
            return None
        return replace(base, items=merged.items, expires_at=keep_until)

    return change


def kept_until(keep_until: datetime | None) -> Change:
    """Moves the day the copy is deleted, when a pass was renewed or ended."""

    def change(current: HistoryRecord | None) -> HistoryRecord | None:
        if current is None or current.stopped or current.expires_at == keep_until:
            return None
        return replace(current, expires_at=keep_until)

    return change


def stopped(current: HistoryRecord | None) -> HistoryRecord | None:
    """Deletes the copy and leaves the note that it was deleted."""
    if current is None or current.stopped:
        return None
    return HistoryRecord(uuid.uuid4().hex, (), stopped=True, expires_at=None)


class HistoryRepository(Protocol):
    """Reads and writes :class:`HistoryRecord` rows."""

    async def get(self, uid: str, now: datetime) -> HistoryRecord | None:
        """The record of ``uid``, or None when there is none or it ran out."""
        ...

    async def update(
        self, uid: str, change: Change, now: datetime
    ) -> HistoryRecord | None:
        """Applies ``change`` in one transaction; the record after it."""
        ...

    async def delete(self, uid: str) -> None:
        """Removes everything kept for ``uid``."""
        ...

    async def purge_expired(self, now: datetime) -> int:
        """Deletes the copies that ran out; how many."""
        ...


def _alive(record: HistoryRecord | None, now: datetime) -> HistoryRecord | None:
    if record is None or record.expires_at is None or record.expires_at > now:
        return record
    return None


class UserHistoryRow(Base):
    """A ``user_history`` row: see the module docstring."""

    __tablename__ = "user_history"

    uid: Mapped[str] = mapped_column(String(UID_MAX_LENGTH), primary_key=True)
    copy_id: Mapped[str] = mapped_column(String(32), nullable=False)
    items_json: Mapped[str] = mapped_column(Text, nullable=False)
    stopped: Mapped[bool] = mapped_column(Boolean, nullable=False)
    # Naive UTC, like the other tables' timestamps.
    expires_at: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True, index=True
    )


def _naive_utc(at: datetime | None) -> datetime | None:
    return None if at is None else at.astimezone(UTC).replace(tzinfo=None)


def _from_row(row: UserHistoryRow | None) -> HistoryRecord | None:
    if row is None:
        return None
    return HistoryRecord(
        copy_id=row.copy_id,
        items=load_items(row.items_json),
        stopped=row.stopped,
        expires_at=None
        if row.expires_at is None
        else row.expires_at.replace(tzinfo=UTC),
    )


class SqlHistoryRepository:
    """:class:`HistoryRepository` over SQLAlchemy, in worker threads."""

    def __init__(self, engine: Engine) -> None:
        self._engine = engine

    async def get(self, uid: str, now: datetime) -> HistoryRecord | None:
        def read() -> HistoryRecord | None:
            with Session(self._engine) as session:
                return _alive(_from_row(session.get(UserHistoryRow, uid)), now)

        return await run_in_threadpool(read)

    async def update(
        self, uid: str, change: Change, now: datetime
    ) -> HistoryRecord | None:
        def write() -> HistoryRecord | None:
            with Session(self._engine) as session, session.begin():
                current = _alive(_from_row(session.get(UserHistoryRow, uid)), now)
                after = change(current)
                if after is None:
                    return current
                session.merge(
                    UserHistoryRow(
                        uid=uid,
                        copy_id=after.copy_id,
                        items_json=dump_items(after.items),
                        stopped=after.stopped,
                        expires_at=_naive_utc(after.expires_at),
                    )
                )
                return after

        return await run_in_threadpool(write)

    async def delete(self, uid: str) -> None:
        def remove() -> None:
            with Session(self._engine) as session, session.begin():
                session.execute(delete(UserHistoryRow).where(UserHistoryRow.uid == uid))

        await run_in_threadpool(remove)

    async def purge_expired(self, now: datetime) -> int:
        def purge() -> int:
            with Session(self._engine) as session, session.begin():
                result = session.execute(
                    delete(UserHistoryRow).where(
                        UserHistoryRow.expires_at <= _naive_utc(now)
                    )
                )
                return int(getattr(result, "rowcount", 0))

        return await run_in_threadpool(purge)


HISTORY: str = "user_history"
"""The Firestore collection of :class:`DocumentHistoryRepository`."""


def history_path(uid: str) -> str:
    """``user_history/<uid>``, percent-encoded like ``users/<uid>``."""
    return f"{HISTORY}/{quote(uid, safe='')}"


def _from_document(document: Document | None) -> HistoryRecord | None:
    if document is None:
        return None
    expires_at = document.get("expires_at")
    return HistoryRecord(
        copy_id=str(document["copy_id"]),
        items=load_items(document["items_json"]),
        stopped=bool(document.get("stopped", False)),
        expires_at=expires_at.astimezone(UTC)
        if isinstance(expires_at, datetime)
        else None,
    )


class DocumentHistoryRepository:
    """:class:`HistoryRepository` over the Firestore store's documents."""

    def __init__(self, documents: Documents) -> None:
        self._documents = documents

    async def get(self, uid: str, now: datetime) -> HistoryRecord | None:
        path = history_path(uid)
        found = (await self._documents.get_many([path])).get(path)
        return _alive(_from_document(found), now)

    async def update(
        self, uid: str, change: Change, now: datetime
    ) -> HistoryRecord | None:
        path = history_path(uid)

        async def body(transaction: Transaction) -> HistoryRecord | None:
            found = (await transaction.get_many([path])).get(path)
            current = _alive(_from_document(found), now)
            after = change(current)
            if after is None:
                return current
            transaction.set(
                path,
                {
                    "copy_id": after.copy_id,
                    "items_json": dump_items(after.items),
                    "stopped": after.stopped,
                    "expires_at": after.expires_at,
                },
            )
            return after

        return await self._transaction(body)

    async def delete(self, uid: str) -> None:
        path = history_path(uid)

        async def body(transaction: Transaction) -> None:
            transaction.delete(path)

        await self._transaction(body)

    async def purge_expired(self, now: datetime) -> int:
        """Nothing: the TTL policy on ``expires_at`` deletes them."""
        return 0

    async def _transaction[T](self, body: Callable[[Transaction], Awaitable[T]]) -> T:
        return await self._documents.transaction(body)


def history_repository_for(store: Store) -> HistoryRepository:
    """The history records beside ``store``'s data. Called once the store is
    open."""
    from app.store.firestore_store import FirestoreStore
    from app.store.sql import SqlStore

    if isinstance(store, SqlStore):
        return SqlHistoryRepository(store.engine)
    if isinstance(store, FirestoreStore):
        return DocumentHistoryRepository(store.documents)
    raise TypeError(f"no history records for {type(store).__name__}")
