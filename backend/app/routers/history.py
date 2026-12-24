"""``/me/history``: a signed-in person's own history, for their other devices
(D104, #658).

* ``GET /me/history``: everything kept for the account.
* ``POST /me/history``: ``{"account": str | null, "start": bool, "changes":
  [...]}`` merges the changes in and answers everything, like the ``GET``. The
  newest change of each item wins (``app.history.items``).
* ``DELETE /me/history``: deletes the copy. The person's other devices are told
  to stop, so that none sends it back. 204.

``account`` in an answer is a one-way mark of the account, not its uid. A
device sends back the one it knows, and a different one is refused with 409
``otherAccount`` before anything is merged: on a shared computer one person's
history never lands in another's account.

Off unless ``HISTORY_SYNC`` is true: the ``GET`` and the ``POST`` answer 503
``notConfigured``. The ``DELETE`` always works. Past a pass's end
(``app.history.access``) the ``POST`` is 403 ``passRequired`` and the ``GET``
still answers. A change that writes spends the store's write cap (D74); one
that changes nothing writes nothing. No log line holds an item, the uid or
the mark.
"""

import hashlib
import logging
from datetime import UTC, datetime
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, ConfigDict, Field

from app.accounts.dependencies import SignedInUser, require_user
from app.errors import BackendError
from app.history.access import history_access
from app.history.items import (
    HISTORY_MAX_BODY_BYTES,
    HISTORY_MAX_ITEMS,
    HistoryFullError,
    HistoryItem,
)
from app.history.repository import (
    Change,
    HistoryRecord,
    HistoryRepository,
    kept_until,
    stopped,
    with_changes,
)
from app.schemas import ErrorResponse
from app.services.app_check import check_app_check
from app.services.request_body import json_body_openapi, parse_body, read_capped_body

router = APIRouter()

logger = logging.getLogger("ketoclub.history")

_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (401, 429, 503)
}


class HistoryChanges(BaseModel):
    """The body of ``POST /me/history``."""

    model_config = ConfigDict(extra="forbid")

    account: str | None = None
    start: bool = False
    changes: Annotated[list[HistoryItem], Field(max_length=HISTORY_MAX_ITEMS)]


class HistoryResponse(BaseModel):
    """Everything kept for the account. ``copy_id`` is null when nothing is;
    ``stopped`` says that the person deleted the copy."""

    account: str
    copy_id: str | None
    stopped: bool
    items: list[dict[str, Any]]


def account_mark(uid: str) -> str:
    """What a device knows its account by: a digest of the uid under a label of
    its own, so it equals neither the uid nor the admin page's handle."""
    return hashlib.sha256(f"ketoclub-history:{uid}".encode()).hexdigest()[:32]


def _history(request: Request) -> HistoryRepository:
    history: HistoryRepository = request.app.state.history
    return history


def _require_on(request: Request) -> None:
    if not request.app.state.settings.HISTORY_SYNC:
        raise BackendError(503, "notConfigured")


def _answer(
    uid: str, record: HistoryRecord | None, response: Response
) -> HistoryResponse:
    response.headers["Cache-Control"] = "no-store"
    return HistoryResponse(
        account=account_mark(uid),
        copy_id=None if record is None or record.stopped else record.copy_id,
        stopped=record is not None and record.stopped,
        items=[] if record is None else [item.as_json() for item in record.items],
    )


def _spending(request: Request, change: Change) -> Change:
    """``change``, spending the store's write cap once if it writes. A
    transaction may run its body again; the cap is spent the first time."""
    spent = False

    def spend(current: HistoryRecord | None) -> HistoryRecord | None:
        nonlocal spent
        after = change(current)
        if after is not None and not spent:
            request.app.state.store_write_cap.spend_or_refuse()
            spent = True
        return after

    return spend


@router.get("/me/history", responses=_ERRORS, dependencies=[Depends(_require_on)])
async def get_history(
    request: Request,
    response: Response,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> HistoryResponse:
    """Everything kept for the signed-in person."""
    now = datetime.now(UTC)
    history = _history(request)
    record = await history.get(user.uid, now)
    access = await history_access(request.app.state, user.uid, now)
    if (
        access.may_write
        and record is not None
        and kept_until(access.keep_until)(record) is not None
    ):
        # A pass was renewed: the copy must not be deleted on the old day.
        change = _spending(request, kept_until(access.keep_until))
        record = await history.update(user.uid, change, now)
    return _answer(user.uid, record, response)


@router.post(
    "/me/history",
    responses={
        **_ERRORS,
        403: {"model": ErrorResponse},
        409: {"model": ErrorResponse},
        413: {"model": ErrorResponse},
    },
    dependencies=[Depends(_require_on), Depends(check_app_check)],
    openapi_extra=json_body_openapi(HistoryChanges),
)
async def post_history(
    request: Request,
    response: Response,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> HistoryResponse:
    """Merges the changes in, and answers everything kept."""
    now = datetime.now(UTC)
    raw = await read_capped_body(request, HISTORY_MAX_BODY_BYTES)
    body = parse_body(HistoryChanges, raw)
    if body.account is not None and body.account != account_mark(user.uid):
        raise BackendError(409, "otherAccount")
    access = await history_access(request.app.state, user.uid, now)
    if not access.may_write:
        raise BackendError(403, "passRequired")
    change = with_changes(
        tuple(body.changes), start=body.start, keep_until=access.keep_until, now=now
    )
    try:
        record = await _history(request).update(
            user.uid, _spending(request, change), now
        )
    except HistoryFullError:
        raise BackendError(413, "historyFull") from None
    logger.info("history synced changes=%d", len(body.changes))
    return _answer(user.uid, record, response)


@router.delete("/me/history", status_code=204, responses=_ERRORS)
async def delete_history(
    request: Request,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> Response:
    """Deletes the copy, never refused for want of App Check, a pass, the
    switch or room under the write cap."""
    await _history(request).update(user.uid, stopped, datetime.now(UTC))
    logger.info("history copy deleted")
    return Response(status_code=204, headers={"Cache-Control": "no-store"})
