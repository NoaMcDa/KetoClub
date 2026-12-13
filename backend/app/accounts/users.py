"""The signed-in contributors' own records (D50).

One row per Firebase uid, holding only what a contribution needs to be
shown: a nickname the user picked or none, and whether their contributions
show as anonymous. No email, no real name, no photo and no install id
(D24's rule still holds for the install id: it keys the rate limiter and
nothing else). Deleting an account deletes its row.

:class:`UserRepository` is the interface; :class:`SqlUserRepository` keeps
the rows in the ``user_accounts`` table, beside the server's other tables
(``app.db.Base``). A Firestore implementation (``users/{uid}``, D47's store
layer) follows once that layer lands; the interface is kept to these four
methods so it can.
"""

from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Protocol

from sqlalchemy import Boolean, DateTime, Engine, String, delete, func, select
from sqlalchemy.orm import Mapped, Session, mapped_column

from app.db import Base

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


class UserRepository(Protocol):
    """Reads and writes :class:`UserRecord` rows. Every method blocks."""

    def get(self, uid: str) -> UserRecord | None:
        """The record for ``uid``, or ``None``."""
        ...

    def get_or_create(self, uid: str, now: datetime) -> UserRecord:
        """The record for ``uid``, made anonymous with no nickname at
        ``now`` when there is none yet."""
        ...

    def save_profile(
        self, uid: str, nickname: str | None, anonymous: bool, now: datetime
    ) -> UserRecord:
        """Sets the nickname and the anonymous choice, making the record at
        ``now`` when there is none yet."""
        ...

    def delete(self, uid: str) -> bool:
        """Deletes the record; whether there was one."""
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


def _record(row: UserAccount) -> UserRecord:
    return UserRecord(
        uid=row.uid,
        nickname=row.nickname,
        anonymous=row.anonymous,
        created_at=row.created_at.replace(tzinfo=UTC),
    )


def _naive_utc(now: datetime) -> datetime:
    return now.astimezone(UTC).replace(tzinfo=None)


class SqlUserRepository:
    """:class:`UserRepository` over SQLAlchemy, one session per call."""

    def __init__(self, engine: Engine) -> None:
        self._engine = engine

    def get(self, uid: str) -> UserRecord | None:
        with Session(self._engine) as session:
            row = session.get(UserAccount, uid)
            return None if row is None else _record(row)

    def get_or_create(self, uid: str, now: datetime) -> UserRecord:
        with Session(self._engine) as session, session.begin():
            row = session.get(UserAccount, uid)
            if row is None:
                row = UserAccount(
                    uid=uid, nickname=None, anonymous=True, created_at=_naive_utc(now)
                )
                session.add(row)
                session.flush()
            return _record(row)

    def save_profile(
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

    def delete(self, uid: str) -> bool:
        with Session(self._engine) as session, session.begin():
            result = session.execute(delete(UserAccount).where(UserAccount.uid == uid))
            return bool(getattr(result, "rowcount", 0))

    def count(self) -> int:
        """How many records there are (for tests and the operator)."""
        with Session(self._engine) as session:
            return int(
                session.scalar(select(func.count()).select_from(UserAccount)) or 0
            )
