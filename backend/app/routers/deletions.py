"""``POST /admin/deletions``: finds and deletes stored records for good, for
the operator (D102).

The privacy policy promises a yearly check of rejected suggestions and handled
reports, and the deletion of a person's records or a restaurant's menu when
somebody asks. No page of the app does it; ``tools/delete_records.py`` calls
this route.

``{"what": ..., "delete": false}`` **only counts**, and ``"delete": true``
deletes. ``what`` is one of:

* ``{"kind": "old"}``: suggestions rejected, and reports of a restaurant or a
  dish handled,
  more than :data:`KEPT_DAYS` days ago, each with its payload and its log
  entries.
* ``{"kind": "account", "uid": ...}``: one person's profile, their count of
  new menus and their pass (D105), and everything they sent, in every status.
  A menu they put on the map names no account, so it is not among them. The
  sign-in itself is deleted in Firebase's console.
* ``{"kind": "restaurant", "source": ..., "platform_id": ...}``: one
  restaurant's stored menu, on the map or not: a place's under every source,
  as an approved report removes it (``Store.menus.take_down``). The diners'
  counts stay.

At most :data:`MAX_PER_REQUEST` contributions go in one request; ``left`` says
how many wait for the next one. The answer and the log line hold counts alone.
A backup keeps what was deleted for up to four weeks more.
"""

import logging
from datetime import UTC, datetime, timedelta
from typing import Annotated, Any, Final, Literal

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, ConfigDict, Field

from app.accounts.passes import Allowance, PassRepository
from app.accounts.users import UID_MAX_LENGTH, UserRepository
from app.moderation.contributions import ContributionRepository
from app.routers.admin import require_admin
from app.schemas import MENU_STORE_MAX_PLATFORM_ID, ErrorResponse, MenuStoreSource
from app.services.request_body import json_body_openapi, parse_body, read_query_body
from app.store.base import Store

router = APIRouter(dependencies=[Depends(require_admin)])

logger = logging.getLogger("ketoclub.moderation")

KEPT_DAYS: Final = 365
"""How long a rejected suggestion or a handled report is kept (the policy)."""

MAX_PER_REQUEST: Final = 100
"""The most contributions one request deletes, so that it always answers."""


class _What(BaseModel):
    model_config = ConfigDict(extra="forbid")


class OldRecords(_What):
    """Rejected suggestions and handled reports past :data:`KEPT_DAYS`."""

    kind: Literal["old"]


class AccountRecords(_What):
    """One person's profile and contributions."""

    kind: Literal["account"]
    uid: Annotated[str, Field(min_length=1, max_length=UID_MAX_LENGTH)]


class RestaurantMenus(_What):
    """One restaurant's stored menu."""

    kind: Literal["restaurant"]
    source: MenuStoreSource
    platform_id: Annotated[
        str, Field(min_length=1, max_length=MENU_STORE_MAX_PLATFORM_ID)
    ]


class DeletionRequest(BaseModel):
    """The body (module docstring)."""

    model_config = ConfigDict(extra="forbid")

    what: Annotated[
        OldRecords | AccountRecords | RestaurantMenus, Field(discriminator="kind")
    ]
    delete: bool = False
    """False only counts."""


class DeletionResponse(BaseModel):
    """What was found or, with ``deleted``, deleted."""

    deleted: bool
    profiles: int = 0
    passes: int = 0
    """The account's count of new menus, with its pass if it has one."""
    contributions: int = 0
    menus: int = 0
    left: int = 0
    """Contributions found that this request did not get to."""


_ERRORS: dict[int | str, dict[str, Any]] = {
    code: {"model": ErrorResponse} for code in (401, 413, 422, 429, 503)
}


async def _contributions(
    request: Request, ids: list[str], *, before: datetime | None, delete: bool
) -> DeletionResponse:
    if not delete:
        return DeletionResponse(deleted=False, contributions=len(ids))
    contributions: ContributionRepository = request.app.state.contributions
    gone = 0
    for contribution_id in ids[:MAX_PER_REQUEST]:
        gone += await contributions.erase(contribution_id, settled_before=before)
    return DeletionResponse(
        deleted=True, contributions=gone, left=max(0, len(ids) - MAX_PER_REQUEST)
    )


async def _account(request: Request, uid: str, *, delete: bool) -> DeletionResponse:
    contributions: ContributionRepository = request.app.state.contributions
    users: UserRepository = request.app.state.users
    passes: PassRepository = request.app.state.passes
    ids = await contributions.written_by(uid)
    done = await _contributions(request, ids, before=None, delete=delete)
    if delete:
        done.profiles = int(await users.delete(uid))
        done.passes = int(await passes.delete(uid))
    else:
        done.passes = int(await passes.read(uid) != Allowance())
        done.profiles = int(await users.get(uid) is not None)
    return done


async def _restaurant(
    request: Request, what: RestaurantMenus, *, delete: bool
) -> DeletionResponse:
    store: Store = request.app.state.store
    if not delete:
        held = await store.menus.held(what.source, what.platform_id)
        return DeletionResponse(deleted=False, menus=held)
    gone = await store.menus.take_down(what.source, what.platform_id)
    request.app.state.map_tile_cache.forget(gone.cells)
    return DeletionResponse(deleted=True, menus=gone.menus)


@router.post(
    "/admin/deletions",
    responses=_ERRORS,
    openapi_extra=json_body_openapi(DeletionRequest),
)
async def deletions(request: Request, response: Response) -> DeletionResponse:
    """Counts, or deletes, what the body names (module docstring)."""
    response.headers["Cache-Control"] = "no-store"
    body = parse_body(DeletionRequest, await read_query_body(request))
    match body.what:
        case AccountRecords(uid=uid):
            done = await _account(request, uid, delete=body.delete)
        case RestaurantMenus() as what:
            done = await _restaurant(request, what, delete=body.delete)
        case _:
            before = datetime.now(UTC) - timedelta(days=KEPT_DAYS)
            contributions: ContributionRepository = request.app.state.contributions
            ids = await contributions.settled_before(before)
            done = await _contributions(request, ids, before=before, delete=body.delete)
    logger.info(
        "deletions kind=%s deleted=%s profiles=%d passes=%d contributions=%d"
        " menus=%d left=%d",
        body.what.kind,
        done.deleted,
        done.profiles,
        done.passes,
        done.contributions,
        done.menus,
        done.left,
    )
    return done
