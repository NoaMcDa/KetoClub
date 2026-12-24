"""Contributions and the review queue (#660): records, one interface, two
stores.

A **contribution** is anything a diner sends that others could see or that
changes what others see: a restaurant report today, suggested changes
(#662) and kitchen tips (#661) next. Every one starts ``pending`` and is
invisible to everyone but the operator until approved. Its life:

==============  =======================================  ===================
action          from                                     to
==============  =======================================  ===================
``approve``     ``pending``                              ``approved``
``reject``      ``pending``                              ``rejected``
``remove``      ``pending`` or ``approved``              ``removed``
``edit``        ``pending`` or ``approved``              (unchanged)
a report        ``approved`` (or ``pending``)            (see below)
==============  =======================================  ===================

**A report on a shown contribution** (D63, the owner's decision of
2026-12-17) puts it in the queue either way, and how depends on who sent
it. From a trusted contributor (D62) it hides the contribution at once: it
is ``pending`` again, at the back of the line, until the operator decides
once more. From anyone else it stays ``approved`` and shown, ``flagged``,
at the back of the line: the operator keeps it (``approve``, which clears
the flag) or takes it down (``reject`` or ``remove``). A report on a
pending contribution only counts. Every action that sets a status clears
the flag; an edit keeps it.

A **restaurant report** is itself a contribution, one per restaurant
(:func:`restaurant_report_id`): the first report opens it, later ones add
to its count while it waits, and a report after it was decided reopens it. The
restaurant stays on the map while its report waits (a diner's report alone
never hides one); approving the report takes it down (the route does that,
``app.routers.moderation_admin``).

A **dish report** (#543, D103) works the same way, one per dish
(``app.moderation.dish_reports``), and approving it changes nothing on the
map: it records that the verdict was wrong.

**Every action is logged** in the same transaction as the change it
records (:class:`LogEntry`): what was done, from which status to which, the
operator's note, and for an edit the names of the fields that changed. The
log holds no content, so it keeps nothing a deleted account wrote, and no
uid, install id or address.

**Who wrote it.** ``author_uid`` is the signed-in contributor's Firebase
uid (D50) or None (a report is anonymous). It is never in a response or a
log line: answers name the author by the nickname they chose, or not at
all. ``unname_author`` keeps a deleted account's contributions and
removes their author (the owner's decision of 2026-12-16, D50/D58): with
no ``author_uid`` they read as anonymous, and no nickname can reach them.

:class:`ContributionRepository` is the interface.
:class:`SqlContributionRepository` keeps the ``contributions`` and
``moderation_log`` tables on the SQL store; :class:`DocumentContributionRepository`
keeps ``contributions/{id}`` and ``moderation_log/{id}`` documents on the
Firestore store, over the same :class:`app.store.documents.Documents` seam,
so the in-memory stand-in tests it. :func:`contribution_repository_for`
picks the one that matches the store.

**Deleting for good.** Nothing expires by itself. The operator's
``POST /v1/admin/deletions`` finds rejected suggestions and handled reports
from before a day (:func:`settled`), or one person's contributions, and
:meth:`ContributionRepository.erase` deletes each with its payload and its
log entries.

**A payload apart.** What only a decision needs, a waiting menu and its
analysis (up to about 1 MiB), is the contribution's *payload*: kept beside
it (``contribution_payloads``) and read by :meth:`ContributionRepository.payload`
alone, never by the queue (#771).

**Firestore's reads.** No query needs a composite index
(``deploy/cloud-run/firestore_setup.sh`` applies none): the queue is ordered
by one field, ``waiting_since`` (when it joined the queue; null once it is
out of it), so it costs one read per item answered and starts with the
longest waiting however many wait. A restaurant's approved contributions
and a person's own are equality queries of at most :data:`_QUERY_CAP`
documents, put in order here. The log is ordered by ``order_key``, the
negated time, because the seam's queries only ascend. ``content`` and
``report_reasons`` are left out of indexing
(``deploy/cloud-run/firestore.indexes.json``).
"""

import hashlib
import itertools
import json
import time
import uuid
from collections.abc import AsyncIterator, Callable, Mapping, Sequence
from dataclasses import dataclass, field, replace
from datetime import UTC, datetime, timedelta
from typing import Any, Final, Literal, Protocol, get_args

from sqlalchemy import (
    Boolean,
    DateTime,
    Engine,
    Integer,
    String,
    Text,
    and_,
    delete,
    or_,
    select,
    update,
)
from sqlalchemy.orm import Mapped, Session, mapped_column
from starlette.concurrency import run_in_threadpool

from app.db import Base
from app.store.base import Store, restaurant_id, utc
from app.store.documents import Document, Documents, Query, Transaction, Where

ContributionStatus = Literal["pending", "approved", "rejected", "removed"]
"""Where a contribution stands (module docstring)."""

STATUSES: Final[tuple[str, ...]] = get_args(ContributionStatus)

ReviewAction = Literal["approve", "reject", "remove", "edit"]
"""What the operator can do to a contribution."""

REVIEW_ACTIONS: Final[tuple[str, ...]] = get_args(ReviewAction)

LogAction = Literal[
    "submitted", "reported", "approved", "rejected", "removed", "edited"
]
"""What a :class:`LogEntry` records."""

ReportReason = Literal["incorrect", "closed", "offensive", "spam", "other"]
"""Why a diner reported something: wrong (the place, the menu, the words),
the restaurant closed, offensive, spam or advertising, or something else."""

REPORT_REASONS: Final[tuple[str, ...]] = get_args(ReportReason)

RESTAURANT_REPORT: Final = "restaurantReport"
"""The kind of a restaurant's report: one per restaurant, never shown."""

DISH_REPORT: Final = "dishReport"
"""The kind of a report that a dish was marked wrong (D103): one per dish,
never shown."""

REPORT_KINDS: Final = frozenset({RESTAURANT_REPORT, DISH_REPORT})
"""The kinds that are reports themselves: no diner ever sees one, even
approved, and no one can report one."""

MENU_REPLACEMENT: Final = "menuReplacement"
"""The kind of an upload that would replace the menu of a restaurant
already on the map (D62): it waits here, and the menu on the map stays,
until the operator approves it. Its content is a summary (``venue_name``,
``dish_count``); its payload is the upload itself (``upload``) and the
server's own analysis of it (``analysis``, D55, or null). It cannot be
edited."""

MAX_WAITING_REPLACEMENTS: Final = 20
"""The most menu replacements one account may have waiting at once, so one
person cannot bury the operator's queue (#771)."""

REVIEW_HOURS: Final = 48
"""The owner reviews within 48 hours (#649): a queue item is due then."""

NOTE_MAX_LENGTH: Final = 300
"""The longest operator note."""

_FROM: Final[dict[str, frozenset[str]]] = {
    "approve": frozenset({"pending"}),
    "reject": frozenset({"pending"}),
    "remove": frozenset({"pending", "approved"}),
    "edit": frozenset({"pending", "approved"}),
}
_TO: Final[dict[str, str | None]] = {
    "approve": "approved",
    "reject": "rejected",
    "remove": "removed",
    "edit": None,
}
_LOGGED: Final[dict[str, LogAction]] = {
    "approve": "approved",
    "reject": "rejected",
    "remove": "removed",
    "edit": "edited",
}


@dataclass(frozen=True, slots=True)
class Target:
    """The stored menu a contribution is about, as ``/v1/restaurants``
    names it: its source and its key there."""

    source: str
    platform_id: str

    @property
    def restaurant_id(self) -> str:
        """The restaurant it belongs to (``app.store.base.restaurant_id``):
        a place's menus under two sources are one restaurant."""
        return restaurant_id(self.source, self.platform_id)


@dataclass(frozen=True, slots=True)
class Contribution:
    """One contribution and where it stands (module docstring).

    ``queued_at`` is when it last joined the queue: its submission, or the
    report that sent it back. ``reviewed_at`` is the operator's last
    approval, rejection or removal.
    """

    id: str
    kind: str
    status: str
    author_uid: str | None
    target: Target | None
    content: dict[str, Any]
    reports: int
    report_reasons: dict[str, int]
    created_at: datetime
    queued_at: datetime
    updated_at: datetime
    reviewed_at: datetime | None = None
    flagged: bool = False
    """Approved, shown, and reported by someone the owner has not marked
    trusted: in the queue while it stays on show (D63)."""

    @property
    def waiting(self) -> bool:
        """Whether it is in the queue: pending, or shown and flagged."""
        return self.status == "pending" or (self.status == "approved" and self.flagged)

    def due_at(self, hours: int = REVIEW_HOURS) -> datetime:
        """When the operator should have decided: ``hours`` after it joined
        the queue."""
        return self.queued_at + timedelta(hours=hours)


@dataclass(frozen=True, slots=True)
class LogEntry:
    """One logged action (module docstring). ``changed`` names the content
    fields an edit changed; it is empty for every other action."""

    id: str
    contribution_id: str
    kind: str
    action: str
    from_status: str | None
    to_status: str
    at: datetime
    note: str | None = None
    changed: tuple[str, ...] = field(default=())


class InvalidTransition(Exception):
    """The action does not apply to the contribution's status (the table in
    the module docstring). Nothing was written."""

    def __init__(self, action: str, status: str) -> None:
        super().__init__(f"{action} does not apply to a {status} contribution")
        self.action = action
        self.status = status


def restaurant_report_id(target: Target) -> str:
    """The one report item of ``target``'s restaurant: the same for every
    report of it, under every source, so they gather in one queue item."""
    digest = hashlib.sha256(target.restaurant_id.encode("utf-8")).hexdigest()
    return f"report_{digest[:40]}"


def new_id() -> str:
    """A fresh contribution id: 32 random hex characters."""
    return uuid.uuid4().hex


_LOG_SEQUENCE = itertools.count()


def new_log_id() -> str:
    """A fresh log entry id, 32 hex characters that sort in the order this
    process wrote them: the time in microseconds, a counter, then random
    ones. Entries written in the same microsecond (a coarse clock) still
    read back in order."""
    micros = time.time_ns() // 1000
    sequence = next(_LOG_SEQUENCE) % 0x1_0000_0000
    return f"{micros:016x}{sequence:08x}{uuid.uuid4().hex[:8]}"


def changed_fields(
    before: Mapping[str, Any], after: Mapping[str, Any]
) -> tuple[str, ...]:
    """The keys whose values differ between two contents, sorted."""
    keys = set(before) | set(after)
    return tuple(sorted(key for key in keys if before.get(key) != after.get(key)))


# --- the pure steps both stores take ----------------------------------------------


def submitted(
    *,
    contribution_id: str,
    kind: str,
    author_uid: str | None,
    target: Target | None,
    content: Mapping[str, Any],
    now: datetime,
) -> tuple[Contribution, LogEntry]:
    """A new pending contribution and its ``submitted`` entry."""
    at = utc(now)
    made = Contribution(
        id=contribution_id,
        kind=kind,
        status="pending",
        author_uid=author_uid,
        target=target,
        content=dict(content),
        reports=0,
        report_reasons={},
        created_at=at,
        queued_at=at,
        updated_at=at,
    )
    entry = LogEntry(
        id=new_log_id(),
        contribution_id=contribution_id,
        kind=kind,
        action="submitted",
        from_status=None,
        to_status="pending",
        at=at,
    )
    return made, entry


def _applies(action: str, current: Contribution) -> bool:
    """Whether ``action`` applies to ``current``: the table in the module
    docstring, plus approving (keeping) or rejecting a flagged one."""
    if current.status in _FROM[action]:
        return True
    return action in {"approve", "reject"} and current.waiting


def reviewed(
    current: Contribution,
    action: str,
    now: datetime,
    *,
    content: Mapping[str, Any] | None = None,
    note: str | None = None,
) -> tuple[Contribution, LogEntry]:
    """``current`` after the operator's ``action``, and its entry; raises
    :class:`InvalidTransition` when the action does not apply."""
    if action not in _FROM or not _applies(action, current):
        raise InvalidTransition(action, current.status)
    at = utc(now)
    to = _TO[action] or current.status
    changed: tuple[str, ...] = ()
    new_content = current.content
    if action == "edit":
        new_content = dict(content or {})
        changed = changed_fields(current.content, new_content)
    after = replace(
        current,
        status=to,
        content=new_content,
        updated_at=at,
        reviewed_at=current.reviewed_at if action == "edit" else at,
        # A decision answers the reports; an edit does not.
        flagged=current.flagged if action == "edit" else False,
    )
    entry = LogEntry(
        id=new_log_id(),
        contribution_id=current.id,
        kind=current.kind,
        action=_LOGGED[action],
        from_status=current.status,
        to_status=to,
        at=at,
        note=note,
        changed=changed,
    )
    return after, entry


def _with_report(
    current: Contribution, reason: str, at: datetime, *, hide: bool = True
) -> Contribution:
    reasons = dict(current.report_reasons)
    reasons[reason] = reasons.get(reason, 0) + 1
    # Hidden at once (pending), or left on show and flagged (D63). A
    # pending one stays pending.
    stays_shown = not hide and current.status == "approved"
    return replace(
        current,
        status="approved" if stays_shown else "pending",
        flagged=stays_shown,
        reports=current.reports + 1,
        report_reasons=reasons,
        # A report while it already waits keeps its place in line.
        queued_at=current.queued_at if current.waiting else at,
        updated_at=at,
    )


def report_entry(before: Contribution, after: Contribution, at: datetime) -> LogEntry:
    """The ``reported`` entry of a report that took ``before`` to
    ``after``."""
    return LogEntry(
        id=new_log_id(),
        contribution_id=before.id,
        kind=before.kind,
        action="reported",
        from_status=before.status,
        to_status=after.status,
        at=at,
    )


def reported(
    current: Contribution, reason: str, now: datetime, *, hide: bool = True
) -> tuple[Contribution, LogEntry] | None:
    """A shown contribution put in the queue by a report, and its entry;
    None when it is not shown to anyone (rejected or removed), as if it did
    not exist. With ``hide`` (a trusted reporter, D63) it is hidden until
    the operator decides; without, it stays shown, flagged. A pending one
    counts the report and keeps waiting."""
    if current.status not in {"approved", "pending"}:
        return None
    at = utc(now)
    after = _with_report(current, reason, at, hide=hide)
    return after, report_entry(current, after, at)


ReportContent = Callable[[Mapping[str, Any]], Mapping[str, Any]]
"""A report item's content after one more report, from the one before it
(empty for the first)."""


def item_reported(
    current: Contribution | None,
    *,
    item_id: str,
    kind: str,
    target: Target | None,
    reason: str,
    content: ReportContent,
    now: datetime,
) -> tuple[Contribution, LogEntry]:
    """The report item ``item_id`` after one more report: opened, added to
    while it waits, or reopened after a decision; and its entry."""
    at = utc(now)
    if current is None:
        opened = Contribution(
            id=item_id,
            kind=kind,
            status="removed",
            author_uid=None,
            target=target,
            content={},
            reports=0,
            report_reasons={},
            created_at=at,
            queued_at=at,
            updated_at=at,
        )
        after = replace(_with_report(opened, reason, at), content=dict(content({})))
        entry = replace(report_entry(opened, after, at), from_status=None)
        return after, entry
    after = replace(
        _with_report(current, reason, at),
        target=target,
        content=dict(content(current.content)),
    )
    return after, report_entry(current, after, at)


def restaurant_reported(
    current: Contribution | None,
    *,
    target: Target,
    reason: str,
    content: Mapping[str, Any],
    now: datetime,
) -> tuple[Contribution, LogEntry]:
    """``target``'s restaurant report after one more report
    (:func:`item_reported`). The report's ``content`` (the restaurant's name
    and place as the map showed them) replaces the last one."""
    return item_reported(
        current,
        item_id=restaurant_report_id(target),
        kind=RESTAURANT_REPORT,
        target=target,
        reason=reason,
        content=lambda _: content,
        now=now,
    )


def settled(current: Contribution, moment: datetime) -> bool:
    """Whether ``current`` is a rejected suggestion or a handled report
    of a restaurant or a dish (dismissed or upheld), decided before ``moment``."""
    over = current.status == "rejected" or (
        current.kind in REPORT_KINDS and not current.waiting
    )
    return over and current.reviewed_at is not None and current.reviewed_at < moment


# --- the interface ---------------------------------------------------------------


class ContributionRepository(Protocol):
    """Reads and writes contributions and their log (module docstring).
    Every write and its log entry are one transaction."""

    async def add(
        self,
        *,
        kind: str,
        author_uid: str | None,
        target: Target | None,
        content: Mapping[str, Any],
        now: datetime,
        payload: Mapping[str, Any] | None = None,
    ) -> Contribution:
        """A new pending contribution, with the ``payload`` its decision
        needs, if any. :class:`~app.store.base.StoreFullError` when the
        payload is past a document limit; nothing is written then."""
        ...

    async def payload(self, contribution_id: str) -> dict[str, Any] | None:
        """The payload it was added with, or None."""
        ...

    async def pending_by(self, uid: str, kind: str, *, limit: int) -> int:
        """How many contributions of ``kind`` from ``uid`` are pending,
        counted up to ``limit``."""
        ...

    async def get(self, contribution_id: str) -> Contribution | None:
        """The contribution, or None."""
        ...

    async def pending(self, *, limit: int) -> list[Contribution]:
        """The queue: pending contributions and flagged approved ones
        (:attr:`Contribution.waiting`, D63), the longest waiting first (by
        ``queued_at``, then id), at most ``limit``."""
        ...

    async def approved_for(self, rid: str, *, limit: int) -> list[Contribution]:
        """The approved contributions about restaurant ``rid``, newest
        first, at most ``limit``: what everyone may see. No report
        (:data:`REPORT_KINDS`) is ever among them."""
        ...

    async def by_author(self, uid: str, *, limit: int) -> list[Contribution]:
        """A person's own contributions in every status, newest first."""
        ...

    async def report(
        self, contribution_id: str, reason: str, now: datetime, *, hide: bool = True
    ) -> Contribution | None:
        """Puts a shown contribution in the queue, hidden with ``hide`` or
        flagged and shown without (:func:`reported`); None when there is
        none to report."""
        ...

    async def report_restaurant(
        self,
        target: Target,
        reason: str,
        content: Mapping[str, Any],
        now: datetime,
    ) -> Contribution:
        """Adds one report to ``target``'s restaurant report
        (:func:`restaurant_reported`)."""
        ...

    async def report_dish(
        self,
        item_id: str,
        target: Target | None,
        reason: str,
        content: ReportContent,
        now: datetime,
    ) -> Contribution:
        """Adds one report to the dish report ``item_id``
        (:func:`item_reported`); ``target`` is None for a dish of a menu
        that is not on the map."""
        ...

    async def review(
        self,
        contribution_id: str,
        action: str,
        now: datetime,
        *,
        content: Mapping[str, Any] | None = None,
        note: str | None = None,
    ) -> Contribution | None:
        """The operator's ``action`` (:func:`reviewed`); None when there is
        no such contribution, :class:`InvalidTransition` when the action
        does not apply."""
        ...

    async def log(
        self, *, limit: int, contribution_id: str | None = None
    ) -> list[LogEntry]:
        """The log, newest first: every entry, or one contribution's."""
        ...

    async def unname_author(self, uid: str) -> int:
        """Removes ``uid`` from every contribution it wrote, which stays,
        anonymous, in whatever status it has; how many. Idempotent."""
        ...

    async def settled_before(self, moment: datetime) -> list[str]:
        """The ids of what :func:`settled` says was over before ``moment``:
        rejected suggestions and handled reports."""
        ...

    async def written_by(self, uid: str) -> list[str]:
        """The ids of everything ``uid`` sent, in every status."""
        ...

    async def erase(
        self, contribution_id: str, *, settled_before: datetime | None = None
    ) -> bool:
        """Deletes a contribution, its payload and its log entries for good;
        whether it did. With ``settled_before`` it does so only while the
        contribution is still over since before then: a report may have
        opened it again."""
        ...


# --- SQL -------------------------------------------------------------------------


class ContributionRow(Base):
    """A ``contributions`` row: a :class:`Contribution`."""

    __tablename__ = "contributions"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    kind: Mapped[str] = mapped_column(String(32), nullable=False)
    status: Mapped[str] = mapped_column(String(16), nullable=False, index=True)
    author_uid: Mapped[str | None] = mapped_column(
        String(128), nullable=True, index=True
    )
    source: Mapped[str | None] = mapped_column(String(16), nullable=True)
    platform_id: Mapped[str | None] = mapped_column(String(512), nullable=True)
    restaurant_id: Mapped[str | None] = mapped_column(
        String(1600), nullable=True, index=True
    )
    content_json: Mapped[str] = mapped_column(Text, nullable=False)
    reports: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    report_reasons_json: Mapped[str] = mapped_column(Text, nullable=False)
    # Naive UTC, like the other tables' timestamps.
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    queued_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, index=True)
    updated_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    # D63: nullable with no default, so ``add_missing_columns`` adds it to an
    # older table; a missing value reads as not flagged.
    flagged: Mapped[bool | None] = mapped_column(Boolean, nullable=True, index=True)


class ContributionPayloadRow(Base):
    """A ``contribution_payloads`` row: a contribution's payload as JSON."""

    __tablename__ = "contribution_payloads"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    payload_json: Mapped[str] = mapped_column(Text, nullable=False)


class ModerationLogRow(Base):
    """A ``moderation_log`` row: a :class:`LogEntry`."""

    __tablename__ = "moderation_log"

    id: Mapped[str] = mapped_column(String(32), primary_key=True)
    contribution_id: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    kind: Mapped[str] = mapped_column(String(32), nullable=False)
    action: Mapped[str] = mapped_column(String(16), nullable=False)
    from_status: Mapped[str | None] = mapped_column(String(16), nullable=True)
    to_status: Mapped[str] = mapped_column(String(16), nullable=False)
    note: Mapped[str | None] = mapped_column(Text, nullable=True)
    changed_json: Mapped[str] = mapped_column(Text, nullable=False)
    at: Mapped[datetime] = mapped_column(DateTime, nullable=False, index=True)


def _naive(moment: datetime) -> datetime:
    return utc(moment).replace(tzinfo=None)


def _maybe_utc(moment: datetime | None) -> datetime | None:
    return None if moment is None else utc(moment)


def _dumps(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def _from_row(row: ContributionRow) -> Contribution:
    target = (
        Target(source=row.source, platform_id=row.platform_id)
        if row.source is not None and row.platform_id is not None
        else None
    )
    return Contribution(
        id=row.id,
        kind=row.kind,
        status=row.status,
        author_uid=row.author_uid,
        target=target,
        content=json.loads(row.content_json),
        reports=row.reports,
        report_reasons=json.loads(row.report_reasons_json),
        created_at=utc(row.created_at),
        queued_at=utc(row.queued_at),
        updated_at=utc(row.updated_at),
        reviewed_at=_maybe_utc(row.reviewed_at),
        flagged=bool(row.flagged),
    )


def _fill_row(row: ContributionRow, record: Contribution) -> None:
    row.kind = record.kind
    row.status = record.status
    row.author_uid = record.author_uid
    row.source = None if record.target is None else record.target.source
    row.platform_id = None if record.target is None else record.target.platform_id
    row.restaurant_id = None if record.target is None else record.target.restaurant_id
    row.content_json = _dumps(record.content)
    row.reports = record.reports
    row.report_reasons_json = _dumps(record.report_reasons)
    row.created_at = _naive(record.created_at)
    row.queued_at = _naive(record.queued_at)
    row.updated_at = _naive(record.updated_at)
    row.reviewed_at = None if record.reviewed_at is None else _naive(record.reviewed_at)
    row.flagged = record.flagged


def _log_row(entry: LogEntry) -> ModerationLogRow:
    return ModerationLogRow(
        id=entry.id,
        contribution_id=entry.contribution_id,
        kind=entry.kind,
        action=entry.action,
        from_status=entry.from_status,
        to_status=entry.to_status,
        note=entry.note,
        changed_json=_dumps(list(entry.changed)),
        at=_naive(entry.at),
    )


def _from_log_row(row: ModerationLogRow) -> LogEntry:
    return LogEntry(
        id=row.id,
        contribution_id=row.contribution_id,
        kind=row.kind,
        action=row.action,
        from_status=row.from_status,
        to_status=row.to_status,
        at=utc(row.at),
        note=row.note,
        changed=tuple(json.loads(row.changed_json)),
    )


class SqlContributionRepository:
    """:class:`ContributionRepository` over SQLAlchemy, one session per
    call, run in a worker thread."""

    def __init__(self, engine: Engine) -> None:
        self._engine = engine

    async def add(
        self,
        *,
        kind: str,
        author_uid: str | None,
        target: Target | None,
        content: Mapping[str, Any],
        now: datetime,
        payload: Mapping[str, Any] | None = None,
    ) -> Contribution:
        made, entry = submitted(
            contribution_id=new_id(),
            kind=kind,
            author_uid=author_uid,
            target=target,
            content=content,
            now=now,
        )
        text = None if payload is None else _dumps(payload)
        await run_in_threadpool(self._insert, made, entry, text)
        return made

    async def payload(self, contribution_id: str) -> dict[str, Any] | None:
        def _read() -> dict[str, Any] | None:
            with Session(self._engine) as session:
                row = session.get(ContributionPayloadRow, contribution_id)
                return None if row is None else json.loads(row.payload_json)

        return await run_in_threadpool(_read)

    async def pending_by(self, uid: str, kind: str, *, limit: int) -> int:
        statement = (
            select(ContributionRow.id)
            .where(
                ContributionRow.author_uid == uid,
                ContributionRow.kind == kind,
                ContributionRow.status == "pending",
            )
            .limit(limit)
        )

        def _count() -> int:
            with Session(self._engine) as session:
                return len(session.scalars(statement).all())

        return await run_in_threadpool(_count)

    async def get(self, contribution_id: str) -> Contribution | None:
        return await run_in_threadpool(self._get, contribution_id)

    async def pending(self, *, limit: int) -> list[Contribution]:
        statement = (
            select(ContributionRow)
            .where(
                or_(
                    ContributionRow.status == "pending",
                    and_(
                        ContributionRow.status == "approved",
                        ContributionRow.flagged.is_(True),
                    ),
                )
            )
            .order_by(ContributionRow.queued_at, ContributionRow.id)
            .limit(limit)
        )
        return await run_in_threadpool(self._all, statement)

    async def approved_for(self, rid: str, *, limit: int) -> list[Contribution]:
        statement = (
            select(ContributionRow)
            .where(
                ContributionRow.restaurant_id == rid,
                ContributionRow.status == "approved",
                ContributionRow.kind.not_in(REPORT_KINDS),
            )
            .order_by(ContributionRow.created_at.desc(), ContributionRow.id)
            .limit(limit)
        )
        return await run_in_threadpool(self._all, statement)

    async def by_author(self, uid: str, *, limit: int) -> list[Contribution]:
        statement = (
            select(ContributionRow)
            .where(ContributionRow.author_uid == uid)
            .order_by(ContributionRow.created_at.desc(), ContributionRow.id)
            .limit(limit)
        )
        return await run_in_threadpool(self._all, statement)

    async def report(
        self, contribution_id: str, reason: str, now: datetime, *, hide: bool = True
    ) -> Contribution | None:
        def change(
            current: Contribution | None,
        ) -> tuple[Contribution, LogEntry] | None:
            if current is None:
                return None
            return reported(current, reason, now, hide=hide)

        return await run_in_threadpool(self._change, contribution_id, change)

    async def report_restaurant(
        self,
        target: Target,
        reason: str,
        content: Mapping[str, Any],
        now: datetime,
    ) -> Contribution:
        def change(current: Contribution | None) -> tuple[Contribution, LogEntry]:
            return restaurant_reported(
                current, target=target, reason=reason, content=content, now=now
            )

        result = await run_in_threadpool(
            self._change, restaurant_report_id(target), change
        )
        assert result is not None  # a restaurant report is always written
        return result

    async def report_dish(
        self,
        item_id: str,
        target: Target | None,
        reason: str,
        content: ReportContent,
        now: datetime,
    ) -> Contribution:
        def change(current: Contribution | None) -> tuple[Contribution, LogEntry]:
            return item_reported(
                current,
                item_id=item_id,
                kind=DISH_REPORT,
                target=target,
                reason=reason,
                content=content,
                now=now,
            )

        result = await run_in_threadpool(self._change, item_id, change)
        assert result is not None  # a dish report is always written
        return result

    async def review(
        self,
        contribution_id: str,
        action: str,
        now: datetime,
        *,
        content: Mapping[str, Any] | None = None,
        note: str | None = None,
    ) -> Contribution | None:
        def change(
            current: Contribution | None,
        ) -> tuple[Contribution, LogEntry] | None:
            if current is None:
                return None
            return reviewed(current, action, now, content=content, note=note)

        return await run_in_threadpool(self._change, contribution_id, change)

    async def log(
        self, *, limit: int, contribution_id: str | None = None
    ) -> list[LogEntry]:
        statement = select(ModerationLogRow)
        if contribution_id is not None:
            statement = statement.where(
                ModerationLogRow.contribution_id == contribution_id
            )
        statement = statement.order_by(
            ModerationLogRow.at.desc(), ModerationLogRow.id.desc()
        ).limit(limit)

        def _read() -> list[LogEntry]:
            with Session(self._engine) as session:
                return [_from_log_row(row) for row in session.scalars(statement)]

        return await run_in_threadpool(_read)

    async def unname_author(self, uid: str) -> int:
        def _unname() -> int:
            with Session(self._engine) as session, session.begin():
                result = session.execute(
                    update(ContributionRow)
                    .where(ContributionRow.author_uid == uid)
                    .values(author_uid=None)
                )
                return int(getattr(result, "rowcount", 0) or 0)

        return await run_in_threadpool(_unname)

    async def settled_before(self, moment: datetime) -> list[str]:
        statement = (
            select(ContributionRow)
            .where(
                or_(
                    ContributionRow.status == "rejected",
                    ContributionRow.kind.in_(REPORT_KINDS),
                ),
                ContributionRow.reviewed_at < _naive(moment),
            )
            .order_by(ContributionRow.id)
        )
        found = await run_in_threadpool(self._all, statement)
        return [record.id for record in found if settled(record, moment)]

    async def written_by(self, uid: str) -> list[str]:
        statement = select(ContributionRow.id).where(ContributionRow.author_uid == uid)

        def _ids() -> list[str]:
            with Session(self._engine) as session:
                return list(session.scalars(statement.order_by(ContributionRow.id)))

        return await run_in_threadpool(_ids)

    async def erase(
        self, contribution_id: str, *, settled_before: datetime | None = None
    ) -> bool:
        def _erase() -> bool:
            with Session(self._engine) as session, session.begin():
                row = session.get(ContributionRow, contribution_id)
                if row is None or not (
                    settled_before is None or settled(_from_row(row), settled_before)
                ):
                    return False
                session.delete(row)
                session.execute(
                    delete(ContributionPayloadRow).where(
                        ContributionPayloadRow.id == contribution_id
                    )
                )
                session.execute(
                    delete(ModerationLogRow).where(
                        ModerationLogRow.contribution_id == contribution_id
                    )
                )
                return True

        return await run_in_threadpool(_erase)

    # --- in a worker thread ---

    def _get(self, contribution_id: str) -> Contribution | None:
        with Session(self._engine) as session:
            row = session.get(ContributionRow, contribution_id)
            return None if row is None else _from_row(row)

    def _all(self, statement: Any) -> list[Contribution]:
        with Session(self._engine) as session:
            return [_from_row(row) for row in session.scalars(statement)]

    def _insert(
        self, record: Contribution, entry: LogEntry, payload_json: str | None
    ) -> None:
        with Session(self._engine) as session, session.begin():
            row = ContributionRow(id=record.id)
            _fill_row(row, record)
            session.add(row)
            if payload_json is not None:
                session.add(
                    ContributionPayloadRow(id=record.id, payload_json=payload_json)
                )
            session.add(_log_row(entry))

    def _change(
        self,
        contribution_id: str,
        change: Any,
    ) -> Contribution | None:
        """Reads the row, asks ``change`` for its new state, writes it and
        its log entry, all in one transaction."""
        with Session(self._engine) as session, session.begin():
            row = session.get(ContributionRow, contribution_id)
            current = None if row is None else _from_row(row)
            outcome: tuple[Contribution, LogEntry] | None = change(current)
            if outcome is None:
                return None
            after, entry = outcome
            if row is None:
                row = ContributionRow(id=after.id)
                session.add(row)
            _fill_row(row, after)
            session.add(_log_row(entry))
            return after


# --- Firestore -------------------------------------------------------------------


CONTRIBUTIONS: Final = "contributions"
"""The Firestore collection of :class:`DocumentContributionRepository`."""

CONTRIBUTION_PAYLOADS: Final = "contribution_payloads"
"""The Firestore collection of the contributions' payloads, by the same id."""

MODERATION_LOG: Final = "moderation_log"
"""The Firestore collection of its log."""

_QUERY_CAP: Final = 500
"""The most documents an equality query reads before ordering them here."""

_DELETE_PAGE: Final = 100

_EVER: Final = datetime(1970, 1, 1, tzinfo=UTC)
"""Before anything joined the queue."""


def contribution_path(contribution_id: str) -> str:
    return f"{CONTRIBUTIONS}/{contribution_id}"


def payload_path(contribution_id: str) -> str:
    return f"{CONTRIBUTION_PAYLOADS}/{contribution_id}"


def log_path(entry_id: str) -> str:
    return f"{MODERATION_LOG}/{entry_id}"


def _to_document(record: Contribution) -> Document:
    target = record.target
    return {
        "kind": record.kind,
        "status": record.status,
        "author_uid": record.author_uid,
        "source": None if target is None else target.source,
        "platform_id": None if target is None else target.platform_id,
        "restaurant_id": None if target is None else target.restaurant_id,
        "content": dict(record.content),
        "reports": record.reports,
        "report_reasons": dict(record.report_reasons),
        "created_at": utc(record.created_at),
        "queued_at": utc(record.queued_at),
        "updated_at": utc(record.updated_at),
        "reviewed_at": _maybe_utc(record.reviewed_at),
        "flagged": record.flagged,
        # The queue's one key: null keeps it out (module docstring).
        "waiting_since": utc(record.queued_at) if record.waiting else None,
    }


def _from_document(contribution_id: str, document: Mapping[str, Any]) -> Contribution:
    source, platform_id = document.get("source"), document.get("platform_id")
    target = (
        Target(source=str(source), platform_id=str(platform_id))
        if source is not None and platform_id is not None
        else None
    )
    reasons = document.get("report_reasons") or {}
    return Contribution(
        id=contribution_id,
        kind=str(document["kind"]),
        status=str(document["status"]),
        author_uid=document.get("author_uid"),
        target=target,
        content=dict(document.get("content") or {}),
        reports=int(document.get("reports", 0)),
        report_reasons={str(key): int(value) for key, value in reasons.items()},
        created_at=utc(document["created_at"]),
        queued_at=utc(document["queued_at"]),
        updated_at=utc(document["updated_at"]),
        reviewed_at=_maybe_utc(document.get("reviewed_at")),
        # Absent on a document written before D63: not flagged.
        flagged=bool(document.get("flagged", False)),
    )


def _log_document(entry: LogEntry) -> Document:
    at = utc(entry.at)
    return {
        "contribution_id": entry.contribution_id,
        "kind": entry.kind,
        "action": entry.action,
        "from_status": entry.from_status,
        "to_status": entry.to_status,
        "note": entry.note,
        "changed": list(entry.changed),
        "at": at,
        # Newest first in an ascending query: the seam's queries only ascend.
        "order_key": -at.timestamp(),
    }


def _from_log_document(entry_id: str, document: Mapping[str, Any]) -> LogEntry:
    return LogEntry(
        id=entry_id,
        contribution_id=str(document["contribution_id"]),
        kind=str(document["kind"]),
        action=str(document["action"]),
        from_status=document.get("from_status"),
        to_status=str(document["to_status"]),
        at=utc(document["at"]),
        note=document.get("note"),
        changed=tuple(document.get("changed") or ()),
    )


def _id_of(path: str) -> str:
    return path.rsplit("/", 1)[-1]


def _newest_first(records: Sequence[Contribution]) -> list[Contribution]:
    by_id = sorted(records, key=lambda record: record.id)
    return sorted(by_id, key=lambda record: record.created_at, reverse=True)


class DocumentContributionRepository:
    """:class:`ContributionRepository` over the Firestore store's documents
    (D47): ``contributions/{id}`` and ``moderation_log/{id}``. Only the
    backend reads or writes them (the rules deny every client)."""

    def __init__(self, documents: Documents) -> None:
        self._documents = documents

    async def add(
        self,
        *,
        kind: str,
        author_uid: str | None,
        target: Target | None,
        content: Mapping[str, Any],
        now: datetime,
        payload: Mapping[str, Any] | None = None,
    ) -> Contribution:
        made, entry = submitted(
            contribution_id=new_id(),
            kind=kind,
            author_uid=author_uid,
            target=target,
            content=content,
            now=now,
        )

        from app.store.firestore_store import checked_document

        kept: Document | None = None
        if payload is not None:
            kept = checked_document(
                payload_path(made.id), {"payload_json": _dumps(payload)}
            )

        async def body(transaction: Transaction) -> Contribution:
            transaction.set(contribution_path(made.id), _to_document(made))
            if kept is not None:
                transaction.set(payload_path(made.id), kept)
            transaction.set(log_path(entry.id), _log_document(entry))
            return made

        return await self._documents.transaction(body)

    async def payload(self, contribution_id: str) -> dict[str, Any] | None:
        path = payload_path(contribution_id)
        found = (await self._documents.get_many([path]))[path]
        return None if found is None else json.loads(found["payload_json"])

    async def pending_by(self, uid: str, kind: str, *, limit: int) -> int:
        page = await self._documents.query(
            Query(
                CONTRIBUTIONS,
                limit=limit,
                where=(
                    Where("author_uid", "==", uid),
                    Where("kind", "==", kind),
                    Where("status", "==", "pending"),
                ),
            )
        )
        return len(page.documents)

    async def get(self, contribution_id: str) -> Contribution | None:
        path = contribution_path(contribution_id)
        found = (await self._documents.get_many([path]))[path]
        return None if found is None else _from_document(contribution_id, found)

    async def pending(self, *, limit: int) -> list[Contribution]:
        page = await self._documents.query(
            Query(
                CONTRIBUTIONS,
                limit=limit,
                where=(Where("waiting_since", ">=", _EVER),),
                order_by="waiting_since",
            )
        )
        return [_from_document(_id_of(path), doc) for path, doc in page.documents]

    async def approved_for(self, rid: str, *, limit: int) -> list[Contribution]:
        query = Query(
            CONTRIBUTIONS,
            limit=_QUERY_CAP,
            where=(
                Where("restaurant_id", "==", rid),
                Where("status", "==", "approved"),
            ),
        )
        page = await self._documents.query(query)
        records = [
            _from_document(_id_of(path), doc)
            for path, doc in page.documents
            if doc.get("kind") not in REPORT_KINDS
        ]
        return _newest_first(records)[:limit]

    async def by_author(self, uid: str, *, limit: int) -> list[Contribution]:
        query = Query(
            CONTRIBUTIONS, limit=_QUERY_CAP, where=(Where("author_uid", "==", uid),)
        )
        page = await self._documents.query(query)
        records = [_from_document(_id_of(path), doc) for path, doc in page.documents]
        return _newest_first(records)[:limit]

    async def report(
        self, contribution_id: str, reason: str, now: datetime, *, hide: bool = True
    ) -> Contribution | None:
        def change(
            current: Contribution | None,
        ) -> tuple[Contribution, LogEntry] | None:
            if current is None:
                return None
            return reported(current, reason, now, hide=hide)

        return await self._change(contribution_id, change)

    async def report_restaurant(
        self,
        target: Target,
        reason: str,
        content: Mapping[str, Any],
        now: datetime,
    ) -> Contribution:
        def change(current: Contribution | None) -> tuple[Contribution, LogEntry]:
            return restaurant_reported(
                current, target=target, reason=reason, content=content, now=now
            )

        result = await self._change(restaurant_report_id(target), change)
        assert result is not None  # a restaurant report is always written
        return result

    async def report_dish(
        self,
        item_id: str,
        target: Target | None,
        reason: str,
        content: ReportContent,
        now: datetime,
    ) -> Contribution:
        def change(current: Contribution | None) -> tuple[Contribution, LogEntry]:
            return item_reported(
                current,
                item_id=item_id,
                kind=DISH_REPORT,
                target=target,
                reason=reason,
                content=content,
                now=now,
            )

        result = await self._change(item_id, change)
        assert result is not None  # a dish report is always written
        return result

    async def review(
        self,
        contribution_id: str,
        action: str,
        now: datetime,
        *,
        content: Mapping[str, Any] | None = None,
        note: str | None = None,
    ) -> Contribution | None:
        def change(
            current: Contribution | None,
        ) -> tuple[Contribution, LogEntry] | None:
            if current is None:
                return None
            return reviewed(current, action, now, content=content, note=note)

        return await self._change(contribution_id, change)

    async def log(
        self, *, limit: int, contribution_id: str | None = None
    ) -> list[LogEntry]:
        if contribution_id is None:
            query = Query(MODERATION_LOG, limit=limit, order_by="order_key")
        else:
            query = Query(
                MODERATION_LOG,
                limit=_QUERY_CAP,
                where=(Where("contribution_id", "==", contribution_id),),
            )
        page = await self._documents.query(query)
        entries = [
            _from_log_document(_id_of(path), doc) for path, doc in page.documents
        ]
        entries.sort(key=lambda entry: entry.id, reverse=True)
        entries.sort(key=lambda entry: entry.at, reverse=True)
        return entries[:limit]

    async def unname_author(self, uid: str) -> int:
        query = Query(
            CONTRIBUTIONS, limit=_DELETE_PAGE, where=(Where("author_uid", "==", uid),)
        )
        unnamed = 0
        while True:
            page = await self._documents.query(query)
            paths = [path for path, _ in page.documents]
            if not paths:
                return unnamed

            async def body(transaction: Transaction, paths: list[str] = paths) -> int:
                found = await transaction.get_many(paths)
                changed = 0
                for path, document in found.items():
                    if document is None or document.get("author_uid") != uid:
                        continue
                    transaction.set(path, {**document, "author_uid": None})
                    changed += 1
                return changed

            changed = await self._documents.transaction(body)
            if changed == 0:
                return unnamed
            unnamed += changed

    async def _every(self, *where: Where) -> AsyncIterator[Contribution]:
        """Every contribution that passes ``where``, a page at a time.
        Equality filters alone: they need no composite index."""
        query = Query(CONTRIBUTIONS, limit=_QUERY_CAP, where=where)
        cursor: Any = None
        while True:
            page = await self._documents.query(query, cursor)
            for path, document in page.documents:
                yield _from_document(_id_of(path), document)
            cursor = page.cursor
            if cursor is None:
                return

    async def settled_before(self, moment: datetime) -> list[str]:
        ids = {
            record.id
            for where in (
                Where("status", "==", "rejected"),
                *(Where("kind", "==", kind) for kind in sorted(REPORT_KINDS)),
            )
            async for record in self._every(where)
            if settled(record, moment)
        }
        return sorted(ids)

    async def written_by(self, uid: str) -> list[str]:
        where = Where("author_uid", "==", uid)
        return sorted([record.id async for record in self._every(where)])

    async def erase(
        self, contribution_id: str, *, settled_before: datetime | None = None
    ) -> bool:
        path = contribution_path(contribution_id)
        log = Query(
            MODERATION_LOG,
            limit=_DELETE_PAGE,
            where=(Where("contribution_id", "==", contribution_id),),
        )
        # The log goes first, a page a transaction, and the contribution with
        # its last page: a run that is cut finds it again.
        while True:
            page = await self._documents.query(log)
            last = len(page.documents) < _DELETE_PAGE

            async def body(
                transaction: Transaction,
                entries: list[str] = [entry for entry, _ in page.documents],  # noqa: B006
                last: bool = last,
            ) -> bool:
                found = (await transaction.get_many([path]))[path]
                if found is None or not (
                    settled_before is None
                    or settled(_from_document(contribution_id, found), settled_before)
                ):
                    return False
                for entry in entries:
                    transaction.delete(entry)
                if last:
                    transaction.delete(payload_path(contribution_id))
                    transaction.delete(path)
                return True

            if not await self._documents.transaction(body):
                return False
            if last:
                return True

    async def _change(self, contribution_id: str, change: Any) -> Contribution | None:
        path = contribution_path(contribution_id)

        async def body(transaction: Transaction) -> Contribution | None:
            found = (await transaction.get_many([path]))[path]
            current = None if found is None else _from_document(contribution_id, found)
            outcome: tuple[Contribution, LogEntry] | None = change(current)
            if outcome is None:
                return None
            after, entry = outcome
            transaction.set(path, _to_document(after))
            transaction.set(log_path(entry.id), _log_document(entry))
            return after

        return await self._documents.transaction(body)


def contribution_repository_for(store: Store) -> ContributionRepository:
    """The contributions beside ``store``'s data: the ``contributions`` and
    ``moderation_log`` tables on the SQL store, documents on the Firestore
    store. Called once the store is open (the SQL engine exists only
    then)."""
    from app.store.firestore_store import FirestoreStore
    from app.store.sql import SqlStore

    if isinstance(store, SqlStore):
        return SqlContributionRepository(store.engine)
    if isinstance(store, FirestoreStore):
        return DocumentContributionRepository(store.documents)
    raise TypeError(f"no contributions for {type(store).__name__}")


__all__ = [
    "CONTRIBUTIONS",
    "DISH_REPORT",
    "CONTRIBUTION_PAYLOADS",
    "MAX_WAITING_REPLACEMENTS",
    "MENU_REPLACEMENT",
    "MODERATION_LOG",
    "REPORT_REASONS",
    "REPORT_KINDS",
    "RESTAURANT_REPORT",
    "REVIEW_ACTIONS",
    "REVIEW_HOURS",
    "STATUSES",
    "Contribution",
    "ContributionRepository",
    "DocumentContributionRepository",
    "InvalidTransition",
    "LogEntry",
    "SqlContributionRepository",
    "Target",
    "contribution_repository_for",
    "restaurant_report_id",
    "settled",
]
