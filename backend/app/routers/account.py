"""``/me``: the signed-in contributor's own profile (D50, #658, #663).

* ``GET /me``: the profile, made on the first call (anonymous, no
  nickname).
* ``PUT /me``: ``{"nickname": str | null, "anonymous": bool}``. Showing
  contributions under a name needs a nickname; a nickname is checked by
  ``app.accounts.nickname`` (422 with its reason). Anonymous keeps a
  nickname the user had, unused. The body is read by hand, under
  ``QUERY_MAX_BODY_BYTES`` (413 ``payloadTooLarge`` past it), and only
  after App Check and the token have
  passed: a body FastAPI parsed for the route would be read and parsed
  whole before any of them, so anyone could make the server hold an
  oversized JSON document in memory with no credential at all.
* ``PUT`` is the one account write App Check guards (D52): under
  ``APP_CHECK_MODE=enforce-writes`` it needs a valid ``X-Firebase-AppCheck``
  token (401 ``appCheckRequired``, apart from ``unauthorized``, so the app
  does not sign the person out). ``GET`` is a read, and ``DELETE`` is
  never refused for want of App Check: deleting one's own account needs
  only that account's ID token.
* ``DELETE /me``: deletes the profile and every contribution the person
  sent (#662: suggestions, pending or shown), then the Firebase Auth
  user. 204.
  When the identity service cannot delete the user the profile is already
  gone and the answer is 503 ``identityUnavailable``; the app keeps the
  user signed in and the call can be repeated.
* ``POST /me/pass``: ``{"code": str}`` opens a pass (D105) and answers the
  profile. 404 ``passCodeUnknown``, 409 ``passCodeUsed``, 410
  ``passCodeEnded``. The code is looked up before anything is written, so
  guessing spends nothing of the store's cap. With ``MENU_PASS`` off it is
  503 ``notConfigured``.

With ``MENU_PASS`` on, the profile also says what is left of the account's new
menus (``menus``), and is ``null`` there with it off. Deleting the account
deletes its count and its pass.

They accept ``Authorization`` with only
``Bearer <Firebase ID token>`` (``require_user``); every route that existed
before D50 still refuses one with ``reject_authorization``. The answer
names no uid, email or real name, and is ``Cache-Control: no-store``. No
log line carries the token or the uid.
"""

import logging
from collections.abc import Mapping
from datetime import UTC, date, datetime
from typing import Annotated, Any, Final

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, ConfigDict, Field
from starlette.concurrency import run_in_threadpool

from app.accounts.dependencies import SignedInUser, require_user
from app.accounts.identity import IdentityProvider, IdentityUnavailable
from app.accounts.nickname import NicknameProblem, clean_nickname
from app.accounts.passes import (
    CODE_MAX_LENGTH,
    CodeProblem,
    PassRepository,
    code_mark,
)
from app.accounts.users import UserRecord, UserRepository
from app.errors import BackendError
from app.moderation.contributions import ContributionRepository
from app.schemas import ErrorResponse
from app.services.app_check import check_app_check
from app.services.request_body import json_body_openapi, parse_body, read_query_body

router = APIRouter()

logger = logging.getLogger("ketoclub.accounts")

_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (400, 401, 422, 429, 503)
}


_CODE_STATUS: Final[Mapping[CodeProblem, int]] = {
    "passCodeUnknown": 404,
    "passCodeUsed": 409,
    "passCodeEnded": 410,
}


class MenusLeft(BaseModel):
    """What an account may still open (D105)."""

    limit: int
    left: int
    pass_until: date | None
    """The pass's last day, by the date in Israel."""
    again_on: date | None
    """The day the pass's next menus come."""


class ProfileResponse(BaseModel):
    """What the app shows on the profile: never a uid, email or name."""

    nickname: str | None
    anonymous: bool
    created_at: datetime
    menus: MenusLeft | None = None
    """None while new menus are not counted."""


class PassOpening(BaseModel):
    """The body of ``POST /me/pass``."""

    model_config = ConfigDict(extra="forbid")

    code: Annotated[str, Field(min_length=1, max_length=CODE_MAX_LENGTH)]


class ProfileUpdate(BaseModel):
    """The body of ``PUT /me``."""

    model_config = ConfigDict(extra="forbid")

    nickname: str | None = None
    anonymous: bool


def _users(request: Request) -> UserRepository:
    users: UserRepository = request.app.state.users
    return users


def _passes(request: Request) -> PassRepository | None:
    """The accounts' counts; None while ``MENU_PASS`` is off."""
    if not request.app.state.settings.MENU_PASS:
        return None
    passes: PassRepository = request.app.state.passes
    return passes


async def _menus(request: Request, uid: str) -> MenusLeft | None:
    passes = _passes(request)
    if passes is None:
        return None
    left = (await passes.read(uid)).left(datetime.now(UTC))
    return MenusLeft(
        limit=left.limit,
        left=left.left,
        pass_until=left.pass_until,
        again_on=left.again_on,
    )


async def _response(
    request: Request, record: UserRecord, response: Response
) -> ProfileResponse:
    response.headers["Cache-Control"] = "no-store"
    return ProfileResponse(
        nickname=record.nickname,
        anonymous=record.anonymous,
        created_at=record.created_at,
        menus=await _menus(request, record.uid),
    )


@router.get("/me", responses=_ERRORS)
async def get_me(
    request: Request,
    response: Response,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> ProfileResponse:
    """The signed-in user's profile, made anonymous on the first call."""
    record = await _users(request).get_or_create(user.uid, datetime.now(UTC))
    return await _response(request, record, response)


@router.put(
    "/me",
    responses={**_ERRORS, 413: {"model": ErrorResponse}},
    dependencies=[Depends(check_app_check)],
    openapi_extra=json_body_openapi(ProfileUpdate),
)
async def put_me(
    request: Request,
    response: Response,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> ProfileResponse:
    """Sets the nickname and whether contributions show as anonymous. The
    body is read only now, every check passed, under
    ``QUERY_MAX_BODY_BYTES``."""
    raw = await read_query_body(request)
    body = parse_body(ProfileUpdate, raw)
    nickname: str | None = None
    if body.nickname is not None and body.nickname.strip():
        cleaned = clean_nickname(body.nickname)
        if isinstance(cleaned, NicknameProblem):
            raise BackendError(422, cleaned.value)
        nickname = cleaned
    if not body.anonymous and nickname is None:
        raise BackendError(422, "nicknameRequired")
    request.app.state.store_write_cap.spend_or_refuse()
    record = await _users(request).save_profile(
        user.uid, nickname, body.anonymous, datetime.now(UTC)
    )
    logger.info("account profile saved anonymous=%s", body.anonymous)
    return await _response(request, record, response)


@router.post(
    "/me/pass",
    responses={
        **_ERRORS,
        **{code: {"model": ErrorResponse} for code in (404, 409, 410, 413)},
    },
    dependencies=[Depends(check_app_check)],
    openapi_extra=json_body_openapi(PassOpening),
)
async def open_pass(
    request: Request,
    response: Response,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> ProfileResponse:
    """Opens a pass with a code (module docstring)."""
    passes = _passes(request)
    if passes is None:
        raise BackendError(503, "notConfigured")
    body = parse_body(PassOpening, await read_query_body(request))
    now = datetime.now(UTC)
    mark = code_mark(body.code)
    if mark is None:
        raise BackendError(404, "passCodeUnknown")
    if (await passes.read(user.uid)).code != mark:
        problem = await passes.check_code(mark, now)
        if problem is not None:
            raise BackendError(_CODE_STATUS[problem], problem)
        request.app.state.store_write_cap.spend_or_refuse()
        opened = await passes.open_pass(user.uid, mark, now)
        if isinstance(opened, str):
            raise BackendError(_CODE_STATUS[opened], opened)
        logger.info("account pass opened")
    record = await _users(request).get_or_create(user.uid, now)
    return await _response(request, record, response)


@router.delete("/me", status_code=204, responses=_ERRORS)
async def delete_me(
    request: Request,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> Response:
    """Deletes the profile and the Firebase Auth user (D50), and keeps
    everything the person contributed, unnamed (the owner's decision of
    2026-12-16): their suggestions and waiter lines lose their author, so
    no nickname is shown with them. Dish confirmations (D54) never had
    one."""
    await _users(request).delete(user.uid)
    # Whatever MENU_PASS says now: a count kept while it was on goes too.
    passes: PassRepository = request.app.state.passes
    await passes.delete(user.uid)
    # The synced history goes with the account (D104).
    await request.app.state.history.delete(user.uid)
    contributions: ContributionRepository | None = getattr(
        request.app.state, "contributions", None
    )
    if contributions is not None:
        unnamed = await contributions.unname_author(user.uid)
        logger.info("account contributions unnamed count=%d", unnamed)
    identity: IdentityProvider = request.app.state.identity
    try:
        await run_in_threadpool(identity.delete_user, user.uid)
    except IdentityUnavailable:
        raise BackendError(503, "identityUnavailable") from None
    logger.info("account deleted")
    return Response(status_code=204, headers={"Cache-Control": "no-store"})
