"""``require_user``: the signed-in contributor behind a request (D50).

The one FastAPI dependency a route takes to need an account. Every route
that existed before D50 keeps ``reject_authorization`` and refuses any
``Authorization`` header; a route that takes ``require_user`` instead
accepts exactly one form, ``Authorization: Bearer <Firebase ID token>``.

In order, a request is refused with:

* 400 ``badResponse``: no valid ``X-KetoClub-Install-Id`` (it keys the rate
  limit, as on every other route, and is dropped);
* 429 ``rateLimited``: past ``ACCOUNT_RATE_LIMIT_PER_MINUTE`` for that
  install, spent before the token is checked;
* 503 ``notConfigured``: the server has no ``FIREBASE_PROJECT_ID``;
* 401 ``unauthorized``: no bearer token, or one that is malformed, expired,
  for another project or of a disabled user; and on a write or an account
  deletion (any method but ``GET`` and ``HEAD``) also one Firebase says was
  revoked, or whose user is disabled or gone (``check_revoked``, D52). A
  read keeps the local check only, which needs no call to Google; the app
  signs the person out on any 401;
* 503 ``identityUnavailable``: Google's certificates could not be fetched.

The token, the uid and any email it carries are never logged.
"""

from dataclasses import dataclass
from functools import partial
from typing import Annotated, Final

from fastapi import Depends, Header, Request
from starlette.concurrency import run_in_threadpool

from app.accounts.identity import IdentityProvider, IdentityUnavailable, InvalidToken
from app.errors import BackendError
from app.services.install_id import require_install_id
from app.services.rate_limit import RateLimiter

READ_METHODS: Final = frozenset({"GET", "HEAD"})
"""Methods whose token is checked locally only; every other method is a
write (or ``DELETE /v1/me``) and asks Firebase about revocation (D52)."""

MAX_TOKEN_LENGTH: Final = 4096
"""A Firebase ID token is about 1 KB; anything past this is refused
unread."""


@dataclass(frozen=True)
class SignedInUser:
    """The verified Firebase uid of the request's sender."""

    uid: str


def bearer_token(authorization: str | None) -> str | None:
    """The token of ``Bearer <token>`` (scheme in any case), or ``None``."""
    scheme, _, token = (authorization or "").partition(" ")
    token = token.strip()
    if scheme.lower() != "bearer" or not token or len(token) > MAX_TOKEN_LENGTH:
        return None
    if any(character.isspace() for character in token):
        return None
    return token


async def require_user(
    request: Request,
    install_id: Annotated[str, Depends(require_install_id)],
    authorization: Annotated[str | None, Header()] = None,
) -> SignedInUser:
    """The signed-in user, or the refusal the module docstring lists."""
    limiter: RateLimiter = request.app.state.account_rate_limiter
    if not limiter.allow(install_id):
        raise BackendError(429, "rateLimited")
    identity: IdentityProvider | None = request.app.state.identity
    if identity is None:
        raise BackendError(503, "notConfigured")
    token = bearer_token(authorization)
    if token is None:
        raise BackendError(401, "unauthorized")
    try:
        uid = await run_in_threadpool(
            partial(
                identity.verify,
                token,
                check_revoked=request.method not in READ_METHODS,
            )
        )
    except InvalidToken:
        raise BackendError(401, "unauthorized") from None
    except IdentityUnavailable:
        raise BackendError(503, "identityUnavailable") from None
    return SignedInUser(uid=uid)


def optional_authorization(
    authorization: Annotated[str | None, Header()] = None,
) -> str | None:
    """The raw ``Authorization`` header of a route where an account is
    optional (``POST /v1/reports``, D63), for :func:`optional_user` to
    check after the route's own rate limit. Reading it is this route's
    choice: every other route refuses the header or requires an account."""
    return authorization


async def optional_user(request: Request, authorization: str | None) -> str | None:
    """The verified uid behind ``authorization``, or None: no header, no
    Firebase project on this server, or a token that is malformed, expired,
    revoked or cannot be checked now. Never raises: where an account is
    optional, a bad token is the same as none. The token and the uid are
    never logged."""
    identity: IdentityProvider | None = request.app.state.identity
    token = bearer_token(authorization)
    if identity is None or token is None:
        return None
    try:
        return await run_in_threadpool(
            partial(identity.verify, token, check_revoked=True)
        )
    except (InvalidToken, IdentityUnavailable):
        return None
