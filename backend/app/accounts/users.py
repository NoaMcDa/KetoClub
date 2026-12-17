"""The signed-in contributors' own records (D50).

One row per Firebase uid, holding only what a contribution needs to be
shown: a nickname the user picked or none, whether their contributions
show as anonymous, and whether the owner marked them a trusted contributor
(D62: ``trusted_at``, set and cleared by hand on the admin page; a trusted
account's suggestions and menu replacements skip the review queue). No
email, no real name, no photo and no install id
(D24's rule still holds for the install id: it keys the rate limiter and
nothing else). Deleting an account deletes its row.

:class:`UserRepository` is the interface. :class:`SqlUserRepository` keeps
the rows in the ``user_accounts`` table, beside the server's other tables
(``app.db.Base``), on the SQL store; :class:`DocumentUserRepository` keeps
one ``users/{uid}`` document each on the Firestore store (D47), over the
same :class:`app.store.documents.Documents` seam, so the in-memory stand-in
tests it. :func:`user_repository_for` picks the one that matches the store.
"""

import hashlib
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Protocol
from urllib.parse import quote, unquote

from sqlalchemy import Boolean, DateTime, Engine, String, delete, func, select
from sqlalchemy.orm import Mapped, Session, mapped_column
from starlette.concurrency import run_in_threadpool

from app.db import Base
from app.store.base import Store
from app.store.documents import Document, Documents, Query, Transaction, Where

UID_MAX_LENGTH = 128
"""Firebase caps a uid at 128 characters."""

NICKNAME_MAX_LENGTH = 24
"""The longest nickname, in characters (``app.accounts.nickname``)."""


@dataclass(frozen=True)
class UserRecord:
    """One contributor: their uid, nickname (``None`` until picked),
    whether contributions show as anonymous, and when the record was made
    (UTC)."""

    uid: str
    nickname: str | None
    anonymous: bool
    created_at: datetime
    trusted_at: datetime | None = None
    """When the owner marked the account trusted (D62), or None."""

    @property
    def trusted(self) -> bool:
        """Whether the owner marked the account trusted (D62)."""
        return self.trusted_at is not None

    @property
    def handle(self) -> str:
        """The account's name on the admin page: :func:`account_handle`."""
        return account_handle(self.uid)


TRUSTED_LIST_LIMIT = 500
"""The most trusted accounts ``trusted_accounts`` lists."""


def account_handle(uid: str) -> str:
    """An opaque name for ``uid`` the admin page can send back (D62): 32
    hex characters of a SHA-256 of it. It is not the uid, which no answer
    carries, and a Firebase uid is too long and random to guess from it."""
    digest = hashlib.sha256(f"ketoclub-account:{uid}".encode()).hexdigest()
    return digest[:32]


class UserRepository(Protocol):
    """Reads and writes :class:`UserRecord` rows."""

    async def get(self, uid: str) -> UserRecord | None:
        """The record for ``uid``, or ``None``."""
        ...

    async def get_or_create(self, uid: str, now: datetime) -> UserRecord:
        """The record for ``uid``, made anonymous with no nickname at
        ``now`` when there is none yet."""
        ...

    async def save_profile(
        self, uid: str, nickname: str | None, anonymous: bool, now: datetime
    ) -> UserRecord:
        """Sets the nickname and the anonymous choice, making the record at
        ``now`` when there is none yet."""
        ...

    async def delete(self, uid: str) -> bool:
        """Deletes the record; whether there was one."""
        ...

    async def set_trusted(
        self, uid: str, trusted: bool, now: datetime
    ) -> UserRecord | None:
        """Marks (at ``now``) or un-marks the account trusted (D62); None
        when there is no record."""
        ...

    async def trusted_accounts(self) -> list[UserRecord]:
        """The trusted accounts, the longest trusted first, at most
        :data:`TRUSTED_LIST_LIMIT`."""
        ...


class UserAccount(Base):
    """A ``user_accounts`` row: see the module docstring."""

    __tablename__ = "user_accounts"

    uid: Mapped[str] = mapped_column(String(UID_MAX_LENGTH), primary_key=True)
    nickname: Mapped[str | None] = mapped_column(
        String(NICKNAME_MAX_LENGTH), nullable=True
    )
    anonymous: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    # Naive UTC, like the other tables' timestamps.
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    # D62: nullable with no default, so ``add_missing_columns`` adds it to
    # an older table.
    trusted_at: Mapped[datetime | None] = mapped_column(
        DateTime, nullable=True, index=True
    )


def _record(row: UserAccount) -> UserRecord:
    return UserRecord(
        uid=row.uid,
        nickname=row.nickname,
        anonymous=row.anonymous,
        created_at=row.created_at.replace(tzinfo=UTC),
        trusted_at=None
        if row.trusted_at is None
        else row.trusted_at.replace(tzinfo=UTC),
    )


def _naive_utc(now: datetime) -> datetime:
    return now.astimezone(UTC).replace(tzinfo=None)


class SqlUserRepository:
    """:class:`UserRepository` over SQLAlchemy, one session per call, run
    in a worker thread."""

    def __init__(self, engine: Engine) -> None:
        self._engine = engine

    async def get(self, uid: str) -> UserRecord | None:
        return await run_in_threadpool(self._get, uid)

    async def get_or_create(self, uid: str, now: datetime) -> UserRecord:
        return await run_in_threadpool(self._get_or_create, uid, now)

    async def save_profile(
        self, uid: str, nickname: str | None, anonymous: bool, now: datetime
    ) -> UserRecord:
        return await run_in_threadpool(
            self._save_profile, uid, nickname, anonymous, now
        )

    async def delete(self, uid: str) -> bool:
        return await run_in_threadpool(self._delete, uid)

    async def count(self) -> int:
        """How many records there are (for tests and the operator)."""
        return await run_in_threadpool(self._count)

    async def set_trusted(
        self, uid: str, trusted: bool, now: datetime
    ) -> UserRecord | None:
        return await run_in_threadpool(self._set_trusted, uid, trusted, now)

    async def trusted_accounts(self) -> list[UserRecord]:
        return await run_in_threadpool(self._trusted_accounts)

    def _set_trusted(self, uid: str, trusted: bool, now: datetime) -> UserRecord | None:
        with Session(self._engine) as session, session.begin():
            row = session.get(UserAccount, uid)
            if row is None:
                return None
            if not trusted:
                row.trusted_at = None
            elif row.trusted_at is None:
                row.trusted_at = _naive_utc(now)
            session.flush()
            return _record(row)

    def _trusted_accounts(self) -> list[UserRecord]:
        with Session(self._engine) as session:
            rows = session.scalars(
                select(UserAccount)
                .where(UserAccount.trusted_at.is_not(None))
                .order_by(UserAccount.trusted_at, UserAccount.uid)
                .limit(TRUSTED_LIST_LIMIT)
            )
            return [_record(row) for row in rows]

    def _get(self, uid: str) -> UserRecord | None:
        with Session(self._engine) as session:
            row = session.get(UserAccount, uid)
            return None if row is None else _record(row)

    def _get_or_create(self, uid: str, now: datetime) -> UserRecord:
        with Session(self._engine) as session, session.begin():
            row = session.get(UserAccount, uid)
            if row is None:
                row = UserAccount(
                    uid=uid, nickname=None, anonymous=True, created_at=_naive_utc(now)
                )
                session.add(row)
                session.flush()
            return _record(row)

    def _save_profile(
        self, uid: str, nickname: str | None, anonymous: bool, now: datetime
    ) -> UserRecord:
        with Session(self._engine) as session, session.begin():
            row = session.get(UserAccount, uid)
            if row is None:
                row = UserAccount(uid=uid, created_at=_naive_utc(now))
                session.add(row)
            row.nickname = nickname
            row.anonymous = anonymous
            session.flush()
            return _record(row)

    def _delete(self, uid: str) -> bool:
        with Session(self._engine) as session, session.begin():
            result = session.execute(delete(UserAccount).where(UserAccount.uid == uid))
            return bool(getattr(result, "rowcount", 0))

    def _count(self) -> int:
        with Session(self._engine) as session:
            return int(
                session.scalar(select(func.count()).select_from(UserAccount)) or 0
            )


USERS = "users"
"""The Firestore collection of :class:`DocumentUserRepository`."""


def user_path(uid: str) -> str:
    """The document of ``uid``: ``users/<uid>``, percent-encoded so a uid
    can never name another collection (Firebase's are alphanumeric)."""
    return f"{USERS}/{quote(uid, safe='')}"


def _from_document(uid: str, document: Document) -> UserRecord:
    nickname = document.get("nickname")
    created_at: datetime = document["created_at"]
    trusted_at = document.get("trusted_at")
    return UserRecord(
        uid=uid,
        nickname=nickname if isinstance(nickname, str) else None,
        anonymous=bool(document.get("anonymous", True)),
        created_at=created_at.astimezone(UTC),
        trusted_at=trusted_at.astimezone(UTC)
        if isinstance(trusted_at, datetime)
        else None,
    )


def _to_document(
    nickname: str | None,
    anonymous: bool,
    created_at: datetime,
    trusted_at: datetime | None = None,
) -> Document:
    return {
        "nickname": nickname,
        "anonymous": anonymous,
        "created_at": created_at.astimezone(UTC),
        # D62: ``trusted`` is what the list queries (equality only, no
        # composite index); ``trusted_at`` orders it.
        "trusted": trusted_at is not None,
        "trusted_at": None if trusted_at is None else trusted_at.astimezone(UTC),
    }


class DocumentUserRepository:
    """:class:`UserRepository` over the Firestore store's documents (D47):
    one ``users/{uid}`` document of ``nickname``, ``anonymous`` and
    ``created_at``. Only the backend reads or writes it (the rules deny
    every client), and each write is one transaction."""

    def __init__(self, documents: Documents) -> None:
        self._documents = documents

    async def get(self, uid: str) -> UserRecord | None:
        path = user_path(uid)
        found = (await self._documents.get_many([path])).get(path)
        return None if found is None else _from_document(uid, found)

    async def get_or_create(self, uid: str, now: datetime) -> UserRecord:
        path = user_path(uid)

        async def body(transaction: Transaction) -> UserRecord:
            found = (await transaction.get_many([path])).get(path)
            if found is not None:
                return _from_document(uid, found)
            document = _to_document(None, True, now)
            transaction.set(path, document)
            return _from_document(uid, document)

        return await self._documents.transaction(body)

    async def save_profile(
        self, uid: str, nickname: str | None, anonymous: bool, now: datetime
    ) -> UserRecord:
        path = user_path(uid)

        async def body(transaction: Transaction) -> UserRecord:
            found = (await transaction.get_many([path])).get(path)
            created_at: datetime = now if found is None else found["created_at"]
            trusted_at = None if found is None else found.get("trusted_at")
            document = _to_document(nickname, anonymous, created_at, trusted_at)
            transaction.set(path, document)
            return _from_document(uid, document)

        return await self._documents.transaction(body)

    async def delete(self, uid: str) -> bool:
        path = user_path(uid)

        async def body(transaction: Transaction) -> bool:
            found = (await transaction.get_many([path])).get(path)
            if found is None:
                return False
            transaction.delete(path)
            return True

        return await self._documents.transaction(body)

    async def set_trusted(
        self, uid: str, trusted: bool, now: datetime
    ) -> UserRecord | None:
        path = user_path(uid)

        async def body(transaction: Transaction) -> UserRecord | None:
            found = (await transaction.get_many([path])).get(path)
            if found is None:
                return None
            current = _from_document(uid, found)
            trusted_at = (current.trusted_at or now) if trusted else None
            document = _to_document(
                current.nickname, current.anonymous, current.created_at, trusted_at
            )
            transaction.set(path, document)
            return _from_document(uid, document)

        return await self._documents.transaction(body)

    async def trusted_accounts(self) -> list[UserRecord]:
        query = Query(
            USERS, limit=TRUSTED_LIST_LIMIT, where=(Where("trusted", "==", True),)
        )
        page = await self._documents.query(query)
        records = [
            _from_document(unquote(path.rsplit("/", 1)[1]), document)
            for path, document in page.documents
        ]
        records.sort(
            key=lambda record: (record.trusted_at or record.created_at, record.uid)
        )
        return records


def user_repository_for(store: Store) -> UserRepository:
    """The contributors' records beside ``store``'s data: the
    ``user_accounts`` table on the SQL store, ``users/{uid}`` documents on
    the Firestore store. Called once the store is open (the SQL engine
    exists only then)."""
    from app.store.firestore_store import FirestoreStore
    from app.store.sql import SqlStore

    if isinstance(store, SqlStore):
        return SqlUserRepository(store.engine)
    if isinstance(store, FirestoreStore):
        return DocumentUserRepository(store.documents)
    raise TypeError(f"no user records for {type(store).__name__}")
