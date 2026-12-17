"""``/me``: the signed-in contributor's own profile (D50, #658, #663).

* ``GET /me``: the profile, made on the first call (anonymous, no
  nickname).
* ``PUT /me``: ``{"nickname": str | null, "anonymous": bool}``. Showing
  contributions under a name needs a nickname; a nickname is checked by
  ``app.accounts.nickname`` (422 with its reason). Anonymous keeps a
  nickname the user had, unused. The body is read by hand, under
  ``QUERY_MAX_BODY_BYTES`` (413 ``payloadTooLarge`` past it), and only
  after the install id, the rate limit, App Check and the token have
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

These are the only routes that accept an ``Authorization`` header, and only
``Bearer <Firebase ID token>`` (``require_user``); every route that existed
before D50 still refuses one with ``reject_authorization``. The answer
names no uid, email or real name, and is ``Cache-Control: no-store``. No
log line carries the token or the uid. ``create_app`` mounts this router
only when ``ACCOUNTS_ENABLED`` is true.
"""

import logging
from datetime import UTC, datetime
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, ConfigDict
from starlette.concurrency import run_in_threadpool

from app.accounts.dependencies import SignedInUser, require_user
from app.accounts.identity import IdentityProvider, IdentityUnavailable
from app.accounts.nickname import NicknameProblem, clean_nickname
from app.accounts.users import UserRecord, UserRepository
from app.errors import BackendError
from app.moderation.contributions import ContributionRepository
from app.schemas import ErrorResponse
from app.services.app_check import check_app_check
from app.services.request_body import json_body_openapi, parse_body, read_capped_body

router = APIRouter()

logger = logging.getLogger("ketoclub.accounts")

_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (400, 401, 422, 429, 503)
}


class ProfileResponse(BaseModel):
    """What the app shows on the profile: never a uid, email or name."""

    nickname: str | None
    anonymous: bool
    created_at: datetime


class ProfileUpdate(BaseModel):
    """The body of ``PUT /me``."""

    model_config = ConfigDict(extra="forbid")

    nickname: str | None = None
    anonymous: bool


def _users(request: Request) -> UserRepository:
    users: UserRepository = request.app.state.users
    return users


def _response(record: UserRecord, response: Response) -> ProfileResponse:
    response.headers["Cache-Control"] = "no-store"
    return ProfileResponse(
        nickname=record.nickname,
        anonymous=record.anonymous,
        created_at=record.created_at,
    )


@router.get("/me", responses=_ERRORS)
async def get_me(
    request: Request,
    response: Response,
    user: Annotated[SignedInUser, Depends(require_user)],
) -> ProfileResponse:
    """The signed-in user's profile, made anonymous on the first call."""
    record = await _users(request).get_or_create(user.uid, datetime.now(UTC))
    return _response(record, response)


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
    raw = await read_capped_body(
        request, request.app.state.settings.QUERY_MAX_BODY_BYTES
    )
    body = parse_body(ProfileUpdate, raw)
    nickname: str | None = None
    if body.nickname is not None and body.nickname.strip():
        cleaned = clean_nickname(body.nickname)
        if isinstance(cleaned, NicknameProblem):
            raise BackendError(422, cleaned.value)
        nickname = cleaned
    if not body.anonymous and nickname is None:
        raise BackendError(422, "nicknameRequired")
    record = await _users(request).save_profile(
        user.uid, nickname, body.anonymous, datetime.now(UTC)
    )
    logger.info("account profile saved anonymous=%s", body.anonymous)
    return _response(record, response)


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
