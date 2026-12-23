"""FastAPI application factory.

``create_app`` builds the app; the module-level ``app`` is what
``uvicorn app.main:app`` serves. Tests call ``create_app`` directly with a
``Settings`` override (an in-memory database, no keys) instead of touching
environment variables, so tests never share state through the process-wide
``get_settings`` cache.
"""

import asyncio
import logging
import socket
import time
from collections.abc import AsyncGenerator, Sequence
from contextlib import asynccontextmanager
from datetime import UTC, datetime

import httpx
from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware

from app import __version__
from app.accounts.identity import identity_provider_for
from app.accounts.users import user_repository_for
from app.config import Settings, get_settings
from app.confirmations.repository import confirmation_repository_for
from app.errors import (
    BackendError,
    UnhandledErrorMiddleware,
    handle_backend_error,
    handle_validation_error,
)
from app.logs import configure_logging
from app.model.runtime_state import (
    KETON_OFF,
    NO_BUNDLE,
    ModelNotConfigured,
    ModelState,
)
from app.moderation.contributions import contribution_repository_for
from app.reading.reader import PageReader
from app.reading.tesseract import configured as tesseract_configured
from app.routers import (
    account,
    admin,
    classify,
    confirmations,
    facts,
    health,
    map_config,
    map_tiles,
    menus,
    moderation_admin,
    moderation_reminder,
    places,
    reports,
    restaurants,
    scan,
    scan_improvements,
    suggestions,
    text_menu,
    website,
    website_menu,
)
from app.services.admin_guard import AdminGuard
from app.services.app_check import APP_CHECK_HEADER, app_check_verifier_for
from app.services.cache_purge import PURGE_INTERVAL_SECONDS
from app.services.facts import MenuLocks
from app.services.facts_budget import SpendCap
from app.services.facts_extract import extractor_for
from app.services.ip_rate_limit import IpRateLimitMiddleware
from app.services.metrics import Metrics
from app.services.places import redact_geocoder_queries
from app.services.prediction_log import prediction_log_for
from app.services.rate_limit import RateLimiter, WindowLimiter
from app.services.request_logging import RequestLoggingMiddleware
from app.services.scan import ScanSlots
from app.services.scan_improve import (
    ImprovementQueue,
    MenuImprovementQueue,
    configured_improver,
)
from app.services.security_headers import SecurityHeadersMiddleware
from app.services.store_analysis import own_analysis
from app.services.surya_improver import BackgroundClassifier
from app.services.surya_server import surya_reader
from app.services.tile_cache import TileCache
from app.services.trusted_host import AllowedHostsMiddleware
from app.services.website_transport import shared_ssl_context, website_client
from app.services.write_cap import StoreWriteCap
from app.store.base import Store
from app.store.factory import build_store
from app.store.sql import SqlStore

# "No daily cap" expressed as a bound no real install could reach in a day,
# so a minute-window-only limiter's day window never binds.
_NO_DAILY_CAP = 10**9


async def resolve_host_addresses(host: str) -> list[str]:
    """Every IP address ``host`` resolves to, for the website route's
    public-address check (D19). Tests replace ``app.state.resolve_host``.
    """
    infos = await asyncio.get_running_loop().getaddrinfo(
        host, None, type=socket.SOCK_STREAM
    )
    return [str(info[4][0]) for info in infos]


async def _purge_periodically(store: Store) -> None:
    """Delete expired cache rows every ``PURGE_INTERVAL_SECONDS`` (#272).
    The Firestore store deletes nothing here: its TTL policy does (D47)."""
    while True:
        await asyncio.sleep(PURGE_INTERVAL_SECONDS)
        try:
            await store.purge_expired(datetime.now(UTC))
        except Exception:  # noqa: BLE001 - housekeeping must never stop the app
            logging.getLogger("ketoclub.cache").warning("cache purge failed")


ADDRESS_FORGET_INTERVAL_SECONDS = 60.0
"""How often the per-address limiters drop what has expired (D52), so an
address's digest outlives its window by at most this much even when no
request comes in."""


async def _forget_addresses_periodically(
    limiters: Sequence[WindowLimiter], guard: AdminGuard
) -> None:
    """Drop expired per-address entries every
    ``ADDRESS_FORGET_INTERVAL_SECONDS`` (D52): each of ``limiters`` (the
    light and heavy buckets, D59), then ``guard``."""
    while True:
        await asyncio.sleep(ADDRESS_FORGET_INTERVAL_SECONDS)
        for limiter in limiters:
            limiter.forget_expired()
        guard.forget_expired()


def _load_keton(settings: Settings) -> ModelState:
    """The Keton bundle at ``MODEL_BUNDLE_PATH``, loaded once (#522).

    Unset: :data:`NO_BUNDLE`, and the runtime module (with numpy, ONNX
    Runtime and the tokenizer) is never imported. ``CLASSIFIER_ENGINE=off``
    is the kill switch (#536): :data:`KETON_OFF`, nothing is loaded or
    imported even with a path set. A bundle that fails to load logs one line
    with the reason and is ``notConfigured``.

    With ``MODEL_BUNDLE_SHA256`` or ``MODEL_BUNDLE_VERSION`` set (#520) the
    bundle is checked against that pin before anything is loaded; a bundle
    that does not match is ``notConfigured`` like any other load failure.
    With neither set nothing is hashed. Blocks (hashing a 563 MB graph and
    loading it): the lifespan runs it in a worker thread.
    """
    if not settings.MODEL_BUNDLE_PATH:
        return NO_BUNDLE
    if not settings.keton_selected:
        return KETON_OFF
    from app.model.bundle_pin import bundle_pin
    from app.model.runtime import open_bundle

    state = open_bundle(
        settings.MODEL_BUNDLE_PATH,
        batch_size=settings.MODEL_BATCH_SIZE,
        threads=settings.MODEL_THREADS,
        pin=bundle_pin(settings.MODEL_BUNDLE_SHA256, settings.MODEL_BUNDLE_VERSION),
    )
    logger = logging.getLogger("ketoclub.model")
    if isinstance(state, ModelNotConfigured):
        logger.warning("keton bundle not loaded: %s", state.reason)
    else:
        logger.info(
            "keton bundle loaded: %s %s",
            state.runtime.name,
            state.runtime.version,
        )
    return state


def create_app(settings: Settings | None = None) -> FastAPI:
    """Build a configured ``FastAPI`` app.

    ``settings`` defaults to the process-wide cached settings; passing one
    explicitly (as tests do) keeps the lifespan, the health route and the
    caller all reading the same instance.
    """
    resolved_settings = settings or get_settings()
    configure_logging()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncGenerator[None, None]:
        # The store (D47): on SQL, the engine is built and the tables
        # prepared (created, columns added, retired tables and platform
        # menus dropped, stale counts refreshed); on Firestore nothing
        # blocks, and stale counts are refreshed in the background.
        store: Store = app.state.store
        await store.open()
        if isinstance(store, SqlStore):
            # Tests and tools read the SQL tables directly.
            app.state.engine = store.engine
        # The contributors' own records (D50), in the same store.
        app.state.users = user_repository_for(store)
        # The dish confirmations' counts and marks (#656), in the same store.
        app.state.confirmations = confirmation_repository_for(store)
        # The review queue and its log (#660), in the same store.
        app.state.contributions = contribution_repository_for(store)
        app.state.http_client = httpx.AsyncClient(
            verify=shared_ssl_context(trust_env=True)
        )
        # The website routes' own client (#267): it dials only the public
        # addresses it resolved, ignores HTTP(S)_PROXY, and resolves through
        # ``app.state.resolve_host`` so tests can stand in for DNS.
        app.state.website_http_client = website_client(
            lambda host: app.state.resolve_host(host),
            app.state.website_network_backend,
        )
        # Off the event loop (#520): a pinned bundle is hashed before it loads.
        app.state.keton = await asyncio.to_thread(_load_keton, resolved_settings)
        # How many Keton inferences run at once (#527). Built inside the
        # lifespan so it belongs to the event loop that serves the requests.
        app.state.keton_slots = asyncio.Semaphore(
            resolved_settings.MODEL_MAX_CONCURRENT_INFERENCES
        )
        # The rule engine judges one part of one menu at a time (#761).
        app.state.rules_slots = asyncio.Semaphore(1)
        # How many scans are read at once (D33, #506), on the same loop,
        # and how many wait for their turn (#764, #769).
        app.state.scan_slots = ScanSlots(
            resolved_settings.SCAN_MAX_CONCURRENT_READS,
            resolved_settings.SCAN_MAX_WAITING,
        )
        # Keton's prediction log (#535, D47): the store's predictions when
        # PREDICTION_LOG_ENABLED is set and Keton is on, else a null log.
        # It counts its writes in the app's counters (#553), the ones
        # ClassifyContext.metrics carries.
        app.state.prediction_log = prediction_log_for(
            resolved_settings, store.predictions, app.state.metrics
        )
        await store.purge_expired(datetime.now(UTC))
        purger = asyncio.create_task(_purge_periodically(store))
        forgetter = asyncio.create_task(
            _forget_addresses_periodically(
                (app.state.ip_light_rate_limiter, app.state.ip_rate_limiter),
                app.state.admin_guard,
            )
        )
        # A scan read again is classified on this loop (#561), then the
        # scan improvement workers start (#567); none when off.
        app.state.background_classifier.bind(asyncio.get_running_loop())
        app.state.scan_improvements.start()
        # The second pass over dishes past KETON_MAX_DISHES (D38).
        app.state.menu_improvements.start()
        try:
            yield
        finally:
            await app.state.menu_improvements.aclose()
            await app.state.scan_improvements.aclose()
            purger.cancel()
            forgetter.cancel()
            await app.state.prediction_log.aclose()
            await app.state.website_http_client.aclose()
            await app.state.http_client.aclose()
            await store.aclose()

    app = FastAPI(
        title="KetoClub backend",
        version=__version__,
        lifespan=lifespan,
    )
    app.state.settings = resolved_settings
    # The store (D47): SQL or Firestore by STORE_BACKEND. Built here, so a
    # test can swap it before the lifespan opens it; building opens nothing.
    app.state.store = build_store(resolved_settings)
    # The map's tiles and clusters, kept in memory per cell (D47).
    app.state.map_tile_cache = TileCache(resolved_settings.MAP_TILES_CACHE_SECONDS)
    # Built here rather than in the lifespan so a test can reach it before the
    # first request; in memory, so it resets whenever the process restarts.
    app.state.rate_limiter = RateLimiter(
        per_minute=resolved_settings.RATE_LIMIT_PER_MINUTE,
        per_day=resolved_settings.RATE_LIMIT_PER_DAY,
    )
    # The per-address buckets (D52, split by D59), beside the per-install
    # ones: the light reads IP_LIGHT_RATE_LIMIT_PER_MINUTE in any minute,
    # every other request IP_RATE_LIMIT_PER_MINUTE, the address held as a
    # keyed digest for at most a minute. Which request spends which is
    # ip_rate_limit.ROUTE_BUCKETS; IpRateLimitMiddleware spends them.
    app.state.ip_light_rate_limiter = WindowLimiter(
        limit=resolved_settings.IP_LIGHT_RATE_LIMIT_PER_MINUTE
    )
    app.state.ip_rate_limiter = WindowLimiter(
        limit=resolved_settings.IP_RATE_LIMIT_PER_MINUTE
    )
    # Wrong admin tokens per address (D52): 5 in 15 minutes block it.
    app.state.admin_guard = AdminGuard()
    # Keton's bucket (#527): spent only just before a Keton inference, never
    # on an analysis-cache hit, never for a rules-only result. An empty one
    # is the rule engine stamped rateLimited on every route (#557).
    app.state.keton_rate_limiter = RateLimiter(
        per_minute=resolved_settings.KETON_RATE_LIMIT_PER_MINUTE,
        per_day=resolved_settings.KETON_RATE_LIMIT_PER_DAY,
    )
    # The rule engine's (#761): spent by every rules answer.
    app.state.rules_rate_limiter = RateLimiter(
        per_minute=resolved_settings.RULES_RATE_LIMIT_PER_MINUTE,
        per_day=resolved_settings.RULES_RATE_LIMIT_PER_DAY,
    )
    # The website route's limits (D19): per site across every install, so
    # KetoClub never hammers one restaurant, and per install, so the route
    # is no open proxy. Minute windows only.
    app.state.website_host_limiter = RateLimiter(
        per_minute=resolved_settings.WEBSITE_HOST_RATE_LIMIT_PER_MINUTE,
        per_day=_NO_DAILY_CAP,
    )
    app.state.website_install_limiter = RateLimiter(
        per_minute=resolved_settings.WEBSITE_RATE_LIMIT_PER_MINUTE,
        per_day=_NO_DAILY_CAP,
    )
    # The place search's own bucket (#449), minute window only: it protects
    # the public Photon instance's fair use.
    app.state.place_search_rate_limiter = RateLimiter(
        per_minute=resolved_settings.PLACE_SEARCH_RATE_LIMIT_PER_MINUTE,
        per_day=_NO_DAILY_CAP,
    )
    # The map's area and restaurant reads (#652), minute window only.
    app.state.restaurants_rate_limiter = RateLimiter(
        per_minute=resolved_settings.RESTAURANTS_RATE_LIMIT_PER_MINUTE,
        per_day=_NO_DAILY_CAP,
    )
    # The account routes (D50): their own minute limiter, spent before a
    # token is verified, and the Firebase identity provider, None without
    # FIREBASE_PROJECT_ID. Building it imports nothing; tests swap a fake.
    app.state.account_rate_limiter = RateLimiter(
        per_minute=resolved_settings.ACCOUNT_RATE_LIMIT_PER_MINUTE,
        per_day=_NO_DAILY_CAP,
    )
    app.state.identity = identity_provider_for(resolved_settings.FIREBASE_PROJECT_ID)
    app.state.moderation_reminder_clock = moderation_reminder.ReminderClock()
    # Reports (#660): their own bucket, both windows, since a report needs
    # no account.
    app.state.report_rate_limiter = RateLimiter(
        per_minute=resolved_settings.REPORT_RATE_LIMIT_PER_MINUTE,
        per_day=resolved_settings.REPORT_RATE_LIMIT_PER_DAY,
    )
    # Suggestions (#662): a signed-in diner's, their own bucket.
    app.state.suggestion_rate_limiter = RateLimiter(
        per_minute=resolved_settings.SUGGESTION_RATE_LIMIT_PER_MINUTE,
        per_day=resolved_settings.SUGGESTION_RATE_LIMIT_PER_DAY,
    )
    # App Check on the writes (D52): None when APP_CHECK_MODE is off, and
    # building it imports nothing. Tests swap a fake verifier.
    app.state.app_check = app_check_verifier_for(
        resolved_settings.APP_CHECK_MODE, resolved_settings.FIREBASE_PROJECT_ID
    )
    # The map's tiles and clusters (D47), minute window only.
    app.state.map_tiles_rate_limiter = RateLimiter(
        per_minute=resolved_settings.MAP_TILES_RATE_LIMIT_PER_MINUTE,
        per_day=_NO_DAILY_CAP,
    )
    # Dish confirmations (#656): the writes per minute and per day, the
    # reads per minute only.
    app.state.confirmations_rate_limiter = RateLimiter(
        per_minute=resolved_settings.CONFIRMATIONS_RATE_LIMIT_PER_MINUTE,
        per_day=resolved_settings.CONFIRMATIONS_RATE_LIMIT_PER_DAY,
    )
    app.state.confirmations_read_rate_limiter = RateLimiter(
        per_minute=resolved_settings.CONFIRMATIONS_READ_RATE_LIMIT_PER_MINUTE,
        per_day=_NO_DAILY_CAP,
    )
    # The classification counters (#539): in memory, labelled only with
    # closed-set names, reset whenever the process restarts; read through
    # GET /v1/admin/metrics.
    app.state.metrics = Metrics()
    # The server-wide cap on menu-store writes (D56, #705), across every
    # client: in memory, counted in the metrics above.
    app.state.store_write_cap = StoreWriteCap(
        per_hour=resolved_settings.MENU_STORE_WRITES_PER_HOUR,
        per_day=resolved_settings.MENU_STORE_WRITES_PER_DAY,
        metrics=app.state.metrics,
    )
    # Dish facts a paid model reads (D64): the month's money, held in the
    # store; the extractor, None while FACTS_ENGINE is off; one lock a menu,
    # so no menu is paid for twice at once; and the per-install bucket. A
    # FACTS_MODEL the price table does not have stops the server here.
    app.state.facts_spend = SpendCap(
        resolved_settings.FACTS_MONTHLY_BUDGET_USD,
        lambda: app.state.store.spend,
        metrics=app.state.metrics,
    )
    app.state.facts_extractor = extractor_for(
        resolved_settings,
        app.state.facts_spend,
        lambda: app.state.http_client,
        app.state.metrics,
    )
    app.state.facts_locks = MenuLocks()
    app.state.facts_rate_limiter = RateLimiter(
        per_minute=resolved_settings.FACTS_RATE_LIMIT_PER_MINUTE,
        per_day=resolved_settings.FACTS_RATE_LIMIT_PER_DAY,
    )
    # What the shared store keeps as an upload's analysis (D55, #704): the
    # server's own, never the uploader's. A test swaps it for a stand-in
    # engine.
    app.state.store_analysis = own_analysis
    # The scan reader (D33, #506): a PDF's text layer, else Tesseract when
    # TESSERACT_CMD names one. Built here so a test can swap it (a fake
    # Tesseract runner) before the first request; it starts nothing.
    tesseract = tesseract_configured(
        resolved_settings.TESSERACT_CMD,
        resolved_settings.TESSDATA_DIR,
        resolved_settings.OCR_PAGE_TIMEOUT_SECONDS,
    )
    app.state.page_reader = PageReader(
        tesseract=tesseract, word_fix=resolved_settings.SCAN_WORD_FIX
    )
    # The second photo reader (#564): None unless SCAN_PHOTO_READER=surya.
    # /v1/scan never waits for it: only the background job (#561) calls it.
    # It starts nothing and sends nothing until a page is read.
    app.state.surya_reader = surya_reader(resolved_settings, tesseract)
    if app.state.surya_reader is not None:
        app.state.metrics.attach_photo_reader(app.state.surya_reader.counters.snapshot)
    # Classifies a scan read again, on the loop the lifespan binds (#561).
    app.state.background_classifier = BackgroundClassifier(app.state)
    # Scans read again in the background (#561, #567): inert unless
    # SCAN_PHOTO_READER is surya, when the improver is Surya's. Built here
    # so a test can swap it (a fake improver) before the lifespan starts it.
    app.state.scan_improvements = ImprovementQueue.from_settings(
        resolved_settings,
        configured_improver(
            resolved_settings,
            app.state.surya_reader,
            app.state.background_classifier,
        ),
        app.state.metrics,
    )
    # The dishes a live Keton answer left past KETON_MAX_DISHES, judged in
    # the background (D38): on unless KETON_BACKGROUND_TAIL is off or Keton
    # is. Built here so a test can swap it before the lifespan starts it.
    app.state.menu_improvements = MenuImprovementQueue.from_settings(
        resolved_settings, app.state.background_classifier, app.state.metrics
    )
    # Polls of GET /v1/scan/improvements/{id}: a minute window only, roomy
    # enough that the app's poll every 20 s is never refused.
    app.state.scan_improve_limiter = RateLimiter(
        per_minute=resolved_settings.SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE,
        per_day=_NO_DAILY_CAP,
    )
    # Photon's URL carries the typed street; httpx's request line must not.
    redact_geocoder_queries(resolved_settings.GEOCODER_BASE_URL)
    app.state.robots_cache = {}
    app.state.website_clock = time.monotonic
    app.state.resolve_host = resolve_host_addresses
    # The network under the website client; None is the real one. Tests set
    # a fake (``httpcore.AsyncMockBackend``) before the lifespan runs.
    app.state.website_network_backend = None
    app.add_exception_handler(BackendError, handle_backend_error)
    app.add_exception_handler(RequestValidationError, handle_validation_error)

    # Added first, so it runs innermost (#270): an exception a route did not
    # handle becomes a 500 body that the request log and CORS both see.
    app.add_middleware(UnhandledErrorMiddleware)
    # The per-address limit (D52): inside the request log, so a refusal is
    # one status=429 request line, and inside CORS, so a refused browser
    # request still carries its CORS headers; a preflight spends nothing.
    app.add_middleware(
        IpRateLimitMiddleware,
        light=app.state.ip_light_rate_limiter,
        heavy=app.state.ip_rate_limiter,
        position=resolved_settings.FORWARDED_FOR_CLIENT_POSITION,
    )
    app.add_middleware(RequestLoggingMiddleware)
    app.add_middleware(
        CORSMiddleware,
        allow_origin_regex=resolved_settings.CORS_ORIGIN_REGEX,
        # PUT and DELETE, and the Authorization header, for the account
        # routes alone (D50): every other route refuses an Authorization
        # header whatever CORS lets through (reject_authorization).
        allow_methods=["GET", "POST", "PUT", "DELETE"],
        allow_headers=[
            "Content-Type",
            "Accept",
            "X-KetoClub-Install-Id",
            "Authorization",
            # The map's tiles are asked again with the ETag they had (D47).
            "If-None-Match",
            # The app's App Check token on its writes (D52).
            APP_CHECK_HEADER,
        ],
        allow_credentials=False,
        # A browser hides every response header from JS unless it is listed
        # here (issue #103): the analysis routes answer
        # X-KetoClub-Cache, and the client needs to read it.
        expose_headers=["X-KetoClub-Cache", "ETag"],
    )
    # Added last, so it runs first (#271): a request naming a host this
    # server is not never reaches CORS, the log or a route.
    app.add_middleware(
        AllowedHostsMiddleware, allowed_hosts=resolved_settings.allowed_hosts
    )
    # The very last, so the very first (D52): every reply, the invalidHost
    # refusal above included, carries the security headers.
    app.add_middleware(SecurityHeadersMiddleware)

    app.include_router(health.router, prefix="/v1")
    app.include_router(website.router, prefix="/v1")
    app.include_router(classify.router, prefix="/v1")
    # Mounted while FACTS_ENGINE is off too (D64): it answers notConfigured.
    app.include_router(facts.router, prefix="/v1")
    app.include_router(text_menu.router, prefix="/v1")
    app.include_router(scan.router, prefix="/v1")
    app.include_router(scan_improvements.router, prefix="/v1")
    app.include_router(website_menu.router, prefix="/v1")
    # Operator-only (#539): 503 until ADMIN_TOKEN is set, then a bearer token.
    app.include_router(admin.router, prefix="/v1")
    # The place search (#449) is opt-out too: disabled, it is a plain 404.
    if resolved_settings.PLACE_SEARCH_ENABLED:
        app.include_router(places.router, prefix="/v1")
    # The menu store (#310) is opt-out: when disabled it is not mounted at
    # all, so its paths are an ordinary 404.
    if resolved_settings.MENU_STORE_ENABLED:
        app.include_router(menus.router, prefix="/v1")
    # Accounts for contributors (D50), opt-out like the store: disabled,
    # /v1/me is a plain 404.
    if resolved_settings.ACCOUNTS_ENABLED:
        app.include_router(account.router, prefix="/v1")
    # Moderation (#660): diners' reports and the operator's review queue,
    # opt-out like the store. The queue is ADMIN_TOKEN's, like /v1/admin/*.
    if resolved_settings.MODERATION_ENABLED:
        app.include_router(reports.router, prefix="/v1")
        app.include_router(moderation_admin.router, prefix="/v1")
        # The owner's daily 48-hour reminder (D63), called by Cloud Scheduler.
        app.include_router(moderation_reminder.router, prefix="/v1")
        # Suggestions need an account to send (#649), so both switches.
        if resolved_settings.ACCOUNTS_ENABLED:
            app.include_router(suggestions.router, prefix="/v1")
    # The map's tile source (D63): always mounted; null values while
    # MAP_TILE_URL_TEMPLATE is empty, so the app keeps its own.
    app.include_router(map_config.router, prefix="/v1")
    # The map's read side of the store (#652), opt-out like the store.
    if resolved_settings.RESTAURANTS_ENABLED:
        app.include_router(restaurants.router, prefix="/v1")
        # The map's tiles and clusters (D47) are the same read side.
        app.include_router(map_tiles.router, prefix="/v1")
    # Dish confirmations (#656), opt-out like the store.
    if resolved_settings.CONFIRMATIONS_ENABLED:
        app.include_router(confirmations.router, prefix="/v1")

    return app


app = create_app()
