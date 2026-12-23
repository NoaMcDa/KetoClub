"""The operator's review queue (#660), under ``/v1/admin/``.

Guarded like every ``/v1/admin/*`` route by ``ADMIN_TOKEN`` alone
(:func:`app.routers.admin.require_admin`): 503 ``notConfigured`` with no
token set, 401 ``unauthorized`` without the right ``Authorization: Bearer``
token, 429 ``rateLimited`` for an address that gave five wrong ones. Every
answer is ``Cache-Control: no-store``.

* ``GET /admin/queue?limit=``: what waits, the longest waiting first, each
  with when it is due (``MODERATION_REVIEW_HOURS`` after it joined the
  queue, 48 by default: the owner's promise, #649) and whether it is
  overdue. ``more`` says there are more than ``limit``. An item reported
  by someone the owner has not marked trusted is still ``approved`` and
  shown, with ``flagged: true`` (D63): ``approve`` keeps it on show,
  ``reject`` or ``remove`` takes it down.
* ``GET /admin/contributions/{id}``: one contribution in any status, with
  what the queue leaves out: a ``menuReplacement``'s whole ``upload`` and
  ``analysis`` in its ``content``. The queue lists its summary alone.
* ``POST /admin/contributions/{id}/review``: ``{"action": "approve" |
  "reject" | "remove" | "edit", "note": str | null, "content": {...}}``.
  ``edit`` takes ``content``, checked by its kind's rules
  (``app.moderation.kinds``; 422 ``notEditable`` or the rule's reason).
  An action that does not apply to the status is 409
  ``invalidTransition``; an unknown id 404 ``contributionNotFound``.
  **Approving a restaurant's report takes the restaurant off the map**
  (``Store.menus.take_down``), and approving a ``placeCorrection`` sets
  its name, address or city on every menu of it
  (``Store.menus.correct_place``, #662); either way the map cells it
  touched are forgotten by the tile cache at once. What approval changes
  is done once: approving again a contribution that was approved before
  and then reported (``reviewed_at`` set, anything but a restaurant's
  report) only answers the reports.
* ``GET /admin/log?limit=&contribution_id=``: the log of every action,
  newest first, or one contribution's.
* **Trusted contributors (D62)**, marked by the owner by hand, never
  automatically: ``POST /admin/contributions/{id}/author-trust``
  ``{"trusted": bool}`` marks or un-marks the account that sent a
  contribution (422 ``noAccount`` for one sent with none, 404
  ``accountNotFound`` when un-marking an account with no record); ``GET /admin/trusted``
  lists the trusted accounts; ``DELETE /admin/trusted/{handle}`` un-marks
  one. An account is named by its nickname (or null) and an opaque
  ``handle`` (``app.accounts.users.account_handle``), never its uid. A
  trusted account's suggestions and menu replacements are approved as they
  arrive (:func:`approve_now`), with the note ``trusted contributor``.
* **Approving a ``menuReplacement``** (D62) stores the queued upload, with
  the server's analysis made when it arrived (made now when there was
  none), in place of the menu on the map (``app.routers.menus.put_menu``).
  It is the menu the map shows from then on, analysed or not.

An item names its author only as the contributor chose to be shown: their
nickname, or ``null`` (anonymous, or no account at all). No answer or log
line carries a uid, an email or an install id. ``create_app`` mounts this
router only when ``MODERATION_ENABLED`` is true.
"""

import logging
from dataclasses import replace
from datetime import UTC, datetime
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Path, Query, Request, Response
from pydantic import BaseModel, ConfigDict, Field

from app.accounts.users import UserRecord, UserRepository
from app.errors import BackendError
from app.moderation.contributions import (
    MENU_REPLACEMENT,
    NOTE_MAX_LENGTH,
    RESTAURANT_REPORT,
    Contribution,
    ContributionRepository,
    InvalidTransition,
    LogEntry,
    ReviewAction,
    reviewed,
)
from app.moderation.kinds import PLACE_CORRECTION, ContentProblem, clean_content
from app.routers.admin import require_admin
from app.routers.menus import StoreAnalysis, put_menu, shared_analysis
from app.routers.reports import CONTRIBUTION_ID_PATTERN
from app.schemas import ErrorResponse, MenuUploadRequest
from app.services.classify import ClassifyContext
from app.services.request_body import json_body_openapi, parse_body, read_capped_body
from app.store.base import Store

router = APIRouter(dependencies=[Depends(require_admin)])

logger = logging.getLogger("ketoclub.moderation")

QUEUE_MAX_LIMIT = 200
LOG_MAX_LIMIT = 500

_ERRORS: dict[int | str, dict[str, Any]] = {
    code: {"model": ErrorResponse} for code in (401, 404, 409, 413, 422, 429, 503)
}

ContributionId = Annotated[str, Path(pattern=CONTRIBUTION_ID_PATTERN)]
AccountHandle = Annotated[str, Path(pattern=r"^[0-9a-f]{32}$")]

TRUSTED_NOTE = "trusted contributor"
"""The note on a contribution a trusted account's arrival approved (D62)."""


REVIEW_BUCKET = "owner-review"
"""The key of Keton's bucket an approval spends: no install's."""


class QueueTarget(BaseModel):
    """The restaurant a contribution is about, as ``/v1/restaurants`` and
    the map name it."""

    source: str
    platform_id: str
    restaurant_id: str


class QueueItem(BaseModel):
    """One contribution as the operator sees it."""

    id: str
    kind: str
    status: str
    restaurant: QueueTarget | None
    content: dict[str, Any]
    author: str | None
    """The nickname the contributor shows, or null: anonymous, or no
    account (a report)."""
    from_account: bool
    """Whether a signed-in contributor sent it (never who)."""
    author_trusted: bool
    """Whether the owner marked its account trusted (D62)."""
    reports: int
    report_reasons: dict[str, int]
    created_at: datetime
    queued_at: datetime
    due_at: datetime
    overdue: bool
    reviewed_at: datetime | None
    flagged: bool = False
    """Reported, and still shown while it waits (D63)."""


class QueueResponse(BaseModel):
    """``GET /admin/queue``."""

    items: list[QueueItem]
    more: bool
    review_hours: int


class ReviewRequest(BaseModel):
    """The body of ``POST /admin/contributions/{id}/review``."""

    model_config = ConfigDict(extra="forbid")

    action: ReviewAction
    note: str | None = Field(default=None, max_length=NOTE_MAX_LENGTH)
    content: dict[str, Any] | None = None


class LogEntryResponse(BaseModel):
    """One logged action."""

    id: str
    contribution_id: str
    kind: str
    action: str
    from_status: str | None
    to_status: str
    at: datetime
    note: str | None
    changed: list[str]


class LogResponse(BaseModel):
    """``GET /admin/log``."""

    entries: list[LogEntryResponse]


def _contributions(request: Request) -> ContributionRepository:
    contributions: ContributionRepository = request.app.state.contributions
    return contributions


async def _account(request: Request, contribution: Contribution) -> UserRecord | None:
    """The account that sent ``contribution``, or None."""
    if contribution.author_uid is None:
        return None
    users: UserRepository = request.app.state.users
    return await users.get(contribution.author_uid)


def _shown_name(record: UserRecord | None) -> str | None:
    """The name the author shows (D50): their nickname unless anonymous."""
    if record is None or record.anonymous:
        return None
    return record.nickname


async def _item(
    request: Request, contribution: Contribution, now: datetime
) -> QueueItem:
    hours: int = request.app.state.settings.MODERATION_REVIEW_HOURS
    target = contribution.target
    due_at = contribution.due_at(hours)
    account = await _account(request, contribution)
    return QueueItem(
        id=contribution.id,
        kind=contribution.kind,
        status=contribution.status,
        restaurant=None
        if target is None
        else QueueTarget(
            source=target.source,
            platform_id=target.platform_id,
            restaurant_id=target.restaurant_id,
        ),
        content=contribution.content,
        author=_shown_name(account),
        from_account=contribution.author_uid is not None,
        author_trusted=account is not None and account.trusted,
        reports=contribution.reports,
        report_reasons=contribution.report_reasons,
        created_at=contribution.created_at,
        queued_at=contribution.queued_at,
        due_at=due_at,
        overdue=contribution.waiting and now > due_at,
        reviewed_at=contribution.reviewed_at,
        flagged=contribution.flagged,
    )


def _entry(entry: LogEntry) -> LogEntryResponse:
    return LogEntryResponse(
        id=entry.id,
        contribution_id=entry.contribution_id,
        kind=entry.kind,
        action=entry.action,
        from_status=entry.from_status,
        to_status=entry.to_status,
        at=entry.at,
        note=entry.note,
        changed=list(entry.changed),
    )


@router.get("/admin/queue", responses=_ERRORS)
async def queue(
    request: Request,
    response: Response,
    limit: Annotated[int, Query(ge=1, le=QUEUE_MAX_LIMIT)] = 50,
) -> QueueResponse:
    """What waits for the operator, the longest waiting first."""
    response.headers["Cache-Control"] = "no-store"
    waiting = await _contributions(request).pending(limit=limit + 1)
    now = datetime.now(UTC)
    items = [await _item(request, item, now) for item in waiting[:limit]]
    logger.info(
        "moderation queue count=%d overdue=%d",
        len(items),
        sum(item.overdue for item in items),
    )
    return QueueResponse(
        items=items,
        more=len(waiting) > limit,
        review_hours=request.app.state.settings.MODERATION_REVIEW_HOURS,
    )


@router.get("/admin/contributions/{contribution_id}", responses=_ERRORS)
async def read_contribution(
    request: Request, response: Response, contribution_id: ContributionId
) -> QueueItem:
    """One contribution in any status, with its payload."""
    response.headers["Cache-Control"] = "no-store"
    found = await _contributions(request).get(contribution_id)
    if found is None:
        raise BackendError(404, "contributionNotFound")
    payload = await _contributions(request).payload(contribution_id)
    if payload is not None:
        found = replace(found, content={**found.content, **payload})
    return await _item(request, found, datetime.now(UTC))


def already_applied(contribution: Contribution) -> bool:
    """Whether what approving ``contribution`` changes was done before: it
    was approved once and a report sent it back (a pending or flagged one
    with ``reviewed_at`` set can only be that, since a rejection or a
    removal is final). A restaurant's report is the exception: a dismissed
    one that a new report reopened was never applied."""
    return contribution.kind != RESTAURANT_REPORT and (
        contribution.reviewed_at is not None
    )


async def on_approval(request: Request, contribution: Contribution) -> None:
    """What approving ``contribution`` changes for everyone, done before
    the approval is written: a restaurant's report takes it off the map; a
    correction of its name or place is applied to every menu of it (#662).
    A waiter line and an outdated menu need nothing more: the public read
    shows what is approved. A new restaurant waits for its menu."""
    target = contribution.target
    if target is None:
        return
    store: Store = request.app.state.store
    if contribution.kind == RESTAURANT_REPORT:
        gone = await store.menus.take_down(target.source, target.platform_id)
        request.app.state.map_tile_cache.forget(gone.cells)
        logger.info("moderation take down menus=%d", gone.menus)
    elif contribution.kind == MENU_REPLACEMENT:
        # One queued before payloads were kept apart holds it as content.
        payload = (
            await _contributions(request).payload(contribution.id)
            or contribution.content
        )
        upload = MenuUploadRequest.model_validate(payload["upload"])
        analysis = payload.get("analysis")
        if not isinstance(analysis, dict):
            # The server had none when it arrived: asked again now, on a
            # Keton bucket of the owner's own.
            analyse: StoreAnalysis = request.app.state.store_analysis
            context = ClassifyContext.of(request, REVIEW_BUCKET)
            analysis = shared_analysis(await analyse(upload.menu, context))
        await put_menu(
            request, upload, shared=analysis, origin=upload.origin, mode="replace"
        )
        logger.info("moderation menu replaced source=%s", target.source)
    elif contribution.kind == PLACE_CORRECTION:
        content = contribution.content
        corrected = await store.menus.correct_place(
            target.source,
            target.platform_id,
            name=content.get("name") or None,
            address=content.get("address") or None,
            city=content.get("city") or None,
        )
        request.app.state.map_tile_cache.forget(corrected.cells)
        logger.info("moderation place corrected menus=%d", corrected.menus)


@router.post(
    "/admin/contributions/{contribution_id}/review",
    responses=_ERRORS,
    openapi_extra=json_body_openapi(ReviewRequest),
)
async def review(
    request: Request, response: Response, contribution_id: ContributionId
) -> QueueItem:
    """The operator's action on one contribution (module docstring)."""
    response.headers["Cache-Control"] = "no-store"
    settings = request.app.state.settings
    raw = await read_capped_body(request, settings.QUERY_MAX_BODY_BYTES)
    body = parse_body(ReviewRequest, raw)
    contributions = _contributions(request)
    current = await contributions.get(contribution_id)
    if current is None:
        raise BackendError(404, "contributionNotFound")
    content: dict[str, Any] | None = None
    if body.action == "edit":
        try:
            content = clean_content(current.kind, body.content or {})
        except ContentProblem as problem:
            raise BackendError(422, problem.reason) from None
    now = datetime.now(UTC)
    try:
        # Checked before any effect: an action that does not apply changes
        # nothing anywhere.
        reviewed(current, body.action, now, content=content)
        if body.action == "approve" and not already_applied(current):
            await on_approval(request, current)
        after = await contributions.review(
            contribution_id, body.action, now, content=content, note=body.note
        )
    except InvalidTransition:
        raise BackendError(409, "invalidTransition") from None
    if after is None:  # deleted with its author meanwhile
        raise BackendError(404, "contributionNotFound")
    logger.info(
        "moderation review kind=%s action=%s status=%s",
        after.kind,
        body.action,
        after.status,
    )
    return await _item(request, after, now)


@router.get("/admin/log", responses=_ERRORS)
async def log(
    request: Request,
    response: Response,
    limit: Annotated[int, Query(ge=1, le=LOG_MAX_LIMIT)] = 100,
    contribution_id: Annotated[
        str | None, Query(pattern=CONTRIBUTION_ID_PATTERN)
    ] = None,
) -> LogResponse:
    """Every logged action, newest first, or one contribution's."""
    response.headers["Cache-Control"] = "no-store"
    entries = await _contributions(request).log(
        limit=limit, contribution_id=contribution_id
    )
    return LogResponse(entries=[_entry(entry) for entry in entries])


async def approve_now(request: Request, contribution: Contribution) -> Contribution:
    """Approves a trusted account's contribution as it arrives (D62): what
    approval changes, then the approval, logged with :data:`TRUSTED_NOTE`."""
    await on_approval(request, contribution)
    after = await _contributions(request).review(
        contribution.id, "approve", datetime.now(UTC), note=TRUSTED_NOTE
    )
    logger.info("moderation trusted approve kind=%s", contribution.kind)
    return after or contribution


class TrustRequest(BaseModel):
    """The body of ``POST /admin/contributions/{id}/author-trust``."""

    model_config = ConfigDict(extra="forbid")

    trusted: bool


class TrustedAccount(BaseModel):
    """One account as the trust routes name it: never by uid."""

    handle: str
    nickname: str | None
    trusted: bool
    trusted_at: datetime | None


class TrustedAccounts(BaseModel):
    """``GET /admin/trusted``."""

    accounts: list[TrustedAccount]


def _trusted(record: UserRecord) -> TrustedAccount:
    return TrustedAccount(
        handle=record.handle,
        nickname=_shown_name(record),
        trusted=record.trusted,
        trusted_at=record.trusted_at,
    )


@router.post(
    "/admin/contributions/{contribution_id}/author-trust",
    responses=_ERRORS,
    openapi_extra=json_body_openapi(TrustRequest),
)
async def author_trust(
    request: Request, response: Response, contribution_id: ContributionId
) -> TrustedAccount:
    """Marks or un-marks the account that sent a contribution (D62)."""
    response.headers["Cache-Control"] = "no-store"
    raw = await read_capped_body(
        request, request.app.state.settings.QUERY_MAX_BODY_BYTES
    )
    body = parse_body(TrustRequest, raw)
    found = await _contributions(request).get(contribution_id)
    if found is None:
        raise BackendError(404, "contributionNotFound")
    if found.author_uid is None:
        raise BackendError(422, "noAccount")
    users: UserRepository = request.app.state.users
    now = datetime.now(UTC)
    # A contributor who never saved a profile has no record yet: marking
    # makes one (anonymous, no nickname), as their first ``/v1/me`` would.
    if body.trusted:
        await users.get_or_create(found.author_uid, now)
    record = await users.set_trusted(found.author_uid, body.trusted, now)
    if record is None:
        raise BackendError(404, "accountNotFound")
    logger.info("moderation trust trusted=%s", body.trusted)
    return _trusted(record)


@router.get("/admin/trusted", responses=_ERRORS)
async def trusted_accounts(request: Request, response: Response) -> TrustedAccounts:
    """The trusted accounts, the longest trusted first (D62)."""
    response.headers["Cache-Control"] = "no-store"
    users: UserRepository = request.app.state.users
    found = await users.trusted_accounts()
    return TrustedAccounts(accounts=[_trusted(record) for record in found])


@router.delete("/admin/trusted/{handle}", responses=_ERRORS)
async def untrust(
    request: Request, response: Response, handle: AccountHandle
) -> TrustedAccount:
    """Un-marks one trusted account by its handle (D62)."""
    response.headers["Cache-Control"] = "no-store"
    users: UserRepository = request.app.state.users
    for record in await users.trusted_accounts():
        if record.handle == handle:
            after = await users.set_trusted(record.uid, False, datetime.now(UTC))
            if after is None:
                break
            logger.info("moderation trust trusted=False")
            return _trusted(after)
    raise BackendError(404, "accountNotFound")
