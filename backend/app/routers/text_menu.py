"""``POST /text-menu``: a menu pasted as text, read and analysed (D18, D25,
#333).

The body is ``TextMenuRequest {text, options}``; the text is read by the
port of the Dart ``TextMenuSource`` (``app.keto.text_menu.parse``), so the
menu, its dish ids and its ``scan/<fingerprint hex>`` ref are exactly what
the app's own paste path produces (D18, D23), and pasting the same dishes on
any device is one cache entry there and one analysis-cache entry here.

Text with no dish in it is 422 ``noDishesFound`` with nothing spent, and a
menu in a language no engine answers yet (D40, English) is 422
``unsupportedLanguage`` (``otherLanguage`` in neither Hebrew nor English,
#632), likewise. The
analysis is ``app.services.classify.classify``'s: Keton's or the rule
engine's, stamped with its reason; an empty Keton bucket is the rule engine
stamped ``rateLimited`` (#557), and only the rule engine's own empty bucket
is a 429 (#761). This route never writes
``stored_menus``. An answer that left dishes past ``KETON_MAX_DISHES`` to the
rule engine carries ``improvement`` (``kind: "dishes"``), the second pass
judging them (D38), as ``POST /v1/classify`` does. The body is read by
hand so its size is checked first: over ``TEXT_MENU_MAX_BODY_BYTES`` is 413
``payloadTooLarge`` before any parsing (#689).
"""

import asyncio
from datetime import UTC, datetime
from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response

from app.errors import BackendError
from app.keto import text_menu
from app.schemas import (
    ErrorResponse,
    ScanImprovementTicket,
    ScanResponse,
    TextMenuRequest,
)
from app.services.auth import reject_authorization
from app.services.classify import ClassifyContext, classify, dart_now
from app.services.install_id import require_install_id
from app.services.request_body import (
    json_body_openapi,
    parse_body,
    read_capped_body,
)

router = APIRouter()


@router.post(
    "/text-menu",
    response_model=ScanResponse,
    dependencies=[Depends(reject_authorization)],
    responses={status: {"model": ErrorResponse} for status in (400, 413, 422, 429)},
    openapi_extra=json_body_openapi(TextMenuRequest),
)
async def read_text_menu(
    request: Request,
    response: Response,
    install_id: Annotated[str, Depends(require_install_id)],
) -> ScanResponse:
    """The menu the body's text describes, and its analysis."""
    settings = request.app.state.settings
    raw = await read_capped_body(request, settings.TEXT_MENU_MAX_BODY_BYTES)
    body = parse_body(TextMenuRequest, raw)
    now = datetime.now(UTC)
    # Off the event loop: the longest text allowed takes seconds (#808).
    menu = await asyncio.to_thread(text_menu.parse, body.text, now=dart_now(now))
    if menu is None:
        raise BackendError(422, "noDishesFound")

    result = await classify(
        menu,
        body.options.snapshot(),
        ClassifyContext.of(request, install_id),
        now=now,
    )
    if result is None:  # pragma: no cover - parse never returns an empty menu
        raise BackendError(422, "noDishesFound")
    response.headers["X-KetoClub-Cache"] = result.cache
    job_id = request.app.state.menu_improvements.offer(result.tail)
    return ScanResponse(
        menu=menu,
        analysis=result.analysis,
        improvement=ScanImprovementTicket.for_dishes(job_id),
    )
