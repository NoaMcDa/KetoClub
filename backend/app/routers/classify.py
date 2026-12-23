"""``POST /classify``: a menu the client already holds, analysed (D25, #333).

The body is ``ClassifyRequest {menu, options}`` (camelCase, the Dart
``Menu`` JSON verbatim) and the answer ``ClassifyResponse {analysis}``, a
Dart ``MenuAnalysed`` the client's ``BackendMenuClassifier`` reads with
``tryFrom``. The body is read by hand so its size is checked first: over
``CLASSIFY_MAX_BODY_BYTES`` (768 KiB) is 413 ``payloadTooLarge`` before any
parsing.

The analysis is ``app.services.classify.classify``'s: Keton's, an
analysis-cache hit of it, or the rule engine stamped with its reason (200,
not an error). More than ``CLASSIFY_MAX_DISHES`` dishes is 413
``tooLarge`` (#761), which the app answers with its own rule engine. A menu
with no dish is 422 ``noDishesFound``, and so is a menu
in a language no engine answers yet (D40, English) as 422
``unsupportedLanguage`` (``otherLanguage`` in neither Hebrew nor English,
#632). This route never writes
``stored_menus``: the client's own upload rule covers a menu it already
held (``backend_plan.md`` §3.3).

A Keton answer whose dishes past ``KETON_MAX_DISHES`` took the rule engine's
verdict also carries ``improvement: {id, state: "queued", kind: "dishes"}``
when ``KETON_BACKGROUND_TAIL`` is on (D38): a background job judging those
dishes, polled at ``GET /v1/scan/improvements/{id}``. Absent otherwise.
"""

from typing import Any

from fastapi import APIRouter, Depends, Request, Response

from app.errors import BackendError
from app.schemas import (
    ClassifyRequest,
    ClassifyResponse,
    ErrorResponse,
    ScanImprovementTicket,
)
from app.services.auth import reject_authorization
from app.services.classify import ClassifyContext, classify
from app.services.request_body import parse_body, read_menu_body

router = APIRouter()

# The body is read by hand, so the schema is declared for the OpenAPI page.
_OPENAPI: dict[str, Any] = {
    "requestBody": {
        "required": True,
        "content": {
            "application/json": {
                "schema": ClassifyRequest.model_json_schema(by_alias=True)
            }
        },
    }
}


@router.post(
    "/classify",
    response_model=ClassifyResponse,
    dependencies=[Depends(reject_authorization)],
    responses={status: {"model": ErrorResponse} for status in (400, 413, 422, 429)},
    openapi_extra=_OPENAPI,
)
async def classify_menu(
    request: Request,
    response: Response,
) -> ClassifyResponse:
    """The analysis of the body's menu under the body's options."""
    raw = await read_menu_body(request)
    body = parse_body(ClassifyRequest, raw)

    result = await classify(
        body.menu,
        body.options.snapshot(),
        ClassifyContext.of(request),
    )
    if result is None:
        raise BackendError(422, "noDishesFound")
    response.headers["X-KetoClub-Cache"] = result.cache
    job_id = request.app.state.menu_improvements.offer(result.tail)
    return ClassifyResponse(
        analysis=result.analysis,
        improvement=ScanImprovementTicket.for_dishes(job_id),
    )
