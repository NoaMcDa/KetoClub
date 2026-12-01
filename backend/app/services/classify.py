"""Server-side menu classification for the D25 routes (#333).

:func:`classify` is the one path every D25 route that analyses a text menu
takes — ``POST /v1/classify``, ``GET /v1/venue-menus/...``,
``POST /v1/text-menu`` and, from #334, ``POST /v1/website-menu`` — and it
mirrors the client's ``RoutingMenuClassifier`` (``lib/services/classifier/
classifier_router.dart``) behind the shared analysis cache.

There are two orders, chosen by ``CLASSIFIER_ENGINE`` (#527):

* ``keton``: the analysis cache, Keton, then the rule engine, in
  :mod:`app.services.keton_classify`. No Gemini call, no Gemini fallback and
  no step that reads the Gemini key; Keton spends its own bucket, never the
  analysis bucket. A source not listed in ``KETON_SOURCES`` (#536) is the
  rule engine stamped ``notConfigured``, and so is every menu when the
  bundle is missing or failed to load: a server set to ``keton`` never
  falls back to a paid Gemini call. :func:`engine_plan` decides which.
  Each dish of a fresh Keton answer is handed to the prediction log
  (``ClassifyContext.prediction_log``, #535), which never delays or fails
  the answer.
* ``off`` (the default): the analysis cache, Gemini, then the rule engine,
  exactly as before Keton:

1. A menu with no dish has nothing to classify: ``None``, and nothing else
   happens (no cache read, no bucket, no Gemini call, no Keton run), under
   either order.
2. An analysis-cache hit (``app.services.analysis_cache``) answers for free:
   it spends no bucket, makes no Gemini call.
3. No server key is a rules result stamped ``notConfigured``, with no
   bucket spent: no Gemini call was about to be made.
4. The analysis bucket is spent only now, just before the Gemini call. An
   empty bucket either refuses the request (429 ``rateLimited``, for a route
   whose only product is the analysis) or answers with the rules stamped
   ``rateLimited`` (for a route that also fetched a menu), as the caller
   chooses.
5. ``app.services.gemini.complete`` with the text path's prompt and schema
   (``app.keto.prompt``), then ``app.keto.parser.parse``. Any Gemini failure
   (``notConfigured``, ``offline``, ``timeout``, ``rateLimited`` from
   upstream, ``badResponse``) and an unusable reply fall back to the ported
   heuristic stamped ``{"kind": "rules", "reason": <that reason>}``, exactly
   as ``RoutingMenuClassifier`` falls back. Only an ``llm`` analysis is
   written to the analysis cache under this order (a Keton analysis is
   written under its own key, whose ``model`` is ``keton-<version>``).

Every analysis returned carries the request's options snapshot and
``schemaVersion`` 1 (``app.keto.parser.SCHEMA_VERSION``), so the client's
``tryFrom`` and options check accept it as one it made itself.

The install id is used for the analysis bucket and Keton's bucket only: it
is never stored, never logged, and never leaves these modules except as a
limiter's key.
"""

import asyncio
import logging
from dataclasses import dataclass, field
from datetime import UTC, datetime
from typing import Any, Final, Literal

import httpx
from fastapi import Request
from pydantic import ValidationError
from sqlalchemy import Engine
from starlette.concurrency import run_in_threadpool

from app.config import Settings
from app.errors import BackendError
from app.keto import parser, prompt
from app.keto.heuristic import classify_heuristic
from app.keto.models import (
    AnalysedDish,
    AnalysisEngine,
    AnalysisOptionsSnapshot,
    LlmEngine,
    Menu,
    MenuAnalysed,
    RulesEngine,
    counts_as_analysis,
    to_json,
)
from app.keto.text_menu import dart_iso8601, scrub_lone_surrogates
from app.model.runtime_state import ModelReady, ModelState
from app.schemas import ChatRequest
from app.services import analysis_cache, gemini
from app.services.metrics import Metrics
from app.services.prediction_log import NULL_PREDICTION_LOG, PredictionSink
from app.services.rate_limit import RateLimiter

logger = logging.getLogger("ketoclub.classify")

RulesReason = Literal[
    "notConfigured", "offline", "timeout", "rateLimited", "badResponse", "unavailable"
]
"""The reasons a server-side rules fallback is stamped with: the Gemini
client's failure names (``app.services.gemini.CHAT_FAILURE_REASONS``)."""

_RULES_REASONS: Final[dict[str, RulesReason]] = {
    "notConfigured": "notConfigured",
    "offline": "offline",
    "timeout": "timeout",
    "rateLimited": "rateLimited",
    "badResponse": "badResponse",
    "unavailable": "unavailable",
}
"""``gemini.CHAT_FAILURE_REASONS``, typed: a test pins the two equal."""


def _rules_reason(reason: str) -> RulesReason:
    """A Gemini failure's reason, or ``badResponse`` for one it never sends."""
    return _RULES_REASONS.get(reason, "badResponse")


WhenRateLimited = Literal["refuse", "rules"]
"""What an empty analysis bucket means to the caller: ``"refuse"`` raises
429 ``rateLimited``; ``"rules"`` answers with the heuristic stamped
``rateLimited``."""


@dataclass(frozen=True, slots=True)
class ClassifyContext:
    """Everything :func:`classify` reads from the app, bundled once per
    request. ``install_id`` keys ``limiter`` and ``keton_limiter`` and
    nothing else."""

    settings: Settings
    engine: Engine
    http_client: httpx.AsyncClient
    limiter: RateLimiter
    install_id: str
    keton: ModelState
    """The Keton bundle, loaded or not (#522)."""
    keton_limiter: RateLimiter
    """Keton's own bucket (#527); Keton never spends ``limiter``."""
    keton_slots: asyncio.Semaphore
    """Bounds how many Keton inferences run at once (#527)."""
    prediction_log: PredictionSink = NULL_PREDICTION_LOG
    """Where Keton's predictions are logged (#535); never handed
    ``install_id``."""
    metrics: Metrics = field(default_factory=Metrics)
    """The process's counters (#539); never handed ``install_id``."""

    @classmethod
    def of(cls, request: Request, install_id: str) -> "ClassifyContext":
        """The context for one request: the app's settings, database,
        shared HTTP client, analysis bucket (``analysis_rate_limiter``) and
        Keton's bundle, bucket, inference slots and prediction log, and the
        counters (#539)."""
        state = request.app.state
        return cls(
            settings=state.settings,
            engine=state.engine,
            http_client=state.http_client,
            limiter=state.analysis_rate_limiter,
            install_id=install_id,
            keton=state.keton,
            keton_limiter=state.keton_rate_limiter,
            keton_slots=state.keton_slots,
            prediction_log=state.prediction_log,
            metrics=state.metrics,
        )


@dataclass(frozen=True, slots=True)
class Classified:
    """One analysis :func:`classify` returns, and where it came from.

    ``cache`` is ``"hit"`` for an analysis-cache hit, ``"miss"`` for a
    fresh ``llm`` analysis (now cached) and ``"bypass"`` for a rules
    fallback, which is never cached: the route's ``X-KetoClub-Cache``.
    """

    analysis: MenuAnalysed
    cache: Literal["hit", "miss", "bypass"]


def dart_now(now: datetime | None = None) -> str:
    """``now`` (default: the current UTC time) as the Dart
    ``toIso8601String()`` of a UTC ``DateTime`` at millisecond precision:
    ``2026-01-01T00:00:00.000Z``."""
    moment = (now or datetime.now(UTC)).astimezone(UTC)
    return dart_iso8601(moment.replace(microsecond=moment.microsecond // 1000 * 1000))


async def classify(
    menu: Menu,
    options: AnalysisOptionsSnapshot,
    context: ClassifyContext,
    *,
    when_rate_limited: WhenRateLimited,
    now: datetime | None = None,
) -> Classified | None:
    """``menu`` classified under ``options``, or ``None`` when it has no dish.

    See the module docstring for the order of the steps. Raises
    ``BackendError(429, "rateLimited")`` only when the bucket the path
    spends (the analysis bucket, or Keton's) is empty and
    ``when_rate_limited`` is ``"refuse"``; never raises for a Gemini or
    Keton failure. ``now`` stamps ``analysedAt`` (default: the clock) and
    measures the cache's TTL.

    Every answer is counted in ``context.metrics`` (#539) by
    :func:`_count_answer`: a refused request (429) and a menu with no dish
    are not answers and are not counted.
    """
    result = await _classify(
        menu, options, context, when_rate_limited=when_rate_limited, now=now
    )
    if result is not None:
        _count_answer(context.metrics, menu.venue_ref.source, result)
    return result


def _count_answer(metrics: Metrics, source: str, result: Classified) -> None:
    """Count one answer (#539): the menu by answer and source, every dish
    by engine and verdict, the ``unclassified`` names, and a rules answer's
    reason. Runs on the event loop; never raises, so counting cannot fail
    the answer. Reads only closed-set names and counts from ``result``."""
    try:
        analysis = result.analysis
        engine = analysis.engine
        if isinstance(engine, RulesEngine):
            metrics.count_rules_reason(engine.reason)
        # Named by the engine's ``kind``, not by asking whether it counts
        # as an analysis (``counts_as_analysis``'s question, #518).
        answer = "cache_hit" if result.cache == "hit" else _ENGINE_NAMES[engine.kind]
        metrics.count_menu(answer, source)
        for dish in analysis.dishes:
            metrics.count_dish(_dish_engine(engine, dish), dish.verdict)
        metrics.count_unclassified(len(analysis.unclassified))
    except Exception as error:  # noqa: BLE001 - the answer goes out regardless
        logger.warning("classify metrics failed: %s", type(error).__name__)


def _dish_engine(engine: AnalysisEngine, dish: AnalysedDish) -> str:
    """What gave ``dish`` its verdict: the analysis's engine, except that a
    dish of a Keton analysis without Keton's ``confidence`` holds the rule
    engine's verdict (a dish whose input did not validate, #544; Keton's
    composer always sets ``confidence``, the heuristic never does)."""
    if engine.kind == "model" and dish.confidence is None:
        return "rules"
    return _ENGINE_NAMES[engine.kind]


_ENGINE_NAMES: Final[dict[str, str]] = {
    "llm": "llm",
    "rules": "rules",
    "model": "keton",
}
"""An engine's ``kind`` as a counter's answer or dish-engine name (#539)."""


async def _classify(
    menu: Menu,
    options: AnalysisOptionsSnapshot,
    context: ClassifyContext,
    *,
    when_rate_limited: WhenRateLimited,
    now: datetime | None,
) -> Classified | None:
    """:func:`classify`'s steps, uncounted."""
    if not menu.all_dishes():
        return None
    moment = now or datetime.now(UTC)
    settings = context.settings
    plan = engine_plan(
        settings,
        menu.venue_ref.source,
        bundle_loaded=isinstance(context.keton, ModelReady),
    )
    if plan == "rules":
        # Keton on, but not for this menu: no cache, no bucket, no Gemini.
        context.metrics.count_keton_fallback(
            "source_not_listed"
            if isinstance(context.keton, ModelReady)
            else "no_bundle"
        )
        return _rules(menu, options, "notConfigured", dart_now(moment))
    if plan == "keton":
        # Imported here, not at the top: Keton's modules import numpy, and a
        # server that does not run Keton never imports them (#522). The
        # Gemini steps below are never reached on this path.
        from app.services import keton_classify

        return await keton_classify.classify_with_keton(
            menu,
            options,
            context,
            when_rate_limited=when_rate_limited,
            now=moment,
        )
    analysed_at = dart_now(moment)
    key = analysis_cache.cache_key(
        menu,
        model=settings.GEMINI_MODEL,
        schema_version=parser.SCHEMA_VERSION,
        options=options,
    )

    cached = await run_in_threadpool(
        analysis_cache.read_cached,
        context.engine,
        key,
        settings.ANALYSIS_CACHE_TTL_SECONDS,
        moment,
    )
    if cached is not None and _fits(cached, menu, options):
        logger.info("classify cache=hit dishes=%d", len(cached.dishes))
        return Classified(analysis=cached, cache="hit")

    if not settings.llm_configured:
        return _rules(menu, options, "notConfigured", analysed_at)

    if not context.limiter.allow(context.install_id):
        if when_rate_limited == "refuse":
            logger.info("classify rate limited")
            raise BackendError(429, "rateLimited")
        return _rules(menu, options, "rateLimited", analysed_at)

    request = ChatRequest.model_construct(
        system_prompt=prompt.system_prompt(options),
        user_prompt=prompt.user_prompt(menu),
        response_schema=prompt.response_schema(),
        schema_name=prompt.SCHEMA_NAME,
        images=[],
    )
    try:
        reply = await gemini.complete(context.http_client, settings, request)
    except BackendError as error:
        return _rules(menu, options, _rules_reason(error.reason), analysed_at)

    parsed = parser.parse(
        reply.content,
        source=menu,
        engine=LlmEngine(model=reply.model),
        net_carb_limit_grams=options.net_carb_limit_grams,
        analysed_at=analysed_at,
    )
    if isinstance(parsed, parser.Failed):
        if parsed.reason == "noDishesFound":  # pragma: no cover - rule 7
            # Unreachable with a dish in the menu (rule 7 lists every dish
            # the reply skipped), but the client's router returns it as-is.
            return None
        return _rules(menu, options, "badResponse", analysed_at)

    analysis = _finished(parsed.analysis, options)
    if analysis is None:
        return _rules(menu, options, "badResponse", analysed_at)

    await run_in_threadpool(
        analysis_cache.write_cached, context.engine, key, analysis, moment
    )
    logger.info(
        "classify engine=llm dishes=%d unclassified=%d",
        len(analysis.dishes),
        len(analysis.unclassified),
    )
    return Classified(analysis=analysis, cache="miss")


EnginePlan = Literal["today", "keton", "rules"]
"""Which path :func:`classify` takes for one menu (#536): see
:func:`engine_plan`."""


def engine_plan(settings: Settings, source: str, *, bundle_loaded: bool) -> EnginePlan:
    """The path for a menu from ``source``, decided in one place (#536).

    * ``"today"``: ``CLASSIFIER_ENGINE`` is ``off``, the kill switch. The
      analysis cache, Gemini, then the rule engine, as before Keton.
    * ``"keton"``: the engine is ``keton``, a bundle is loaded and
      ``source`` is listed in ``KETON_SOURCES``. The analysis cache, Keton,
      then the rule engine; never Gemini.
    * ``"rules"``: the engine is ``keton`` but the bundle is not loaded or
      ``source`` is not listed. The rule engine stamped ``notConfigured``:
      no cache read or write, no bucket, no Gemini call.

    Pure: it reads its arguments and nothing else.
    """
    if not settings.keton_selected:
        return "today"
    if bundle_loaded and source in settings.keton_sources:
        return "keton"
    return "rules"


def rules_analysis(
    menu: Menu,
    options: AnalysisOptionsSnapshot,
    reason: RulesReason,
    *,
    now: datetime | None = None,
) -> MenuAnalysed:
    """The ported heuristic's analysis of ``menu``, stamped ``{"kind":
    "rules", "reason": reason}`` with ``options`` and ``schemaVersion`` 1:
    ``RoutingMenuClassifier``'s ``_toRulesResult``. For a caller that needs
    the rules without :func:`classify` (#334's website route on a fetch it
    could not classify, say)."""
    return _rules(menu, options, reason, dart_now(now)).analysis


def _rules(
    menu: Menu,
    options: AnalysisOptionsSnapshot,
    reason: RulesReason,
    analysed_at: str,
) -> Classified:
    logger.info("classify engine=rules reason=%s", reason)
    analysis = classify_heuristic(menu, options, analysed_at=analysed_at)
    restamped = analysis.model_copy(
        update={
            "engine": RulesEngine(reason=reason),
            "options": options,
            "schema_version": parser.SCHEMA_VERSION,
        }
    )
    return Classified(analysis=restamped, cache="bypass")


def _finished(
    analysis: MenuAnalysed, options: AnalysisOptionsSnapshot
) -> MenuAnalysed | None:
    """The parser's analysis with ``options`` attached, validated as a wire
    model, or ``None`` when it does not validate.

    The parser builds its result with ``model_construct``, as Dart builds
    it unchecked, so it is validated here before it is cached or sent. A
    lone surrogate the reply carried (``"\\ud83d"``) becomes U+FFFD, which
    is what the client reads once Dart's own ``jsonEncode`` + UTF-8 had
    written it.
    """
    raw = to_json(analysis.model_copy(update={"options": options}))
    try:
        return MenuAnalysed.model_validate(scrubbed(raw))
    except ValidationError:
        return None


def scrubbed(value: Any) -> Any:
    """``value`` with every string's lone surrogates replaced by U+FFFD."""
    if isinstance(value, str):
        return scrub_lone_surrogates(value)
    if isinstance(value, list):
        return [scrubbed(item) for item in value]
    if isinstance(value, dict):
        return {key: scrubbed(item) for key, item in value.items()}
    return value


def _fits(analysis: MenuAnalysed, menu: Menu, options: AnalysisOptionsSnapshot) -> bool:
    """Whether a cached ``analysis`` answers ``menu`` under ``options``.

    The cache key holds a sha256 of the dish text (#464), so a hit is
    still checked before it is served: an analysis that counts
    (``counts_as_analysis``: an ``llm`` or a Keton ``model`` one) at the
    current schema version,
    made under exactly these options, whose every verdict names a dish this
    menu holds under that id and name. Two venues with the same dishes under
    different ids (a chain on two platforms) therefore miss rather than get
    verdicts for ids their menu does not have; the client would refuse
    those.
    """
    if not counts_as_analysis(analysis.engine):
        return False
    if analysis.schema_version != parser.SCHEMA_VERSION:
        return False
    if analysis.options != options:
        return False
    names = {dish.id: dish.name for dish in menu.all_dishes()}
    return all(names.get(dish.dish_id) == dish.name for dish in analysis.dishes)
