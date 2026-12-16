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
without its ``options``. The store replaces a menu and its analysis
together, so a weaker upload (no analysis where one is stored) only counts
as a sighting.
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

from app.errors import BackendError
from app.keto.language import MenuLanguage, menu_language
from app.keto.models import Menu, MenuAnalysed, to_json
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
from app.services.install_id import require_install_id
from app.services.rate_limit import RateLimiter
from app.services.write_cap import StoreWriteCap
from app.store.base import Store, StoreFullError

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


def _unserved_language(menu: Menu) -> MenuLanguage | None:
    """The language of ``menu`` when no engine answers it yet (D40, #632),
    which the app never uploads; else None."""
    language = menu_language(menu)
    return None if serves_language(language) else language


@router.post(
    "/menus",
    response_model=MenuStoredResponse,
    status_code=status.HTTP_201_CREATED,
    # App Check (D52): counted under monitor, required under
    # enforce-writes (401 appCheckRequired), nothing under off.
    dependencies=[Depends(reject_authorization), Depends(check_app_check)],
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
async def store_menu(
    request: Request,
    response: Response,
    install_id: Annotated[str, Depends(require_install_id)],
) -> MenuStoredResponse:
    """Insert (201) or refresh (200) the stored menu for the body's venue."""
    settings = request.app.state.settings
    raw = await _read_capped_body(request, settings.MENU_STORE_MAX_BODY_BYTES)
    body = _parse(raw)
    unserved = _unserved_language(body.menu)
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
    return await _upsert(request, response, body, analysis=analysis, origin=body.origin)


async def _upsert(
    request: Request,
    response: Response,
    body: MenuUploadRequest,
    *,
    analysis: MenuAnalysed | None,
    origin: str | None,
) -> MenuStoredResponse:
    """Store ``body``'s menu with ``analysis`` beside it and ``origin`` as
    its pin's mark: 201 created, 200 refreshed. Shared by the public upload
    (the server's own analysis, D55) and the operator's seed (its own)."""
    # The analysis is stored without its ``options`` (the limit and toggles
    # it was made under), as the D25 routes store it (#688).
    shared: dict[str, Any] | None = None
    if analysis is not None:
        shared = to_json(analysis)
        shared.pop("options", None)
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
        )
    except ValueError:
        raise _body_error(("body",), "NaN and Infinity are not JSON") from None
    except StoreFullError:
        logger.info("menus store source=%s refused=storeFull", body.source)
        raise BackendError(413, "payloadTooLarge") from None
    # The map cells this upload changed are read again on their next ask.
    request.app.state.map_tile_cache.forget(stored.cells)

    logger.info(
        "menus store source=%s created=%s analysis=%s",
        body.source,
        stored.created,
        "none" if analysis is None else "stored",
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
    unserved = _unserved_language(body.menu)
    if unserved is not None:
        logger.info("menus seed refused=unsupportedLanguage")
        raise UnsupportedLanguage(unserved)
    # The operator's own analysis (Keton's, made by the seed's read step):
    # the route is ADMIN_TOKEN's, so it is trusted as the server's (D55).
    return await _upsert(request, response, body, analysis=body.analysis, origin="seed")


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
