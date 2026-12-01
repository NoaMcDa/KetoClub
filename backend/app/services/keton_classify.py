"""A text menu analysed by Keton, the trained dish classifier (#527).

:func:`app.services.classify.classify` calls :func:`classify_with_keton`
when ``CLASSIFIER_ENGINE`` is ``keton`` and a bundle is loaded
(``app.state.keton`` is ``ModelReady``). Nothing on this path calls Gemini,
falls back to Gemini or reads the Gemini key. The steps, in order:

1. **The source.** ``menu.venue_ref.source`` must be one Keton reads
   (:func:`keton_reads`: ``wolt`` only, until #536 makes it a setting) and
   have a converter (``app.model.sources.converter_for``). Otherwise the rule
   engine answers, stamped ``notConfigured``. No cache read, no bucket.
2. **The analysis cache**, under the key whose ``model`` is
   ``keton-<bundle version>`` (:func:`cache_model`): a Keton row is never
   read for a Gemini request nor a Gemini row for a Keton one, and a new
   bundle version misses every row of the old one. A row is served only
   when ``_fits`` accepts it and its engine is exactly this bundle's stamp.
   A hit spends no bucket.
3. **Keton's bucket** (``ClassifyContext.keton_limiter``; never the analysis
   bucket, which rations paid Gemini calls). Empty: 429 ``rateLimited`` when
   the caller refuses, else the rule engine stamped ``rateLimited``.
4. **Convert and validate** every dish (#544). A menu the converter does not
   answer dish for dish, or one in which no dish validates, is the rule
   engine stamped ``badResponse``.
5. **Infer and decide**: the texts of the valid dishes (#521) run through
   the runtime (#522) and :func:`app.model.decision.decide` (#517) in a
   worker thread, at most ``MODEL_MAX_CONCURRENT_INFERENCES`` at once across
   the server (``ClassifyContext.keton_slots``). Any error there is the rule
   engine stamped ``badResponse``.
6. **Compose** (#524). A dish whose input did not validate takes the rule
   engine's verdict (``classify_heuristic`` run once over the menu), in menu
   order; the analysis keeps the Keton stamp.
7. **Validate** the analysis as a wire model, as ``_finished`` does for an
   LLM one; a failure is the rule engine stamped ``badResponse``. Then it is
   written to the analysis cache and returned (``cache="miss"``). A rules
   answer is never cached.

The request's options are recorded on the analysis (so the cache key and the
client's options check keep working) but change no Keton verdict: the
dietary toggles and the carb limit are #526's.

The install id keys Keton's bucket and nothing else: never stored, never
logged.
"""

import logging
from collections.abc import Sequence
from datetime import datetime
from typing import Final

from pydantic import ValidationError
from starlette.concurrency import run_in_threadpool

from app.errors import BackendError
from app.keto import parser
from app.keto.heuristic import classify_heuristic
from app.keto.models import (
    AnalysedDish,
    AnalysisOptionsSnapshot,
    Menu,
    MenuAnalysed,
    ModelEngine,
    to_json,
)
from app.model.compose import KETON_MODEL, compose_menu
from app.model.decision import Decision, decide
from app.model.dish_input import KetonDishInput
from app.model.dish_text import dish_text
from app.model.runtime import KetonRuntime
from app.model.runtime_state import ModelReady
from app.model.sources import converter_for
from app.services import analysis_cache
from app.services.classify import (
    Classified,
    ClassifyContext,
    RulesReason,
    WhenRateLimited,
    _fits,
    dart_now,
    rules_analysis,
    scrubbed,
)

logger = logging.getLogger("ketoclub.classify")

_KETON_SOURCES: Final[frozenset[str]] = frozenset({"wolt"})
"""The sources Keton reads until #536 replaces :func:`keton_reads`."""


def keton_reads(source: str) -> bool:
    """Whether Keton answers a menu from ``source``: ``wolt`` only.

    The one place the allow-list lives; #536 replaces it with the
    ``KETON_SOURCES`` setting. A source with no converter is refused by the
    caller whatever this says.
    """
    return source in _KETON_SOURCES


def cache_model(version: str) -> str:
    """The analysis cache key's ``model`` for a Keton bundle: ``keton-0.4``.

    It stands where ``GEMINI_MODEL`` stands in an LLM key, so the two never
    share a row, and it names the bundle version, so a new bundle misses
    every row the old one wrote.
    """
    return f"{KETON_MODEL}-{version}"


async def classify_with_keton(
    menu: Menu,
    options: AnalysisOptionsSnapshot,
    context: ClassifyContext,
    *,
    when_rate_limited: WhenRateLimited,
    now: datetime,
) -> Classified:
    """``menu`` (which holds at least one dish) analysed by Keton.

    See the module docstring for the steps. Raises
    ``BackendError(429, "rateLimited")`` only when Keton's bucket is empty
    and ``when_rate_limited`` is ``"refuse"``. ``now`` stamps ``analysedAt``
    and measures the cache's TTL.
    """
    analysed_at = dart_now(now)
    source = menu.venue_ref.source
    converter = converter_for(source)
    if converter is None or not keton_reads(source):
        return _rules(menu, options, "notConfigured", now)
    state = context.keton
    if not isinstance(state, ModelReady):
        # classify() calls this only with a loaded bundle; a direct caller
        # without one gets what a server with no bundle would stamp.
        return _rules(menu, options, "notConfigured", now)
    runtime: KetonRuntime = state.runtime
    engine = ModelEngine(model=KETON_MODEL, version=runtime.version)
    settings = context.settings
    key = analysis_cache.cache_key(
        menu,
        model=cache_model(runtime.version),
        schema_version=parser.SCHEMA_VERSION,
        options=options,
    )

    cached = await run_in_threadpool(
        analysis_cache.read_cached,
        context.engine,
        key,
        settings.ANALYSIS_CACHE_TTL_SECONDS,
        now,
    )
    if cached is not None and cached.engine == engine and _fits(cached, menu, options):
        logger.info(
            "classify engine=keton cache=hit dishes=%d unclassified=%d",
            len(cached.dishes),
            len(cached.unclassified),
        )
        return Classified(analysis=cached, cache="hit")

    if not context.keton_limiter.allow(context.install_id):
        if when_rate_limited == "refuse":
            logger.info("classify engine=keton rate limited")
            raise BackendError(429, "rateLimited")
        return _rules(menu, options, "rateLimited", now)

    all_dishes = menu.all_dishes()
    inputs = converter(menu)
    if [dish_id for dish_id, _ in inputs] != [dish.id for dish in all_dishes]:
        return _rules(menu, options, "badResponse", now)
    valid = [
        (index, dish_input)
        for index, (_, dish_input) in enumerate(inputs)
        if isinstance(dish_input, KetonDishInput)
    ]
    if not valid:
        return _rules(menu, options, "badResponse", now)

    texts = [dish_text(dish_input) for _, dish_input in valid]
    try:
        async with context.keton_slots:
            decided = await run_in_threadpool(_infer_and_decide, runtime, texts)
        decisions: list[Decision | None] = [None] * len(all_dishes)
        for (index, _), decision in zip(valid, decided, strict=True):
            decisions[index] = decision
        composed = compose_menu(
            menu, decisions, engine=engine, options=options, analysed_at=analysed_at
        )
    except Exception as error:  # noqa: BLE001 - ORT, numpy, the composer: many types
        logger.warning(
            "classify engine=keton inference failed: %s", type(error).__name__
        )
        return _rules(menu, options, "badResponse", now)

    rules_for_invalid = (
        classify_heuristic(menu, options, analysed_at=analysed_at)
        if len(valid) < len(all_dishes)
        else None
    )
    analysis = _validated(_merged(composed, decisions, rules_for_invalid))
    if analysis is None:
        return _rules(menu, options, "badResponse", now)

    await run_in_threadpool(
        analysis_cache.write_cached, context.engine, key, analysis, now
    )
    logger.info(
        "classify engine=keton dishes=%d unclassified=%d rules_dishes=%d",
        len(analysis.dishes),
        len(analysis.unclassified),
        len(all_dishes) - len(valid),
    )
    return Classified(analysis=analysis, cache="miss")


def _infer_and_decide(runtime: KetonRuntime, texts: Sequence[str]) -> list[Decision]:
    """One decision per text, in order. Blocks: runs in a worker thread."""
    decisions = decide(runtime.infer(texts), runtime.card_settings)
    if len(decisions) != len(texts):
        raise ValueError(f"{len(decisions)} decisions for {len(texts)} dishes")
    return decisions


def _merged(
    composed: MenuAnalysed,
    decisions: Sequence[Decision | None],
    rules: MenuAnalysed | None,
) -> MenuAnalysed:
    """``composed`` with the rule engine's verdict in place of each dish
    Keton did not decide, every dish in menu order.

    ``compose_menu`` keeps menu order and gives one ``AnalysedDish`` per
    decided dish that is not ``notADish``; ``classify_heuristic`` gives one
    per dish of the menu, by position, and lists nothing as unclassified.
    """
    if rules is None:
        return composed
    keton_dishes = iter(composed.dishes)
    dishes: list[AnalysedDish] = []
    for index, decision in enumerate(decisions):
        if decision is None:
            dishes.append(rules.dishes[index])
        elif decision.colour != "notADish":
            dishes.append(next(keton_dishes))
    return composed.model_copy(update={"dishes": dishes})


def _validated(analysis: MenuAnalysed) -> MenuAnalysed | None:
    """``analysis`` validated as a wire model, lone surrogates made U+FFFD,
    or ``None`` when it does not validate: ``_finished``'s check."""
    try:
        return MenuAnalysed.model_validate(scrubbed(to_json(analysis)))
    except ValidationError:
        return None


def _rules(
    menu: Menu,
    options: AnalysisOptionsSnapshot,
    reason: RulesReason,
    now: datetime,
) -> Classified:
    """The rule engine's answer stamped ``rules(reason)``; never cached."""
    return Classified(
        analysis=rules_analysis(menu, options, reason, now=now), cache="bypass"
    )
