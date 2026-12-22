"""``POST /website-menu``: a restaurant's own site, read and analysed in one
request (D19, D25; #334).

The body is ``WebsiteMenuRequest {url, options}``. The route does what the
app's ``WebsiteMenuAdapter`` (``lib/services/menu/website/
website_adapter.dart``) does, with every fetch going through
``app.services.website_fetch.fetch_document`` (public hosts only, robots.txt,
the AI opt-out headers, size caps, the install and per-site budgets: the
``/v1/website/fetch`` rules) and every reading through the port of the Dart
reader (``app.website.adapter``), in a worker thread under
``WEBSITE_PARSE_BUDGET_SECONDS`` (#268):

1. The pasted page is fetched. A PDF is read by the scan path's reader
   (``app.services.scan.read_menu``, D33) as one page.
2. An HTML page is read by ``read_page``: JSON-LD markup or the page's own
   priced text is the menu; a menu link is fetched once (never a second
   hop) and read by ``read_linked_page``, or by the scan path's reader when
   it is a PDF. When the link yields nothing, the page's own text is the
   last resort and the link's failure the answer only when there is none
   (``finish_after_link``).
3. The menu, from a page or a PDF, is addressed to the site and analysed
   by ``app.services.classify.classify`` under source ``website``: an empty
   Keton bucket keeps the menu and answers the rules stamped
   ``rateLimited``; a menu with no dish answers ``analysis: null``, and so
   does a menu in a language no engine answers yet (D40: English), which
   is also never stored. The app reads the language from the menu itself
   and shows its notice.

Since D33 (#506) a PDF is read with no tokens: its text layer, else
Tesseract on its pixels. A PDF whose
pages need Tesseract when the server has none answers 502
``notConfigured``. Any PDF the fetch downloads (up to
``WEBSITE_MAX_PDF_BYTES``, 32 MiB) is read, within the reader's page caps
(D35); one over that cap is the fetch's 413 ``tooLarge``.

The menu is addressed ``website/<normalised url>``, the ref the app gives
the same paste (``app.website.ref``). A returned analysis is also written to
the shared menu store (``stored_menus``, D24) when it is enabled: the menu
and the analysis without its ``options``, keyed by that ref, never by
install id; a store failure is logged and never fails the request. The
write spends the server-wide cap on menu-store writes (D56): once it is
full, the menu is answered and not stored.

Errors are ``{reason, status_code}`` bodies the client's
``BackendMenuAdapter.websiteReasonFor`` maps: every ``/v1/website/fetch``
reason at its status (400 ``invalidUrl``, 403 ``disallowedByRobots`` /
``aiReserved`` (a ``<meta>`` opt-out too), 404 ``notFound``, 413
``tooLarge``, 415 ``unsupportedContent``, 422 ``jsOnlyPage``, 429
``siteRateLimited`` (the site's budget) / ``rateLimited`` (this install's),
502 ``offline`` / ``upstreamStatus`` (no answer) / ``siteRefused`` (the
site turned the reader away, #617), 504 ``timeout``),
404 ``menuNotFound`` (no menu on the site or its one linked page), and, for
a PDF that could not be read, 502 with the ``/v1/scan`` reason
(``notConfigured``) or 422 ``noDishesFound``, or 422 ``otherLanguage``
for a PDF written in another script (Russian, Arabic). The URL travels in the body
and no log line carries it, nor the install id.
"""

import logging
from datetime import UTC, datetime
from typing import Annotated, Any, Final

from fastapi import APIRouter, Depends, Request, Response

from app.errors import BackendError
from app.keto.models import (
    AnalysisOptionsSnapshot,
    Menu,
    MenuAnalysed,
    VenueRef,
    counts_as_analysis,
)
from app.keto.models import to_json as model_to_json
from app.schemas import (
    ErrorResponse,
    ScanImprovementTicket,
    WebsiteMenuRequest,
    WebsiteMenuResponse,
)
from app.services.auth import reject_authorization
from app.services.classify import (
    Classified,
    ClassifyContext,
    RulesRateLimited,
    UnsupportedLanguage,
    classify,
    dart_now,
    scrubbed,
)
from app.services.install_id import require_install_id
from app.services.request_body import json_body_openapi, parse_body, read_capped_body
from app.services.scan import ScanReader, read_menu
from app.services.website_fetch import (
    WebsiteDocument,
    fetch_document,
    run_off_loop,
)
from app.services.write_cap import StoreWriteCap
from app.store.base import Store
from app.website.adapter import (
    DISALLOWED_BY_ROBOTS,
    Failed,
    Located,
    NeedsFetch,
    PdfLink,
    finish_after_link,
    read_linked_page,
    read_page,
)
from app.website.html import DartUri, UriFormatError
from app.website.ref import website_ref

router = APIRouter()

logger = logging.getLogger("ketoclub.website_menu")

_CURRENCY: Final = "ILS"
"""``WebsiteMenuAdapter._currency``: a site's prices are never read."""

_PDF_422_REASONS: Final = frozenset({"noDishesFound", "otherLanguage"})
"""A PDF's read failures that stay 422: the PDF itself holds no menu the
engines answer (#632, R5 T5); every other is the reader's 502."""

_READING_STATUS: Final[dict[str, int]] = {
    "jsOnlyPage": 422,
    "menuNotFound": 404,
}


def _reading_error(failed: Failed) -> BackendError:
    """A failed reading as the route's error. A page's own ``<meta>`` opt-out
    (the reader's ``disallowedByRobots``) is ``aiReserved``, as
    ``/v1/website/fetch`` names it; the client reads both alike."""
    if failed.reason == DISALLOWED_BY_ROBOTS:
        return BackendError(403, "aiReserved")
    return BackendError(_READING_STATUS.get(failed.reason, 404), failed.reason)


class _Context:
    """What one request's reading needs: the request, the install id (for
    the budgets only), the options and the one clock reading."""

    def __init__(
        self,
        request: Request,
        install_id: str,
        options: AnalysisOptionsSnapshot,
        now: datetime,
    ) -> None:
        self.request = request
        self.install_id = install_id
        self.options = options
        self.now = now
        self.now_text = dart_now(now)

    async def fetch(self, url: str) -> WebsiteDocument:
        return await fetch_document(
            self.request, url, self.install_id, judge_page=False
        )

    async def read_pdf(self, document: WebsiteDocument) -> Menu:
        """``WebsiteMenuAdapter._readPdf``: the PDF read by the scan path's
        reader (D33), not yet addressed or analysed. A read failure is 502
        with its reason (``noDishesFound`` and ``otherLanguage``, a PDF in
        another script, stay 422; #632, R5 T5). Any PDF the fetch
        downloaded (up to ``WEBSITE_MAX_PDF_BYTES``) is read, within the
        reader's own page caps: it is read here, not uploaded, so the scan
        page cap does not apply (D35)."""
        try:
            return await read_menu(
                [document.content], ScanReader.of(self.request), now=self.now
            )
        except BackendError as error:
            if error.reason in _PDF_422_REASONS:
                raise
            raise BackendError(502, error.reason) from None


async def _follow(context: _Context, url: DartUri) -> Located | Menu:
    """``WebsiteMenuAdapter._followLink``: the one hop a menu link is worth.
    A PDF goes to the scan path; a page is read for JSON-LD or text but
    never followed further. Raises the hop's own error."""
    document = await context.fetch(url.remove_fragment().to_string())
    if document.kind == "pdf":
        return await context.read_pdf(document)
    page_url = _final_url(document)
    linked = await run_off_loop(
        context.request,
        lambda: read_linked_page(document.page or "", page_url, now=context.now_text),
    )
    if isinstance(linked, Failed):
        raise _reading_error(linked)
    return linked


async def _read(context: _Context, document: WebsiteDocument) -> Located | Menu:
    """``WebsiteMenuAdapter.fetch`` once the pasted page is in hand."""
    if document.kind == "pdf":
        return await context.read_pdf(document)
    page_url = _final_url(document)
    reading = await run_off_loop(
        context.request,
        lambda: read_page(document.page or "", page_url, now=context.now_text),
    )
    if isinstance(reading, Failed):
        raise _reading_error(reading)
    if isinstance(reading, Located):
        return reading
    return await _after_link(context, reading)


async def _after_link(
    context: _Context, pending: NeedsFetch | PdfLink
) -> Located | Menu:
    try:
        return await _follow(context, pending.url)
    except BackendError as error:
        link_failure = Failed(error.reason)
        finished = finish_after_link(pending, link_failure)
        if finished is link_failure:
            raise
    if isinstance(finished, Failed):
        raise _reading_error(finished)
    return finished


def _final_url(document: WebsiteDocument) -> DartUri:
    try:
        return DartUri.parse(document.final_url)
    except UriFormatError:  # pragma: no cover - urlsplit accepted it already
        raise BackendError(400, "invalidUrl") from None


def _stamped(ref: VenueRef, menu: Menu, now_text: str) -> Menu:
    """``WebsiteMenuAdapter._stamp``: the categories under ``ref``, priced
    in ILS, fetched now; any lone surrogate a page carried becomes U+FFFD."""
    raw = scrubbed(model_to_json(menu.model_copy(update={"venue_ref": ref})))
    raw["currency"] = _CURRENCY
    raw["fetchedAt"] = now_text
    raw["venueName"] = None
    return Menu.model_validate(raw)


async def _store(request: Request, menu: Menu, analysis: MenuAnalysed) -> None:
    """Upsert the shared menu store's row for ``menu`` (D24), when enabled.

    The analysis goes in without its ``options``, as the client's own upload
    sends it; nothing here can carry the install id. A failure is logged and
    swallowed: the store is a side effect, never the answer. So is a write
    the server-wide cap refuses (D56): the menu is answered, not stored.
    """
    if not request.app.state.settings.MENU_STORE_ENABLED:
        return
    cap: StoreWriteCap = request.app.state.store_write_cap
    check = cap.spend()
    if not check.allowed:
        logger.info(
            "website_menu store refused=storeRateLimited window=%s",
            check.refused_by,
        )
        return
    # Only an analysis that counts (Keton's) is stored, as the app's own rule
    # says (D24): a rules result never replaces a stored analysis, nor the
    # menu that analysis describes (#688).
    shared: dict[str, Any] | None = None
    if counts_as_analysis(analysis.engine):
        shared = model_to_json(analysis)
        shared.pop("options", None)
    store: Store = request.app.state.store
    try:
        stored = await store.menus.upsert(
            source=menu.venue_ref.source,
            platform_id=menu.venue_ref.platform_id,
            venue_name=None,
            city=None,
            menu=model_to_json(menu),
            analysis=shared,
            now=datetime.now(UTC),
        )
        request.app.state.map_tile_cache.forget(stored.cells)
    except Exception:  # noqa: BLE001 - a side effect must not fail the read
        logger.warning("website_menu store failed")


@router.post(
    "/website-menu",
    response_model=WebsiteMenuResponse,
    dependencies=[Depends(reject_authorization)],
    responses={
        status: {"model": ErrorResponse}
        for status in (400, 403, 404, 413, 415, 422, 429, 502, 504)
    },
    openapi_extra=json_body_openapi(WebsiteMenuRequest),
)
async def read_website_menu(
    request: Request,
    response: Response,
    install_id: Annotated[str, Depends(require_install_id)],
) -> WebsiteMenuResponse:
    """The menu on the body's site, and its analysis. The body is read under
    ``QUERY_MAX_BODY_BYTES``: over it is 413 ``payloadTooLarge`` (#689)."""
    raw = await read_capped_body(
        request, request.app.state.settings.QUERY_MAX_BODY_BYTES
    )
    body = parse_body(WebsiteMenuRequest, raw)
    url = body.url.strip()
    ref = website_ref(url)
    if ref is None:
        raise BackendError(400, "invalidUrl")
    now = datetime.now(UTC)
    options = body.options.snapshot()
    context = _Context(request, install_id, options, now)

    try:
        found = await _read(context, await context.fetch(ref.platform_id))
    except BackendError as error:
        logger.info("website_menu outcome=%s", error.reason)
        raise

    read = (
        found if isinstance(found, Menu) else found.to_menu(ref, now=context.now_text)
    )
    menu = _stamped(ref, read, context.now_text)
    result: Classified | None
    try:
        result = await classify(
            menu,
            options,
            ClassifyContext.of(request, install_id),
            now=now,
        )
    except UnsupportedLanguage:
        # The menu still goes back, unanalysed and unstored (D40).
        result = None
    except RulesRateLimited:
        # So it does when the rule engine's bucket is empty (#761): the app
        # judges a menu that comes with no analysis itself.
        result = None
    analysis = None if result is None else result.analysis
    response.headers["X-KetoClub-Cache"] = "bypass" if result is None else result.cache
    if analysis is not None:
        await _store(request, menu, analysis)
    logger.info(
        "website_menu outcome=menu source=%s classified=%s",
        "pdf" if isinstance(found, Menu) else "page",
        analysis is not None,
    )
    # The second pass over dishes past KETON_MAX_DISHES (D38).
    job_id = request.app.state.menu_improvements.offer(
        None if result is None else result.tail
    )
    return WebsiteMenuResponse(
        menu=menu,
        analysis=analysis,
        improvement=ScanImprovementTicket.for_dishes(job_id),
    )
