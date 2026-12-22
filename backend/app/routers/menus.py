"""``/menus``: the anonymous shared store of opened menus (#310).

``POST /menus`` stores one menu a user opened, keyed by
``(source, platform_id)``; ``GET /menus/{source}/{platform_id}`` reads it
back. Rows are keyed by venue, never by install id (D12, #164): the
``X-KetoClub-Install-Id`` the POST requires spends the per-install rate
limiter and is then dropped. It is never logged here, not even truncated
through ``log_safe``, and never passed to the store (``app.store``, D47).

The POST body is read by hand rather than declared as a parameter, so its
size is checked (``Content-Length`` first, then the bytes actually read)
before anything parses it: over ``MENU_STORE_MAX_BODY_BYTES`` is a 413
``payloadTooLarge``. A body that does not validate is FastAPI's usual 422
and spends no quota. So is a menu in a language no engine answers yet
(D40: English): 422 ``unsupportedLanguage`` (``otherLanguage`` in neither
Hebrew nor English, #632), nothing stored. The ``menu`` and ``analysis``
are read as the Dart wire models (#688): a malformed one, a menu that is not
the key's or lists no dish, or an analysis placing a dish the menu does not
list is a 422. **The upload's analysis is never stored (D55, #704):** what
the store keeps beside the menu is the server's own analysis of it
(``app.services.store_analysis``): Keton's, from the analysis cache or one
inference, or none when only the rule engine could answer. It is stored
without its ``options``.
Every upload also spends the server-wide write cap (D56, #705), whoever sent
it: past ``MENU_STORE_WRITES_PER_HOUR`` or ``MENU_STORE_WRITES_PER_DAY``
it is 429 ``storeRateLimited``, before any analysis is made.
The body may name the restaurant's place (coordinates in Israel, an
address, a place id; #652), which is what puts it on the map
(``app.routers.restaurants``, ``app.routers.map_tiles``); the server learns
a place from nothing else. The store writes the menu, its restaurant's
summary and its pin on the map tile in one transaction (D47), and the
cells it changed are dropped from the tiles' memory cache. A menu too big
for one store document is 413 ``payloadTooLarge``.
Under ``APP_CHECK_MODE=enforce-writes`` (D52) the POST also needs a valid
Firebase App Check token in ``X-Firebase-AppCheck``: 401
``appCheckRequired`` without one (``app.services.app_check``), before the
body is read. The GET never reads the header.
**Uploads need an account, and replacements wait (D62):** the POST takes
``require_user`` (``Authorization: Bearer <Firebase ID token>``; 401
``unauthorized`` without one, 503 ``notConfigured`` when the server has no
Firebase project). An upload that would change a restaurant already on
the map (another menu, or another name, city, address, place or
coordinates than the map shows, whichever source it is stored under) is
not stored: unless the owner marked its
sender trusted on the admin page, it joins the review queue as a
``menuReplacement`` and the answer is 202 with ``queued: true`` (429
``rateLimited`` for a sender with ``MAX_WAITING_REPLACEMENTS`` waiting
already). The menu on the map stays until the owner approves it
(``app.routers.moderation_admin``); then, as with a trusted sender's, it is
the one the map shows, analysed or not. A first menu of a place is stored;
the same menu again, whenever it was read, is a sighting of the one shown
and stores nothing the sender sent (``app.store.uploads``). The uid keys the
queue item's author and nothing else; it is never logged.
``create_app`` mounts this router only when ``MENU_STORE_ENABLED`` is true;
otherwise both routes are a plain 404.
"""

import logging
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Path, Request, Response, status
from fastapi.exceptions import RequestValidationError
from pydantic import ValidationError
from starlette.concurrency import run_in_threadpool

from app.accounts.dependencies import SignedInUser, require_user
from app.accounts.users import UserRepository
from app.errors import BackendError
from app.keto.language import MenuLanguage, menu_language
from app.keto.models import Menu, MenuAnalysed, to_json
from app.moderation.contributions import (
    MAX_WAITING_REPLACEMENTS,
    MENU_REPLACEMENT,
    ContributionRepository,
    Target,
)
from app.routers.admin import require_admin
from app.schemas import (
    MENU_STORE_MAX_PLATFORM_ID,
    ErrorResponse,
    MenuStoredResponse,
    MenuStoreSource,
    MenuUploadRequest,
    StoredMenuResponse,
)
from app.services import menu_store
from app.services.app_check import check_app_check
from app.services.auth import reject_authorization
from app.services.classify import (
    ClassifyContext,
    UnsupportedLanguage,
    serves_language,
)
from app.services.diet_fit import fit_from_cache
from app.services.install_id import require_install_id
from app.services.rate_limit import RateLimiter
from app.services.write_cap import StoreWriteCap
from app.store.base import Store, StoreFullError, Upserted
from app.store.uploads import UploadMode

router = APIRouter()

logger = logging.getLogger("ketoclub.menus")

_POST_ERRORS: dict[int | str, dict[str, Any]] = {
    status_code: {"model": ErrorResponse} for status_code in (400, 413, 422, 429)
}

StoreAnalysis = Callable[[Menu, ClassifyContext], Awaitable[MenuAnalysed | None]]
"""``app.state.store_analysis``: what the store keeps as an upload's
analysis. ``app.services.store_analysis.own_analysis`` (the server's own
engine, D55) unless a test stands in for that engine."""

# The body is read by hand, so the schema is declared for the OpenAPI page.
_POST_OPENAPI: dict[str, Any] = {
    "requestBody": {
        "required": True,
        "content": {
            "application/json": {"schema": MenuUploadRequest.model_json_schema()}
        },
    }
}


async def _read_capped_body(request: Request, max_bytes: int) -> bytes:
    """The request body, or 413 ``payloadTooLarge`` once it passes ``max_bytes``.

    A declared ``Content-Length`` over the cap is refused before a byte is
    read; a body without one (or lying about it) is refused as soon as the
    bytes read pass the cap, so an oversized upload is never held whole.
    """
    declared = request.headers.get("content-length")
    if declared is not None and declared.isdigit() and int(declared) > max_bytes:
        raise BackendError(413, "payloadTooLarge")
    chunks: list[bytes] = []
    received = 0
    async for chunk in request.stream():
        received += len(chunk)
        if received > max_bytes:
            raise BackendError(413, "payloadTooLarge")
        chunks.append(chunk)
    return b"".join(chunks)


def _body_error(loc: tuple[str, ...], msg: str) -> RequestValidationError:
    return RequestValidationError(
        [{"type": "value_error", "loc": loc, "msg": msg, "input": None}]
    )


def _parse(raw: bytes) -> MenuUploadRequest:
    """``raw`` as a ``MenuUploadRequest``, or FastAPI's 422 shape."""
    try:
        return MenuUploadRequest.model_validate_json(raw)
    except ValidationError as error:
        raise RequestValidationError(
            [
                {**entry, "loc": ("body", *entry.get("loc", ()))}
                for entry in error.errors(include_url=False)
            ]
        ) from None


async def _unserved_language(menu: Menu) -> MenuLanguage | None:
    """The language of ``menu`` when no engine answers it yet (D40, #632),
    which the app never uploads; else None."""
    # It reads every word: off the event loop (#761).
    language = await run_in_threadpool(menu_language, menu)
    return None if serves_language(language) else language


@router.post(
    "/menus",
    response_model=MenuStoredResponse,
    status_code=status.HTTP_201_CREATED,
    # App Check (D52): counted under monitor, required under
    # enforce-writes (401 appCheckRequired), nothing under off. A signed-in
    # account is required (D62, ``require_user``).
    dependencies=[Depends(check_app_check)],
    responses={
        status.HTTP_200_OK: {
            "model": MenuStoredResponse,
            "description": "The menu was already stored and has been refreshed",
        },
        status.HTTP_202_ACCEPTED: {
            "model": MenuStoredResponse,
            "description": "It would replace a menu on the map: it waits for"
            " the owner's review (D62)",
        },
        **_POST_ERRORS,
        **{code: {"model": ErrorResponse} for code in (401, 503)},
    },
    openapi_extra=_POST_OPENAPI,
)
async def store_menu(
    request: Request,
    response: Response,
    install_id: Annotated[str, Depends(require_install_id)],
    user: Annotated[SignedInUser, Depends(require_user)],
) -> MenuStoredResponse:
    """Insert (201), refresh (200) or queue for review (202, D62) the stored
    menu for the body's venue."""
    settings = request.app.state.settings
    raw = await _read_capped_body(request, settings.MENU_STORE_MAX_BODY_BYTES)
    body = _parse(raw)
    unserved = await _unserved_language(body.menu)
    if unserved is not None:
        logger.info("menus store source=%s refused=unsupportedLanguage", body.source)
        raise UnsupportedLanguage(unserved)

    limiter: RateLimiter = request.app.state.rate_limiter
    if not limiter.allow(install_id):
        logger.info("menus store rate limited")
        raise BackendError(429, "rateLimited")
    # Every client's uploads together (D56): a new install id per request
    # cannot step around it.
    cap: StoreWriteCap = request.app.state.store_write_cap
    check = cap.spend()
    if not check.allowed:
        logger.info("menus store refused=storeRateLimited window=%s", check.refused_by)
        raise BackendError(429, "storeRateLimited")
    # The server's own analysis, never the upload's (D55). The install id
    # keys Keton's bucket in there and nothing else.
    analyse: StoreAnalysis = request.app.state.store_analysis
    analysis = await analyse(body.menu, ClassifyContext.of(request, install_id))
    # From here on the install id is out of scope: nothing below can store
    # or log it.
    del install_id

    # D62: an upload that would change what the map shows of a restaurant
    # waits in the review queue, unless its sender is trusted; the menu on
    # the map stays until the owner approves. The store decides which it is
    # inside its own transaction (``app.store.uploads``).
    shared = shared_analysis(analysis)
    stored = await put_menu(
        request, body, shared=shared, origin=body.origin, mode="guarded"
    )
    if stored.refused:
        users: UserRepository = request.app.state.users
        account = await users.get(user.uid)
        if account is None or not account.trusted:
            return await _queue_replacement(
                request, response, body, shared, user.uid, stored.submission_count
            )
        stored = await put_menu(
            request, body, shared=shared, origin=body.origin, mode="replace"
        )
    return _stored(response, body, stored, analysed=analysis is not None)


def shared_analysis(analysis: MenuAnalysed | None) -> dict[str, Any] | None:
    """``analysis`` as the store keeps it: without its ``options`` (the limit
    and toggles it was made under), as the D25 routes store it (#688)."""
    if analysis is None:
        return None
    shared = to_json(analysis)
    shared.pop("options", None)
    return shared


async def _queue_replacement(
    request: Request,
    response: Response,
    body: MenuUploadRequest,
    analysis: dict[str, Any] | None,
    uid: str,
    submission_count: int,
) -> MenuStoredResponse:
    """Puts a replacement in the review queue (D62): 202, nothing stored.
    One person has at most ``MAX_WAITING_REPLACEMENTS`` waiting: past it,
    429 ``rateLimited``. 413 when it is past a store document, as the same
    menu would be on the map."""
    contributions: ContributionRepository = request.app.state.contributions
    waiting = await contributions.pending_by(
        uid, MENU_REPLACEMENT, limit=MAX_WAITING_REPLACEMENTS
    )
    if waiting >= MAX_WAITING_REPLACEMENTS:
        logger.info("menus store refused=tooManyWaiting")
        raise BackendError(429, "rateLimited")
    upload = body.model_dump(mode="json", exclude={"menu", "analysis"})
    try:
        await contributions.add(
            kind=MENU_REPLACEMENT,
            author_uid=uid,
            target=Target(source=body.source, platform_id=body.platform_id),
            content={
                "venue_name": body.venue_name,
                "dish_count": len(body.menu.all_dishes()),
            },
            payload={
                "upload": {**upload, "menu": to_json(body.menu)},
                "analysis": analysis,
            },
            now=datetime.now(UTC),
        )
    except StoreFullError:
        logger.info("menus store source=%s refused=storeFull", body.source)
        raise BackendError(413, "payloadTooLarge") from None
    logger.info("menus store source=%s queued=replacement", body.source)
    response.status_code = status.HTTP_202_ACCEPTED
    return MenuStoredResponse(
        created=False, submission_count=submission_count, queued=True
    )


async def put_menu(
    request: Request,
    body: MenuUploadRequest,
    *,
    shared: dict[str, Any] | None,
    origin: str | None,
    mode: UploadMode,
) -> Upserted:
    """Writes ``body``'s menu with ``shared`` (an analysis as the store
    keeps it), as far as ``mode`` lets it (``app.store.uploads``), and
    forgets the map cells it changed. Raises the 422 or 413 the routes
    answer. Also used when the owner approves a queued replacement
    (D62)."""
    store: Store = request.app.state.store
    try:
        stored = await store.menus.upsert(
            source=body.source,
            platform_id=body.platform_id,
            venue_name=body.venue_name,
            city=body.city,
            menu=to_json(body.menu),
            analysis=shared,
            now=datetime.now(UTC),
            latitude=body.latitude,
            longitude=body.longitude,
            address=body.address,
            place_id=body.place_id,
            origin=origin,
            mode=mode,
        )
    except ValueError:
        raise _body_error(("body",), "NaN and Infinity are not JSON") from None
    except StoreFullError:
        logger.info("menus store source=%s refused=storeFull", body.source)
        raise BackendError(413, "payloadTooLarge") from None
    if stored.refused:
        return stored
    # The map cells this upload changed are read again on their next ask.
    request.app.state.map_tile_cache.forget(stored.cells)
    # What its pin says under other preferences, if its facts are known (D64).
    await fit_from_cache(request, body.menu)
    return stored


def _stored(
    response: Response, body: MenuUploadRequest, stored: Upserted, *, analysed: bool
) -> MenuStoredResponse:
    """The answer for a menu the store kept: 201 created, 200 refreshed."""
    logger.info(
        "menus store source=%s created=%s analysis=%s",
        body.source,
        stored.created,
        "stored" if analysed else "none",
    )
    if not stored.created:
        response.status_code = status.HTTP_200_OK
    return MenuStoredResponse(
        created=stored.created, submission_count=stored.submission_count
    )


@router.post(
    "/admin/seed-menus",
    response_model=MenuStoredResponse,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(require_admin)],
    responses={
        status.HTTP_200_OK: {
            "model": MenuStoredResponse,
            "description": "The menu was already stored and has been refreshed",
        },
        **_POST_ERRORS,
        **{code: {"model": ErrorResponse} for code in (401, 503)},
    },
    openapi_extra=_POST_OPENAPI,
)
async def store_seed_menu(request: Request, response: Response) -> MenuStoredResponse:
    """The operator's seed (D49): one restaurant's own website menu, stored
    exactly as ``POST /v1/menus`` stores it but with its pin marked
    ``seed``, "added by KetoClub" (#649). Guarded by ``ADMIN_TOKEN``
    (:func:`app.routers.admin.require_admin`), so no public upload can
    claim the mark; it takes no install id and spends no install's rate
    limit, nor the server-wide write cap (D56). Only a ``website`` menu with
    no ``origin`` of its own is taken: the seed reads restaurants' own
    sites, never a platform's. Unlike a public upload, its analysis is
    stored as sent (D55): only the operator can send one."""
    settings = request.app.state.settings
    raw = await _read_capped_body(request, settings.MENU_STORE_MAX_BODY_BYTES)
    body = _parse(raw)
    if body.source != "website":
        raise _body_error(("body", "source"), "a seed menu is a website menu")
    if body.origin is not None:
        raise _body_error(("body", "origin"), "a seed menu names no origin")
    unserved = await _unserved_language(body.menu)
    if unserved is not None:
        logger.info("menus seed refused=unsupportedLanguage")
        raise UnsupportedLanguage(unserved)
    # The operator's own analysis (Keton's, made by the seed's read step):
    # the route is ADMIN_TOKEN's, so it is trusted as the server's (D55).
    stored = await put_menu(
        request,
        body,
        shared=shared_analysis(body.analysis),
        origin="seed",
        mode="merge",
    )
    return _stored(response, body, stored, analysed=body.analysis is not None)


@router.get(
    "/menus/{source}/{platform_id:path}",
    response_model=StoredMenuResponse,
    dependencies=[Depends(reject_authorization)],
    responses={status_code: {"model": ErrorResponse} for status_code in (400, 404)},
)
async def read_menu(
    request: Request,
    source: MenuStoreSource,
    platform_id: Annotated[
        str, Path(min_length=1, max_length=MENU_STORE_MAX_PLATFORM_ID)
    ],
) -> StoredMenuResponse:
    """The stored menu for ``(source, platform_id)``, or 404 ``menuNotFound``.

    A stored analysis naming an engine this server no longer has (#557) is
    served as none: ``analysis`` and ``score`` are both null
    (:func:`app.services.menu_store.served_analysis`).
    """
    store: Store = request.app.state.store
    row = await store.menus.get(source, platform_id)
    if row is None:
        raise BackendError(404, "menuNotFound")
    analysis = menu_store.served_analysis(row.analysis_json)
    return StoredMenuResponse(
        source=source,
        platform_id=row.platform_id,
        venue_name=row.venue_name,
        city=row.city,
        menu=menu_store.from_json(row.menu_json),
        analysis=analysis,
        dish_count=row.dish_count,
        score=None if analysis is None else row.score,
        first_seen_at=row.first_seen_at,
        last_seen_at=row.last_seen_at,
        submission_count=row.submission_count,
    )
