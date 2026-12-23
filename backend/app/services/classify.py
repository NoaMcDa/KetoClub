"""Server-side menu classification for the D25 routes (#333, #527, #557).

:func:`classify` is the one path every D25 route that analyses a text menu
takes — ``POST /v1/classify``,
``POST /v1/text-menu`` and ``POST /v1/website-menu``. Nothing here makes a
network request. ``CLASSIFIER_ENGINE`` chooses the order (#527, #536):

* ``keton``: the analysis cache, Keton, then the rule engine, in
  :mod:`app.services.keton_classify`. Keton spends its own bucket; an empty
  one is the rule engine stamped ``rateLimited`` on every route, never a
  429 (#557). A source not listed in ``KETON_SOURCES`` (#536) is the rule
  engine stamped ``notConfigured``, and so is every menu when the bundle is
  missing or failed to load. :func:`engine_plan` decides which. Each dish
  of a fresh Keton answer is handed to the prediction log
  (``ClassifyContext.prediction_log``, #535), which never fails the answer
  and holds it for ``PREDICTION_LOG_WAIT_SECONDS`` at most (#772).
* ``off`` (the default, Keton's kill switch): the rule engine stamped
  ``notConfigured`` for every menu, with no cache read, no bucket and no
  bundle.

**The rule engine runs off the event loop** (#761), in worker threads,
:data:`RULES_PART_DISHES` dishes at a time and one part at a time across the
server (``ClassifyContext.rules_slots``): a long menu neither stops the
other routes nor holds back a short one. It spends a bucket of its own
(``RULES_RATE_LIMIT_*``), and an empty one is :class:`RulesRateLimited`, a
429, on which the app answers with the rule engine it carries. A menu with
more than ``CLASSIFY_MAX_DISHES`` dishes is 413 ``tooLarge`` before
anything reads it.

A menu with no dish has nothing to classify: ``None``, and nothing else
happens (no cache read, no bucket, no Keton run), under either order.

**The menu's language comes first** (D40, #579). :func:`engine_plan` reads
it (``app.keto.language.menu_language``, pinned to the app's
``menuLanguageOf`` by the golden ``menu_language.json``) before anything
else: a language no engine answers yet (:data:`UNSERVED_LANGUAGES`, today
``en`` and ``other``) raises :class:`UnsupportedLanguage`, a 422
``unsupportedLanguage`` (``otherLanguage`` for ``other``, #632),
with nothing spent and nothing cached, logged or counted, whatever
``CLASSIFIER_ENGINE`` says. Every other menu takes the order above. A menu
printed in Hebrew and then in English is Hebrew (#725): only its Hebrew part
(``app.keto.language.served_part``) takes that order, and the names of the
dishes set aside are added to the answer's ``unclassified``, after it is
counted and never in the cache.

Every analysis returned carries the request's options snapshot and
``schemaVersion`` 1 (``app.keto.models.ANALYSIS_SCHEMA_VERSION``), so the
client's ``tryFrom`` and options check accept it as one it made itself.

The install id keys Keton's bucket only: it is never stored, never logged,
and never leaves these modules except as the limiter's key.
"""

import asyncio
import logging
from collections.abc import Iterator
from dataclasses import dataclass, field, replace
from datetime import UTC, datetime
from typing import TYPE_CHECKING, Any, Final, Literal

from fastapi import Request
from starlette.concurrency import run_in_threadpool

from app.config import Settings
from app.errors import BackendError
from app.keto.heuristic import classify_heuristic
from app.keto.language import MenuLanguage, ServedPart, menu_language, served_part
from app.keto.models import (
    ANALYSIS_SCHEMA_VERSION,
    AnalysedDish,
    AnalysisEngine,
    AnalysisOptionsSnapshot,
    Menu,
    MenuAnalysed,
    MenuCategory,
    RulesEngine,
    counts_as_analysis,
)
from app.keto.text_menu import dart_iso8601, scrub_lone_surrogates
from app.model.runtime_state import ModelReady, ModelState
from app.services.metrics import Metrics
from app.services.prediction_log import NULL_PREDICTION_LOG, PredictionSink
from app.services.rate_limit import RateLimiter
from app.store.base import AnalysisCacheRepository

if TYPE_CHECKING:
    # Keton's modules import numpy; a server that does not run Keton never
    # imports them (#522).
    from app.services.keton_classify import KetonTail

logger = logging.getLogger("ketoclub.classify")

RULES_PART_DISHES: Final = 40
"""How many dishes the rule engine judges before another menu may have its
turn (#761): about 0.1 s of work on a desktop core."""

RulesReason = Literal["notConfigured", "timeout", "rateLimited", "badResponse"]
"""The reasons a server-side rules answer is stamped with, each one of the
client's ``MenuAnalysisFailureReason`` names; the counters
(``app.services.metrics.RulesReason``) share the set. ``timeout`` is Keton's
queue running out (#552), ``badResponse`` a Keton failure."""


@dataclass(frozen=True, slots=True)
class ClassifyContext:
    """Everything :func:`classify` reads from the app, bundled once per
    request. ``install_id`` keys ``keton_limiter`` and nothing else.

    ``install_id`` ``None`` is a background classification (a scan read
    again, #561, :meth:`background`): no request is waiting on it and no
    install asked for it, so it spends no bucket, and it takes a Keton slot
    only when one is free and no request is waiting for one
    (``app.services.keton_classify``), so it never delays a live request
    by more than the one inference it may already be running."""

    settings: Settings
    analysis_cache: AnalysisCacheRepository
    """The store's analysis cache (D47)."""
    install_id: str | None
    keton: ModelState
    """The Keton bundle, loaded or not (#522)."""
    keton_limiter: RateLimiter
    """Keton's bucket (#527)."""
    keton_slots: asyncio.Semaphore
    """Bounds how many Keton inferences run at once (#527)."""
    prediction_log: PredictionSink = NULL_PREDICTION_LOG
    """Where Keton's predictions are logged (#535); never handed
    ``install_id``."""
    metrics: Metrics = field(default_factory=Metrics)
    """The process's counters (#539); never handed ``install_id``."""
    rules_limiter: RateLimiter | None = None
    """The rule engine's bucket (#761); ``None``: none is spent."""
    rules_slots: asyncio.Semaphore = field(default_factory=lambda: asyncio.Semaphore(1))
    """Bounds how many parts of menus the rule engine judges at once
    (#761)."""

    @classmethod
    def of(cls, request: Request, install_id: str) -> "ClassifyContext":
        """The context for one request: the app's settings and analysis cache,
        Keton's bundle, bucket, inference slots and prediction log, and the
        counters (#539)."""
        return cls._from_state(request.app.state, install_id)

    @classmethod
    def background(cls, state: Any) -> "ClassifyContext":
        """The context for a background classification (#561): the app's
        ``state`` (``app.state``) with no install id. Built on the event
        loop, after the lifespan has opened the store and made Keton's
        slots."""
        return cls._from_state(state, None)

    @classmethod
    def _from_state(cls, state: Any, install_id: str | None) -> "ClassifyContext":
        return cls(
            settings=state.settings,
            analysis_cache=state.store.analysis_cache,
            install_id=install_id,
            keton=state.keton,
            keton_limiter=state.keton_rate_limiter,
            keton_slots=state.keton_slots,
            prediction_log=state.prediction_log,
            metrics=state.metrics,
            rules_limiter=state.rules_rate_limiter,
            rules_slots=state.rules_slots,
        )


@dataclass(frozen=True, slots=True)
class Classified:
    """One analysis :func:`classify` returns, and where it came from.

    ``cache`` is ``"hit"`` for an analysis-cache hit, ``"miss"`` for a
    fresh Keton analysis (now cached) and ``"bypass"`` for a rules answer,
    which is never cached: the route's ``X-KetoClub-Cache``.

    ``tail`` is set only on a live Keton answer that left dishes past
    ``KETON_MAX_DISHES`` to the rule engine, with ``KETON_BACKGROUND_TAIL``
    on: the second pass the route queues (D38,
    ``app.state.menu_improvements``).
    """

    analysis: MenuAnalysed
    cache: Literal["hit", "miss", "bypass"]
    tail: "KetonTail | None" = None


class UnsupportedLanguage(BackendError):
    """A menu in a language no engine answers yet (D40, #579): 422
    ``unsupportedLanguage`` for English, ``otherLanguage`` for a menu in
    neither Hebrew nor English (#632), so the app's notice names English
    only for an English menu. A route lets it through as its answer, except
    ``POST /v1/website-menu``, which answers the menu with no analysis."""

    def __init__(self, language: MenuLanguage = "en") -> None:
        super().__init__(
            422, "otherLanguage" if language == "other" else "unsupportedLanguage"
        )


class RulesRateLimited(BackendError):
    """The rule engine's bucket is empty (#761): 429 ``rateLimited``. The
    app then judges the menu with its own rule engine."""

    def __init__(self) -> None:
        super().__init__(429, "rateLimited")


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
    now: datetime | None = None,
) -> Classified | None:
    """``menu`` classified under ``options``, or ``None`` when it has no dish.

    See the module docstring for the order of the steps. Never raises for a
    Keton failure or an empty Keton bucket: each is a rules answer stamped
    with its reason (#557). Raises :class:`UnsupportedLanguage` for a menu in
    a language no engine answers yet (D40), 413 ``tooLarge`` for one with
    more than ``CLASSIFY_MAX_DISHES`` dishes and :class:`RulesRateLimited`
    when the rule engine must answer and its bucket is empty. ``now`` stamps
    ``analysedAt`` (default: the clock) and measures the cache's TTL.

    Every answer is counted in ``context.metrics`` (#539) by
    :func:`_count_answer`: a menu with no dish is not an answer and is not
    counted.
    """
    dishes = sum(len(category.dishes) for category in menu.categories)
    if dishes > context.settings.CLASSIFY_MAX_DISHES:
        raise BackendError(413, "tooLarge")
    # A menu printed in Hebrew and then in English (#725): only its Hebrew
    # part goes to an engine, and so into the analysis cache's key.
    part, language = await run_in_threadpool(_served, menu)
    result = await _classify(part.menu, language, options, context, now=now)
    if result is None:
        return None
    _count_answer(context.metrics, menu.venue_ref.source, result)
    return _with_withheld(result, menu, part.withheld)


def _served(menu: Menu) -> tuple[ServedPart, MenuLanguage]:
    """The part of ``menu`` an engine reads (#725), and its language (D40).
    Both read every word: runs in a worker thread (#761)."""
    part = served_part(menu)
    return part, menu_language(part.menu)


def _with_withheld(
    result: Classified, menu: Menu, withheld: tuple[str, ...]
) -> Classified:
    """``result`` with ``withheld`` added to its ``unclassified`` names: the
    dishes :func:`app.keto.language.served_part` set aside from the engine
    (#725). Its tail, if any, keeps the served part's analysis (what the
    cache holds) and learns ``menu`` and ``withheld``, so the second pass
    answers the menu as it was shown. ``result`` itself when nothing was
    withheld."""
    if not withheld:
        return result
    analysis = result.analysis.model_copy(
        update={"unclassified": [*result.analysis.unclassified, *withheld]}
    )
    tail = result.tail
    if tail is not None:
        tail = replace(tail, shown=menu, withheld=withheld)
    return Classified(analysis=analysis, cache=result.cache, tail=tail)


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
    "rules": "rules",
    "model": "keton",
}
"""An engine's ``kind`` as a counter's answer or dish-engine name (#539)."""


async def _classify(
    menu: Menu,
    language: MenuLanguage,
    options: AnalysisOptionsSnapshot,
    context: ClassifyContext,
    *,
    now: datetime | None,
) -> Classified | None:
    """:func:`classify`'s steps, uncounted."""
    if not menu.all_dishes():
        return None
    moment = now or datetime.now(UTC)
    bundle_loaded = isinstance(context.keton, ModelReady)
    plan = engine_plan(
        context.settings,
        menu.venue_ref.source,
        language=language,
        bundle_loaded=bundle_loaded,
    )
    if plan == "unsupported":
        logger.info("classify engine=none reason=unsupportedLanguage")
        raise UnsupportedLanguage(language)
    if plan == "keton":
        # Imported here, not at the top: Keton's modules import numpy, and a
        # server that does not run Keton never imports them (#522).
        from app.services import keton_classify

        return await keton_classify.classify_with_keton(
            menu, options, context, now=moment
        )
    if plan == "rules":
        # Keton on, but not for this menu: no cache, no bucket.
        context.metrics.count_keton_fallback(
            "source_not_listed" if bundle_loaded else "no_bundle"
        )
    # "off" (the kill switch) is no Keton fallback: Keton was not asked.
    return await rules_answer(menu, options, "notConfigured", context, now=moment)


EnginePlan = Literal["unsupported", "off", "keton", "rules"]
"""Which path :func:`classify` takes for one menu (#536, #557, D40): see
:func:`engine_plan`."""

UNSERVED_LANGUAGES: Final[frozenset[MenuLanguage]] = frozenset({"en", "other"})
"""The menu languages no engine answers yet (D40, #579). Keton 0.4 learned
from Hebrew menus, and the owner decided on 2026-12-08 that English menus
are not supported for now, so an ``en`` menu gets the ``unsupported`` plan;
so does an ``other`` one, Russian or Arabic (#632).
``he`` and ``unknown`` (no letter to go by) take the engines as before.
This is the seam Keton-en will plug into: :func:`engine_plan` will send an
``en`` menu to it, per request, instead of answering ``unsupported``."""


def serves_language(language: MenuLanguage) -> bool:
    """Whether an engine answers a menu written in ``language`` (D40): false
    for one of :data:`UNSERVED_LANGUAGES`. Read at call time, so the shared
    menu store (``POST /v1/menus``) refuses exactly what :func:`engine_plan`
    does not serve."""
    return language not in UNSERVED_LANGUAGES


def engine_plan(
    settings: Settings,
    source: str,
    *,
    language: MenuLanguage,
    bundle_loaded: bool,
) -> EnginePlan:
    """The path for a menu from ``source`` written in ``language``, decided
    in one place (#536, D40): which engine answers this menu.

    * ``"unsupported"``: ``language`` is one no engine answers yet
      (:data:`UNSERVED_LANGUAGES`), whatever the engine setting. No engine
      runs: :func:`classify` raises :class:`UnsupportedLanguage`.
    * ``"off"``: ``CLASSIFIER_ENGINE`` is ``off``, the kill switch. The rule
      engine stamped ``notConfigured``: no cache read or write, no bucket.
    * ``"keton"``: the engine is ``keton``, a bundle is loaded and
      ``source`` is listed in ``KETON_SOURCES``. The analysis cache, Keton,
      then the rule engine.
    * ``"rules"``: the engine is ``keton`` but the bundle is not loaded or
      ``source`` is not listed. The rule engine stamped ``notConfigured``,
      counted as a Keton fallback: no cache read or write, no bucket.

    Pure: it reads its arguments and nothing else.
    """
    if not serves_language(language):
        return "unsupported"
    if not settings.keton_selected:
        return "off"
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
    ``RoutingMenuClassifier``'s ``_toRulesResult``. Slow on a long menu: a
    request takes :func:`rules_answer`."""
    analysis = classify_heuristic(menu, options, analysed_at=dart_now(now))
    return analysis.model_copy(
        update={
            "engine": RulesEngine(reason=reason),
            "options": options,
            "schema_version": ANALYSIS_SCHEMA_VERSION,
        }
    )


async def rules_answer(
    menu: Menu,
    options: AnalysisOptionsSnapshot,
    reason: RulesReason,
    context: ClassifyContext,
    *,
    now: datetime,
) -> Classified:
    """:func:`rules_analysis` as a request's answer, never cached: judged in
    parts in worker threads (#761), each dish exactly as in one pass, since
    a dish's verdict depends on its own text and its heading alone.

    Raises :class:`RulesRateLimited`; a background classification (no
    install id) spends no bucket.
    """
    limiter, install_id = context.rules_limiter, context.install_id
    if limiter is not None and install_id is not None and not limiter.allow(install_id):
        raise RulesRateLimited
    logger.info("classify engine=rules reason=%s", reason)
    parts: list[MenuAnalysed] = []
    for part in menu_parts(menu, RULES_PART_DISHES):
        async with context.rules_slots:
            parts.append(
                await run_in_threadpool(rules_analysis, part, options, reason, now=now)
            )
    dishes = [dish for part in parts for dish in part.dishes]
    analysis = parts[0].model_copy(update={"dishes": dishes})
    return Classified(analysis=analysis, cache="bypass")


def menu_parts(menu: Menu, size: int) -> Iterator[Menu]:
    """``menu`` as menus of at most ``size`` dishes, in order, each dish
    under its own heading; a heading with no dish is left out."""
    part: list[MenuCategory] = []
    room = size
    for category in menu.categories:
        start = 0
        while start < len(category.dishes):
            taken = category.dishes[start : start + room]
            part.append(category.model_copy(update={"dishes": taken}))
            start += len(taken)
            room -= len(taken)
            if room == 0:
                yield menu.model_copy(update={"categories": part})
                part, room = [], size
    if part:
        yield menu.model_copy(update={"categories": part})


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
    (``counts_as_analysis``) at the current schema version, made under
    exactly these options, whose every verdict names a dish this menu holds
    under that id and name. Two venues with the same dishes under different
    ids (a chain on two platforms) therefore miss rather than get verdicts
    for ids their menu does not have; the client would refuse those.
    """
    if not counts_as_analysis(analysis.engine):
        return False
    if analysis.schema_version != ANALYSIS_SCHEMA_VERSION:
        return False
    if analysis.options != options:
        return False
    names = {dish.id: dish.name for dish in menu.all_dishes()}
    return all(names.get(dish.dish_id) == dish.name for dish in analysis.dishes)
