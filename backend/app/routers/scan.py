"""``POST /scan``: photographed or PDF pages of one menu (D15, D22, D25, D33;
#334, #557, #506, #507).

The body is ``ScanRequest {pages: [{mimeType, data}], options}``: each page
one of ``image/jpeg``, ``image/png``, ``image/webp`` or ``application/pdf``
(anything else is 422), ``data`` strict standard base64. The body is read by
hand under a cap sized for the largest valid request (every allowed page at
``SCAN_MAX_PAGE_BYTES``, plus base64's third and some slack: about 24 MiB,
under Cloud Run's 32, D35), so a larger one is 413 ``payloadTooLarge``
before any parsing; a valid-sized body with more than ``SCAN_MAX_PAGES``
pages is FastAPI's 422, and one with a page over ``SCAN_MAX_PAGE_BYTES``
once decoded is 413 ``tooLarge``, which the app names as such. The app
shrinks a PDF over the page cap before sending it, so neither 413 is
expected from it.

The pages are read with no tokens and classified by
``app.services.scan.scan`` (D33, #506): a PDF's text layer, else Tesseract,
then the structurer, then the analysis cache, Keton and the rule engine
(D31), as a pasted menu is classified. The answer is
``ScannedMenuResponse {menu, analysis}``: ``menu.venueRef`` is
``scan/<fingerprint hex>``, every dish carries its ``page`` (D22) and price
0.0, and ``X-KetoClub-Cache`` says where the analysis came from. The
optional ``tooSmallPages`` (#565), present only when not empty, lists the
pages (from 1) whose photograph was too small to read well, and the optional
``unreadPages``, likewise, the pages nothing was read from. Pages that
needed Tesseract when the server has none, with nothing else read, are 503
``notConfigured`` (the app says reading photographs is not available yet,
#557); pages with no dish in them are 422 ``noDishesFound``, or, where the
reading shows why (#588), 422 ``tooSmall`` (a photo too small to read; the
body adds ``tooSmallPages`` and, when any, ``unreadPages``) or 422
``noText`` (no writing on any page). Pages whose menu is in a language no
engine answers yet (D40, English) are 422 ``unsupportedLanguage``
(``otherLanguage`` in neither Hebrew nor English, #632), with no
improvement job queued. A reader with no room or no time is 503 ``busy`` or
504 ``timeout`` (#764, ``app.services.scan``). Nothing is sent
anywhere (Keton spends this install's Keton bucket, as for a paste), and
the pages are never stored. This route never
writes ``stored_menus``: the client's own upload rule covers a scan.

With ``SCAN_PHOTO_READER=surya`` and an improver configured, an answer whose
pages Tesseract read also carries ``improvement: {id, state: "queued"}``:
the same pages queued to be read again in the background (#567,
``app.services.scan_improve``), polled at ``GET /v1/scan/improvements/{id}``
(``app.routers.scan_improvements``). Without one, an analysis that left
dishes past ``KETON_MAX_DISHES`` to the rule engine carries the second pass
judging them, ``improvement: {id, state: "queued", kind: "dishes"}`` (D38).
The key is absent otherwise.
"""

from typing import Annotated, Any, Final

from fastapi import APIRouter, Depends, Request, Response
from fastapi.exceptions import RequestValidationError

from app.config import Settings
from app.errors import BackendError
from app.schemas import (
    MAX_SCAN_PAGES,
    ErrorResponse,
    ScanImprovementTicket,
    ScanRequest,
    ScanResponse,
)
from app.services.auth import reject_authorization
from app.services.classify import ClassifyContext
from app.services.install_id import require_install_id
from app.services.request_body import parse_body, read_capped_body
from app.services.scan import PageBytes, ScanReader, scan

router = APIRouter()

# Per page: the JSON around one ``{mimeType, data}`` object. For the whole
# body: the options and the braces, with room to spare.
_PAGE_OVERHEAD_BYTES: Final = 256
_BODY_OVERHEAD_BYTES: Final = 64 * 1024

# The body is read by hand, so the schema is declared for the OpenAPI page.
_OPENAPI: dict[str, Any] = {
    "requestBody": {
        "required": True,
        "content": {
            "application/json": {"schema": ScanRequest.model_json_schema(by_alias=True)}
        },
    }
}


def max_scan_body_bytes(settings: Settings) -> int:
    """The largest body a valid scan can be: every allowed page at
    ``SCAN_MAX_PAGE_BYTES``, base64-encoded (4 characters per 3 bytes,
    padded), plus the JSON around it."""
    pages = min(settings.SCAN_MAX_PAGES, MAX_SCAN_PAGES)
    encoded_page = 4 * -(-settings.SCAN_MAX_PAGE_BYTES // 3)
    return pages * (encoded_page + _PAGE_OVERHEAD_BYTES) + _BODY_OVERHEAD_BYTES


@router.post(
    "/scan",
    response_model=ScanResponse,
    dependencies=[Depends(reject_authorization)],
    responses={
        status: {"model": ErrorResponse} for status in (400, 413, 422, 429, 503, 504)
    },
    openapi_extra=_OPENAPI,
)
async def scan_menu(
    request: Request,
    response: Response,
    install_id: Annotated[str, Depends(require_install_id)],
) -> ScanResponse:
    """The menu the body's pages show, its analysis, and the improvement
    job reading them again when one was queued (#567)."""
    settings: Settings = request.app.state.settings
    # The body, then its base64, are let go as soon as they are read: a scan
    # that waits for its turn holds its decoded pages alone (#769).
    raw = await read_capped_body(request, max_scan_body_bytes(settings))
    body = parse_body(ScanRequest, raw)
    del raw
    if any(page.decoded_size > settings.SCAN_MAX_PAGE_BYTES for page in body.pages):
        # The server answered, and the page is too large for it: never read
        # as "could not be reached" (D35).
        raise BackendError(413, "tooLarge")
    violation = body.page_bound_violation(
        settings.SCAN_MAX_PAGES, settings.SCAN_MAX_PAGE_BYTES
    )
    if violation is not None:
        # FastAPI's own 422 shape; the message names the bound, never a page.
        raise RequestValidationError(
            [
                {
                    "type": "value_error",
                    "loc": ("body", "pages"),
                    "msg": violation,
                    "input": None,
                }
            ]
        )

    options = body.options.snapshot()
    pages = [PageBytes(page.content()) for page in body.pages]
    del body
    result = await scan(
        pages, options, ClassifyContext.of(request, install_id), ScanReader.of(request)
    )
    response.headers["X-KetoClub-Cache"] = result.cache
    job_id = request.app.state.scan_improvements.offer(pages, result, options)
    # One ticket per answer: a better reading of the pages is classified in
    # the background and so judges every dish itself; without one, the
    # second pass over dishes past KETON_MAX_DISHES (D38).
    improvement = (
        ScanImprovementTicket(id=job_id)
        if job_id is not None
        else ScanImprovementTicket.for_dishes(
            request.app.state.menu_improvements.offer(result.tail)
        )
    )
    return ScanResponse(
        menu=result.menu,
        analysis=result.analysis,
        too_small_pages=list(result.too_small_pages) or None,
        unread_pages=list(result.unread_pages) or None,
        improvement=improvement,
    )
