"""How many new menus a signed-in account may still open, and the pass that
raises it (D97, D105).

A **new menu** is one the paid model has to read. An account may open
:data:`TASTE_MENUS` of them in all, or, with a pass, :data:`PASS_MENUS` in
each :data:`PERIOD_DAYS` days of it, counted from the day the pass was
opened by the date in Israel. This is a part of the product and not one of
the five protective limits (D74), and it counts an account, never an install.

**Take, then finish.** :meth:`PassRepository.take` holds one place before the
model is asked, in one transaction, so requests running at once cannot pass
the limit together. :meth:`PassRepository.finish` then counts it, or gives it
back when no answer came. A place whose request died is free again after
:data:`HOLD_SECONDS`, so a failure is never counted.

**What is kept.** For an account: how many, the pass's dates and the mark of
the code that opened it (:class:`Allowance`). Never which menus. For a code:
its one-way mark, what it opens and when it was used. Its record names nobody,
but while the account exists the account holds the same mark, so the two can be
linked. The code itself is in no store and no log.

:class:`SqlPassRepository` and :class:`DocumentPassRepository` keep the same
two documents; :func:`pass_repository_for` picks the one of the store (D47).
"""

import hashlib
import json
import secrets
import threading
from collections.abc import Callable, Mapping
from dataclasses import dataclass, field, replace
from datetime import UTC, date, datetime, time, timedelta
from typing import Any, Final, Literal, Protocol, cast, get_args
from urllib.parse import quote
from zoneinfo import ZoneInfo

from sqlalchemy import (
    CursorResult,
    DateTime,
    Engine,
    Integer,
    String,
    Text,
    delete,
    update,
)
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Mapped, Session, mapped_column
from starlette.concurrency import run_in_threadpool

from app.accounts.users import UID_MAX_LENGTH
from app.db import Base
from app.store.base import Store
from app.store.documents import Document, Documents, Transaction

TASTE_MENUS: Final = 2
"""New menus an account may open with no pass, in all (the owner, D97)."""

PASS_MENUS: Final = 30
"""New menus in each period of a pass. A proposal: the owner decided that
there is a limit and has not set it, so it needs a yes before a pass is sold."""

PERIOD_DAYS: Final = 30
"""The days of one period of a pass."""

PassKind = Literal["days30", "year"]
"""What a code opens."""

PASS_DAYS: Final[Mapping[PassKind, int]] = {"days30": 30, "year": 365}
"""How long each kind of pass lasts."""

CODE_DAYS: Final = 365
"""How long a code that nobody used can still be used."""

HOLD_SECONDS: Final = 300
"""How long a place is held for a request that never finished: past the
longest a menu's facts may take."""

ISRAEL: Final = ZoneInfo("Asia/Jerusalem")

_CODE_LETTERS: Final = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"
"""No 0, O, 1, I or L: a person copies a code by hand."""

_CODE_LENGTH: Final = 12
"""31 letters to the 12th: too many to guess."""

CODE_MAX_LENGTH: Final = 40
"""The longest text read as a code, its dashes and spaces included."""


# --- codes --------------------------------------------------------------------


def new_code() -> str:
    """A fresh code, ``XXXX-XXXX-XXXX``."""
    letters = "".join(secrets.choice(_CODE_LETTERS) for _ in range(_CODE_LENGTH))
    return "-".join(letters[at : at + 4] for at in range(0, _CODE_LENGTH, 4))


def code_mark(typed: str) -> str | None:
    """The one-way mark a code is kept under, however it was typed; None for
    what cannot be a code."""
    letters = "".join(c for c in typed.upper() if c not in "- \t\r\n\u200e\u200f")
    if len(letters) != _CODE_LENGTH or not set(letters) <= set(_CODE_LETTERS):
        return None
    return hashlib.sha256(f"komeet-pass:{letters}".encode()).hexdigest()


CodeProblem = Literal["passCodeUnknown", "passCodeUsed", "passCodeEnded"]
"""Why a code opened nothing."""


@dataclass(frozen=True, slots=True)
class PassCode:
    """One code as the store keeps it."""

    kind: PassKind
    ends_at: datetime
    """After this an unused code opens nothing."""
    used_at: datetime | None = None

    def problem(self, now: datetime) -> CodeProblem | None:
        """Why it cannot be used at ``now``."""
        if self.used_at is not None:
            return "passCodeUsed"
        return "passCodeEnded" if now >= self.ends_at else None


# --- an account's count -------------------------------------------------------

Refusal = Literal["tasteSpent", "passSpent"]
"""Why an account may not open a new menu now."""


@dataclass(frozen=True, slots=True)
class Hold:
    """One place held for a menu that is being read."""

    id: str
    until: float
    """A POSIX time."""
    period: int | None
    """The pass's period it counts in; None for the taste."""


@dataclass(frozen=True, slots=True)
class Left:
    """What an account may still open."""

    limit: int
    left: int
    pass_until: date | None = None
    """The last day of the pass, by the date in Israel; None with no pass."""
    again_on: date | None = None
    """The day the pass's next period begins; None when there is none."""


@dataclass(frozen=True, slots=True)
class Allowance:
    """An account's count and pass."""

    taste_used: int = 0
    pass_from: date | None = None
    pass_days: int = 0
    period: int = 0
    """The period that :attr:`period_used` counts."""
    period_used: int = 0
    code: str | None = None
    """The mark of the last code, so that sending it again is no failure."""
    holds: tuple[Hold, ...] = field(default=())

    @property
    def pass_end(self) -> date | None:
        """The first day without the pass; None when there never was one."""
        if self.pass_from is None:
            return None
        return self.pass_from + timedelta(days=self.pass_days)

    def period_on(self, today: date) -> int | None:
        """The pass's period on ``today``, or None with no pass that day. The
        last one takes the days left over, so a year is 12 and not 13."""
        end = self.pass_end
        if self.pass_from is None or end is None or today >= end:
            return None
        last = max(1, self.pass_days // PERIOD_DAYS) - 1
        return max(0, min((today - self.pass_from).days // PERIOD_DAYS, last))

    def left(self, now: datetime) -> Left:
        """What may still be opened at ``now``; a held place is not."""
        today = israel_date(now)
        period = self.period_on(today)
        held = sum(h.period == period and h.until > now.timestamp() for h in self.holds)
        if period is None or self.pass_from is None:
            left = max(0, TASTE_MENUS - self.taste_used - held)
            return Left(TASTE_MENUS, left)
        used = self.period_used if self.period == period else 0
        begins = self.pass_from + timedelta(days=(period + 1) * PERIOD_DAYS)
        end = self.pass_from + timedelta(days=self.pass_days)
        return Left(
            PASS_MENUS,
            max(0, PASS_MENUS - used - held),
            pass_until=end - timedelta(days=1),
            again_on=begins if self.period_on(begins) == period + 1 else None,
        )

    def taken(self, hold_id: str, now: datetime) -> "Allowance | Refusal":
        """With one place held, or why there is none."""
        period = self.period_on(israel_date(now))
        if self.left(now).left < 1:
            return "tasteSpent" if period is None else "passSpent"
        until = now.timestamp() + HOLD_SECONDS
        live = tuple(h for h in self.holds if h.until > now.timestamp())
        return replace(self, holds=(*live, Hold(hold_id, until, period)))

    def finished(self, hold: Hold, *, counted: bool) -> "Allowance":
        """With ``hold`` given back, and counted where it was held."""
        after = replace(self, holds=tuple(h for h in self.holds if h.id != hold.id))
        if not counted:
            return after
        if hold.period is None:
            return replace(after, taste_used=self.taste_used + 1)
        if hold.period < self.period:
            return after
        used = self.period_used if self.period == hold.period else 0
        return replace(after, period=hold.period, period_used=used + 1)

    def opened(self, kind: PassKind, mark: str, now: datetime) -> "Allowance":
        """With a pass of ``kind``: from today, or added to the end of the one
        that is open. One whose last menus are used up has nothing left to add
        to, so the new one begins today."""
        today = israel_date(now)
        days = PASS_DAYS[kind]
        now_left = self.left(now)
        worn = now_left.left < 1 and now_left.again_on is None
        if self.period_on(today) is not None and not worn:
            return replace(self, pass_days=self.pass_days + days, code=mark)
        return replace(
            self,
            pass_from=today,
            pass_days=days,
            period=0,
            period_used=0,
            code=mark,
            holds=tuple(h for h in self.holds if h.period is None),
        )


def israel_date(now: datetime) -> date:
    """The date in Israel at ``now``."""
    return now.astimezone(ISRAEL).date()


def allowance_json(allowance: Allowance) -> dict[str, Any]:
    """``allowance`` as both stores keep it."""
    began = allowance.pass_from
    return {
        "taste_used": allowance.taste_used,
        "pass_from": None if began is None else began.isoformat(),
        "pass_days": allowance.pass_days,
        "period": allowance.period,
        "period_used": allowance.period_used,
        "code": allowance.code,
        "holds": [
            {"id": h.id, "until": h.until, "period": h.period} for h in allowance.holds
        ],
    }


def allowance_from(value: Mapping[str, Any]) -> Allowance:
    """The :class:`Allowance` that :func:`allowance_json` wrote."""
    began = value["pass_from"]
    return Allowance(
        taste_used=value["taste_used"],
        pass_from=None if began is None else date.fromisoformat(began),
        pass_days=value["pass_days"],
        period=value["period"],
        period_used=value["period_used"],
        code=value["code"],
        holds=tuple(Hold(h["id"], h["until"], h["period"]) for h in value["holds"]),
    )


# --- the repository -----------------------------------------------------------


@dataclass(frozen=True, slots=True)
class Taken:
    """A place held, for :meth:`PassRepository.finish`."""

    hold: Hold

    @property
    def with_pass(self) -> bool:
        """Whether a pass pays for it."""
        return self.hold.period is not None


@dataclass(frozen=True, slots=True)
class Refused:
    """No place, and what the account has."""

    reason: Refusal
    left: Left


class PassRepository(Protocol):
    """The accounts' counts and passes, and the codes that open them."""

    async def read(self, uid: str) -> Allowance:
        """The account's count; a fresh one when nothing is kept."""
        ...

    async def pass_ends_at(self, uid: str) -> datetime | None:
        """The moment the account's pass ends or ended; None when it never
        had one."""
        ...

    async def take(self, uid: str, now: datetime) -> Taken | Refused:
        """Holds a place for one new menu."""
        ...

    async def finish(self, uid: str, taken: Taken, *, counted: bool) -> None:
        """Gives the place back, and counts it when the menu was answered.
        Nothing for an account deleted meanwhile."""
        ...

    async def make_code(self, kind: PassKind, now: datetime) -> str:
        """A new code, told once and kept only as its mark."""
        ...

    async def check_code(self, mark: str, now: datetime) -> CodeProblem | None:
        """Why the code cannot be used, read without changing anything."""
        ...

    async def open_pass(
        self, uid: str, mark: str, now: datetime
    ) -> Allowance | CodeProblem:
        """Uses the code for the account, in one transaction. The account's
        own last code again changes nothing and is no problem."""
        ...

    async def delete(self, uid: str) -> bool:
        """Deletes the account's count and pass; whether there were any."""
        ...


def _ends_at(allowance: Allowance) -> datetime | None:
    end = allowance.pass_end
    return None if end is None else datetime.combine(end, time(), ISRAEL)


def _fresh_code(kind: PassKind, now: datetime) -> tuple[str, str, PassCode]:
    """A code, its mark and what is kept of it."""
    code = new_code()
    mark = code_mark(code)
    assert mark is not None
    return code, mark, PassCode(kind, now + timedelta(days=CODE_DAYS))


def _opened(
    account: Allowance, code: PassCode | None, mark: str, now: datetime
) -> Allowance | CodeProblem:
    """:meth:`PassRepository.open_pass`'s decision, from what was read."""
    if account.code == mark:
        return account
    if code is None:
        return "passCodeUnknown"
    return code.problem(now) or account.opened(code.kind, mark, now)


def _kind(value: Any) -> PassKind:
    if value not in get_args(PassKind):
        raise ValueError("unknown kind of pass")
    return cast(PassKind, value)


class AccountAllowance(Base):
    """An ``account_allowances`` row: :func:`allowance_json` as text."""

    __tablename__ = "account_allowances"

    uid: Mapped[str] = mapped_column(String(UID_MAX_LENGTH), primary_key=True)
    version: Mapped[int] = mapped_column(Integer, nullable=False)
    allowance_json: Mapped[str] = mapped_column(Text, nullable=False)


class PassCodeRow(Base):
    """A ``pass_codes`` row, by the code's mark. Times are naive UTC."""

    __tablename__ = "pass_codes"

    mark: Mapped[str] = mapped_column(String(64), primary_key=True)
    kind: Mapped[str] = mapped_column(String(16), nullable=False)
    ends_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    used_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)


def _naive(moment: datetime) -> datetime:
    return moment.astimezone(UTC).replace(tzinfo=None)


class SqlPassRepository:
    """:class:`PassRepository` over SQLAlchemy. A change is written only if
    nobody else wrote since it was read, and is else tried again."""

    MAX_TRIES: Final = 100

    def __init__(self, engine: Engine) -> None:
        self._engine = engine
        # An in-memory SQLite is one connection for every thread.
        self._lock = threading.Lock()

    async def read(self, uid: str) -> Allowance:
        def _read() -> Allowance:
            with self._lock, Session(self._engine) as session:
                return self._row(session, uid)[0]

        return await run_in_threadpool(_read)

    async def pass_ends_at(self, uid: str) -> datetime | None:
        return _ends_at(await self.read(uid))

    async def take(self, uid: str, now: datetime) -> Taken | Refused:
        hold_id = secrets.token_hex(8)

        def step(
            _session: Session, before: Allowance, _kept: bool
        ) -> tuple[Allowance, Taken | Refused]:
            return _take(before, hold_id, now)

        return await run_in_threadpool(self._change, uid, step)

    async def finish(self, uid: str, taken: Taken, *, counted: bool) -> None:
        def step(
            _session: Session, before: Allowance, kept: bool
        ) -> tuple[Allowance, None]:
            if not kept:
                return before, None
            return before.finished(taken.hold, counted=counted), None

        await run_in_threadpool(self._change, uid, step)

    async def make_code(self, kind: PassKind, now: datetime) -> str:
        code, mark, kept = _fresh_code(kind, now)

        def _add() -> None:
            with self._lock, Session(self._engine) as session, session.begin():
                session.add(
                    PassCodeRow(mark=mark, kind=kind, ends_at=_naive(kept.ends_at))
                )

        await run_in_threadpool(_add)
        return code

    async def check_code(self, mark: str, now: datetime) -> CodeProblem | None:
        def _check() -> CodeProblem | None:
            with self._lock, Session(self._engine) as session:
                code = self._code(session, mark)
                return "passCodeUnknown" if code is None else code.problem(now)

        return await run_in_threadpool(_check)

    async def open_pass(
        self, uid: str, mark: str, now: datetime
    ) -> Allowance | CodeProblem:
        def step(
            session: Session, before: Allowance, _kept: bool
        ) -> tuple[Allowance, Allowance | CodeProblem]:
            after = _opened(before, self._code(session, mark), mark, now)
            if isinstance(after, str):
                return before, after
            if after != before:
                used = session.execute(
                    update(PassCodeRow)
                    .where(PassCodeRow.mark == mark, PassCodeRow.used_at.is_(None))
                    .values(used_at=_naive(now))
                    .execution_options(synchronize_session=False)
                )
                if cast(CursorResult[Any], used).rowcount != 1:
                    return before, "passCodeUsed"
            return after, after

        return await run_in_threadpool(self._change, uid, step)

    async def delete(self, uid: str) -> bool:
        def _delete() -> bool:
            with self._lock, Session(self._engine) as session, session.begin():
                gone = session.execute(
                    delete(AccountAllowance).where(AccountAllowance.uid == uid)
                )
                return cast(CursorResult[Any], gone).rowcount > 0

        return await run_in_threadpool(_delete)

    @staticmethod
    def _row(session: Session, uid: str) -> tuple[Allowance, int | None]:
        row = session.get(AccountAllowance, uid)
        if row is None:
            return Allowance(), None
        return allowance_from(json.loads(row.allowance_json)), row.version

    @staticmethod
    def _code(session: Session, mark: str) -> PassCode | None:
        row = session.get(PassCodeRow, mark)
        if row is None:
            return None
        return PassCode(
            _kind(row.kind),
            row.ends_at.replace(tzinfo=UTC),
            None if row.used_at is None else row.used_at.replace(tzinfo=UTC),
        )

    def _change[T](
        self,
        uid: str,
        step: Callable[[Session, Allowance, bool], tuple[Allowance, T]],
    ) -> T:
        for _ in range(self.MAX_TRIES):
            with self._lock, Session(self._engine) as session:
                before, version = self._row(session, uid)
                after, result = step(session, before, version is not None)
                if after == before or self._written(session, uid, after, version):
                    return result
        raise RuntimeError("account_allowances is too contended")

    @staticmethod
    def _written(
        session: Session, uid: str, after: Allowance, version: int | None
    ) -> bool:
        text = json.dumps(allowance_json(after), separators=(",", ":"))
        if version is None:
            session.add(AccountAllowance(uid=uid, version=1, allowance_json=text))
            try:
                session.commit()
            except IntegrityError:
                return False
            return True
        changed = session.execute(
            update(AccountAllowance)
            .where(AccountAllowance.uid == uid, AccountAllowance.version == version)
            .values(version=version + 1, allowance_json=text)
            .execution_options(synchronize_session=False)
        )
        if cast(CursorResult[Any], changed).rowcount != 1:
            session.rollback()
            return False
        session.commit()
        return True


def _take(
    before: Allowance, hold_id: str, now: datetime
) -> tuple[Allowance, Taken | Refused]:
    after = before.taken(hold_id, now)
    if isinstance(after, str):
        return before, Refused(after, before.left(now))
    return after, Taken(after.holds[-1])


ALLOWANCES = "account_allowances"
"""The Firestore collection of the accounts' counts, by uid."""

PASS_CODES = "pass_codes"
"""The Firestore collection of the codes, by mark."""


def allowance_path(uid: str) -> str:
    """The document of ``uid``, encoded as ``users/<uid>`` is."""
    return f"{ALLOWANCES}/{quote(uid, safe='')}"


def _code_from(document: Document | None) -> PassCode | None:
    if document is None:
        return None
    return PassCode(_kind(document["kind"]), document["ends_at"], document["used_at"])


class DocumentPassRepository:
    """:class:`PassRepository` over the Firestore store's documents, each
    change one transaction."""

    def __init__(self, documents: Documents) -> None:
        self._documents = documents

    async def read(self, uid: str) -> Allowance:
        path = allowance_path(uid)
        found = (await self._documents.get_many([path]))[path]
        return Allowance() if found is None else allowance_from(found)

    async def pass_ends_at(self, uid: str) -> datetime | None:
        return _ends_at(await self.read(uid))

    async def take(self, uid: str, now: datetime) -> Taken | Refused:
        path = allowance_path(uid)
        hold_id = secrets.token_hex(8)

        async def body(transaction: Transaction) -> Taken | Refused:
            found = (await transaction.get_many([path]))[path]
            before = Allowance() if found is None else allowance_from(found)
            after, result = _take(before, hold_id, now)
            if after != before:
                transaction.set(path, allowance_json(after))
            return result

        return await self._documents.transaction(body)

    async def finish(self, uid: str, taken: Taken, *, counted: bool) -> None:
        path = allowance_path(uid)

        async def body(transaction: Transaction) -> None:
            found = (await transaction.get_many([path]))[path]
            if found is not None:
                after = allowance_from(found).finished(taken.hold, counted=counted)
                transaction.set(path, allowance_json(after))

        await self._documents.transaction(body)

    async def make_code(self, kind: PassKind, now: datetime) -> str:
        code, mark, kept = _fresh_code(kind, now)
        await self._documents.set(
            f"{PASS_CODES}/{mark}",
            {"kind": kept.kind, "ends_at": kept.ends_at, "used_at": None},
        )
        return code

    async def check_code(self, mark: str, now: datetime) -> CodeProblem | None:
        path = f"{PASS_CODES}/{mark}"
        code = _code_from((await self._documents.get_many([path]))[path])
        return "passCodeUnknown" if code is None else code.problem(now)

    async def open_pass(
        self, uid: str, mark: str, now: datetime
    ) -> Allowance | CodeProblem:
        path = allowance_path(uid)
        code_path = f"{PASS_CODES}/{mark}"

        async def body(transaction: Transaction) -> Allowance | CodeProblem:
            found = await transaction.get_many([path, code_path])
            account, code = found[path], found[code_path]
            before = Allowance() if account is None else allowance_from(account)
            after = _opened(before, _code_from(code), mark, now)
            if not isinstance(after, str) and after != before and code is not None:
                transaction.set(path, allowance_json(after))
                transaction.set(code_path, {**code, "used_at": now})
            return after

        return await self._documents.transaction(body)

    async def delete(self, uid: str) -> bool:
        path = allowance_path(uid)

        async def body(transaction: Transaction) -> bool:
            if (await transaction.get_many([path]))[path] is None:
                return False
            transaction.delete(path)
            return True

        return await self._documents.transaction(body)


def pass_repository_for(store: Store) -> PassRepository:
    """The counts and passes beside ``store``'s data, once it is open."""
    from app.store.firestore_store import FirestoreStore
    from app.store.sql import SqlStore

    if isinstance(store, SqlStore):
        return SqlPassRepository(store.engine)
    if isinstance(store, FirestoreStore):
        return DocumentPassRepository(store.documents)
    raise TypeError(f"no passes for {type(store).__name__}")
