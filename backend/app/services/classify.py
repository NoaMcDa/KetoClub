"""Server-side menu classification for the D25 routes (#333, #527, #557).

:func:`classify` is the one path every D25 route that analyses a text menu
takes: ``POST /v1/classify`` and ``POST /v1/website-menu``. Nothing here makes a
network request. ``CLASSIFIER_ENGINE`` chooses the order (#527, #536):

* ``keton``: the analysis cache, Keton, then the rule engine, in
  :mod:`app.services.keton_classify`. A source not listed in ``KETON_SOURCES``
  (#536) is the rule engine stamped ``notConfigured``, and so is every menu
  when the bundle is missing or failed to load. :func:`engine_plan` decides
  which. Each dish of a fresh Keton answer is handed to the prediction log
  (``ClassifyContext.prediction_log``, #535), which never fails the answer and
  holds it for ``PREDICTION_LOG_WAIT_SECONDS`` at most (#772).
* ``off`` (the default, Keton's kill switch): the rule engine stamped
  ``notConfigured`` for every menu, with no cache read and no bundle.

**The rule engine runs off the event loop** (#761), in worker threads,
:data:`RULES_PART_DISHES` dishes at a time and one part at a time across the
server (``ClassifyContext.rules_slots``): a long menu neither stops the
other routes nor holds back a short one, and however many ask, it keeps one
core busy at most. A menu with
more than ``CLASSIFY_MAX_DISHES`` dishes is 413 ``tooLarge`` before
anything reads it.

A menu with no dish has nothing to classify: ``None``, and nothing else
happens (no cache read, no Keton run), under either order.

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
    MenuSourceName,
    RulesEngine,
    counts_as_analysis,
)
from app.keto.text_menu import dart_iso8601, scrub_lone_surrogates
from app.keto.unsure import without_unsure_greens
from app.model.runtime_state import ModelState, may_answer
from app.services.metrics import Metrics
from app.services.prediction_log import NULL_PREDICTION_LOG, PredictionSink
from app.services.write_cap import StoreWriteCap
from app.store.base import AnalysisCacheRepository

if TYPE_CHECKING:
    # Keton's modules import numpy; a server that does not run Keton never
    # imports them (#522).
    from app.services.keton_classify import KetonTail

logger = logging.getLogger("ketoclub.classify")

KETON_SOURCES: Final[frozenset[MenuSourceName]] = frozenset({"scan", "website"})
"""The menu sources Keton answers: every one with a converter
(``app.model.sources.CONVERTERS``), the owner's decision on #504. The
platforms have none (D69)."""

KETON_MAX_DISHES: Final = 110
"""The most dishes of one menu Keton reads, in menu order (#552, D59). The
rest take the rule engine's verdict until the second pass (D38). Such a menu
takes about 40 s on the 1-vCPU estimate; measure it again on Cloud Run after
the first deploy (``docs/DEPLOY_CLOUD_RUN.md``, step 11)."""

KETON_DEADLINE_SECONDS: Final = 45.0
"""The latest a Keton inference may start, from the start of the request's
Keton step (#552), the wait for a bundle that is still loading included
(D88). A request still waiting then gets the rule engine stamped ``timeout``.
With one menu's run after it, an answer comes within about 85 s, under the
app's 120 s wait."""

MODEL_MAX_CONCURRENT_INFERENCES: Final = 1
"""Keton inferences at once across the server (#527). With
:data:`KETON_MAX_DISHES` it is what bounds Keton's share of the CPU, however
many ask (D74). On one CPU a second slot answers no more menus a minute; on
more cores raise ``MODEL_THREADS`` first (``docs/KETON_BUDGET.md``)."""

CLASSIFY_MAX_DISHES: Final = 2000
"""The most dishes a menu may hold to be analysed at all (#761)."""

RULES_PART_DISHES: Final = 40
"""How many dishes the rule engine judges before another menu may have its
turn (#761): about 0.1 s of work on a desktop core."""

RulesReason = Literal["notConfigured", "timeout", "badResponse"]
"""The reasons a server-side rules answer is stamped with, each one of the
client's ``MenuAnalysisFailureReason`` names; the counters
(``app.services.metrics.RulesReason``) share the set. ``timeout`` is the wait
for Keton running out, for its queue (#552) or for its load (D88),
``badResponse`` a Keton failure."""


@dataclass(frozen=True, slots=True)
class KetonPass:
    """How much Keton does for one request. The defaults are what the server
    does; the seed and the benchmark, which run the app themselves, put their
    own in ``app.state.keton_pass``."""

    max_dishes: int = field(default_factory=lambda: KETON_MAX_DISHES)
    deadline_seconds: float = field(default_factory=lambda: KETON_DEADLINE_SECONDS)
    inferences: int = field(default_factory=lambda: MODEL_MAX_CONCURRENT_INFERENCES)


@dataclass(frozen=True, slots=True)
class ClassifyContext:
    """Everything :func:`classify` reads from the app, bundled once per
    request. It holds nothing about who asked."""

    settings: Settings
    analysis_cache: AnalysisCacheRepository
    """The store's analysis cache (D47)."""
    keton: ModelState
    """The Keton bundle: loaded, still loading (D88) or none (#522)."""
    keton_slots: asyncio.Semaphore
    """Bounds how many Keton inferences run at once (#527)."""
    prediction_log: PredictionSink = NULL_PREDICTION_LOG
    """Where Keton's predictions are logged (#535)."""
    metrics: Metrics = field(default_factory=Metrics)
    """The process's counters (#539)."""
    keton_pass: KetonPass = field(default_factory=KetonPass)
    """How many dishes Keton reads, and how long a request waits for it."""
    rules_slots: asyncio.Semaphore = field(default_factory=lambda: asyncio.Semaphore(1))
    """Bounds how many parts of menus the rule engine judges at once
    (#761)."""
    write_cap: StoreWriteCap | None = None
    """What keeping a fresh Keton answer spends (D74); ``None``: nothing, as
    for an upload, which has spent its own already."""

    @classmethod
    def of(cls, request: Request) -> "ClassifyContext":
        """The context for one request: the app's settings and analysis cache,
        Keton's bundle, inference slots and prediction log, and the
        counters (#539)."""
        return cls.from_state(request.app.state)

    @classmethod
    def from_state(cls, state: Any) -> "ClassifyContext":
        """The context over ``state`` (``app.state``), for the second pass
        too (D38). Built on the event loop, after the lifespan has opened the
        store and made Keton's slots."""
        return cls(
            settings=state.settings,
            analysis_cache=state.store.analysis_cache,
            keton=state.keton,
            keton_slots=state.keton_slots,
            prediction_log=state.prediction_log,
            metrics=state.metrics,
            keton_pass=state.keton_pass,
            rules_slots=state.rules_slots,
            write_cap=state.store_write_cap,
        )

    def may_keep_answer(self) -> bool:
        """Whether a fresh Keton answer may be written to the cache and the
        prediction log (D74). It spends the store's write cap as a write that
        needs no account, so no flood of menus fills the store. Refused, the
        answer still goes out, and the same menu is judged again next time."""
        return self.write_cap is None or self.write_cap.spend(anonymous=True).allowed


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
    Keton failure: each is a rules answer stamped with its reason (#557).
    Raises :class:`UnsupportedLanguage` for a menu in a language no engine
    answers yet (D40), and 413 ``tooLarge`` for one with more than
    ``CLASSIFY_MAX_DISHES`` dishes. ``now`` stamps ``analysedAt`` (default:
    the clock) and measures the cache's TTL.

    Every answer is counted in ``context.metrics`` (#539) by
    :func:`_count_answer`: a menu with no dish is not an answer and is not
    counted.
    """
    dishes = sum(len(category.dishes) for category in menu.categories)
    if dishes > CLASSIFY_MAX_DISHES:
        raise BackendError(413, "tooLarge")
    # A menu printed in Hebrew and then in English (#725): only its Hebrew
    # part goes to an engine, and so into the analysis cache's key.
    part, language = await run_in_threadpool(_served, menu)
    result = await _classify(part.menu, language, options, context, now=now)
    if result is None:
        return None
    _count_answer(context.metrics, menu.venue_ref.source, result)
    result = _with_withheld(result, menu, part.withheld)
    # After the count and never in the cache, whose key does not know it (D107).
    sure = without_unsure_greens(menu, result.analysis)
    return replace(result, analysis=sure)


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
    has_bundle = may_answer(context.keton)
    plan = engine_plan(
        context.settings,
        menu.venue_ref.source,
        language=language,
        has_bundle=has_bundle,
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
        # Keton on, but not for this menu: no cache.
        context.metrics.count_keton_fallback(
            "source_not_listed" if has_bundle else "no_bundle"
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
    has_bundle: bool,
) -> EnginePlan:
    """The path for a menu from ``source`` written in ``language``, decided
    in one place (#536, D40): which engine answers this menu.

    * ``"unsupported"``: ``language`` is one no engine answers yet
      (:data:`UNSERVED_LANGUAGES`), whatever the engine setting. No engine
      runs: :func:`classify` raises :class:`UnsupportedLanguage`.
    * ``"off"``: ``CLASSIFIER_ENGINE`` is ``off``, the kill switch. The rule
      engine stamped ``notConfigured``: no cache read or write.
    * ``"keton"``: the engine is ``keton``, a bundle is loaded or still
      loading (D88; the request then waits for it) and ``source`` is listed in
      ``KETON_SOURCES``. The analysis cache, Keton, then the rule engine.
    * ``"rules"``: the engine is ``keton`` but there is no bundle or
      ``source`` is not listed. The rule engine stamped ``notConfigured``,
      counted as a Keton fallback: no cache read or write.

    Pure: it reads its arguments and nothing else.
    """
    if not serves_language(language):
        return "unsupported"
    if not settings.keton_selected:
        return "off"
    if has_bundle and source in KETON_SOURCES:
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
    a dish's verdict depends on its own text and its heading alone."""
    logger.info("classify engine=rules reason=%s", reason)
    parts: list[MenuAnalysed] = []
    for part in menu_parts(menu, RULES_PART_DISHES):
        async with context.rules_slots:
            parts.append(
                await run_in_threadpool(rules_analysis, part, options, reason, now=now)
            )
    dishes = [dish for part in parts for dish in part.dishes]
    unclassified = [name for part in parts for name in part.unclassified]
    analysis = parts[0].model_copy(
        update={"dishes": dishes, "unclassified": unclassified}
    )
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
