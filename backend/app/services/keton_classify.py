"""A text menu analysed by Keton, the trained dish classifier (#527).

:func:`app.services.classify.classify` calls :func:`classify_with_keton`
when ``CLASSIFIER_ENGINE`` is ``keton``. With no bundle loaded
(``app.state.keton`` is not ``ModelReady``) the rule engine answers,
stamped ``notConfigured``. Nothing on this path calls Gemini,
falls back to Gemini or reads the Gemini key. The steps, in order:

1. **The source.** ``menu.venue_ref.source`` must be one Keton reads
   (:func:`keton_reads`: listed in the ``KETON_SOURCES`` setting, #536) and
   have a converter (``app.model.sources.converter_for``). Otherwise the rule
   engine answers, stamped ``notConfigured``. No cache read, no bucket.
   ``app.services.classify.engine_plan`` already sends an unlisted source to
   the rule engine; the check here keeps a direct call just as safe.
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
   order; the analysis keeps the Keton stamp. Composing, the rule engine and
   the validation of step 7 run in worker threads as well: for a 150-dish
   menu they take a few hundred milliseconds, too long for the event loop
   (#532).
7. **Validate** the analysis as a wire model, as ``_finished`` does for an
   LLM one; a failure is the rule engine stamped ``badResponse``. Then it is
   written to the analysis cache and returned (``cache="miss"``). A rules
   answer is never cached.
8. **Count** (#539): each fallback above adds one to
   ``ClassifyContext.metrics`` under its cause, a finished inference adds
   its time to the histogram, and a fresh answer adds its Keton dishes,
   unsure dishes, not-a-dish items and dishes whose input did not validate.
   :func:`app.services.classify.classify` counts the answer itself.
9. **Log** (#535): just before returning, each dish Keton decided (a
   ``notADish`` too, not a dish that did not validate) is handed to
   ``ClassifyContext.prediction_log`` as one record
   (:func:`app.services.prediction_log.prediction_record`), unless its
   source is in ``PREDICTION_LOG_SKIP_SOURCES``. The hand-over returns at
   once and never raises. A cache hit and every rules answer log nothing:
   no new prediction was made. A batch skipped for its source, or whose
   records could not be built, is counted in ``ClassifyContext.metrics``
   (#553); the writer counts the rest.

The request's options are recorded on the analysis (so the cache key and the
client's options check keep working) but change no Keton verdict: the
dietary toggles and the carb limit are #526's.

The install id keys Keton's bucket and nothing else: never stored, never
logged, never handed to the prediction log.
"""

import logging
import time
from collections.abc import Sequence
from datetime import UTC, datetime
from typing import Any

from pydantic import ValidationError
from starlette.concurrency import run_in_threadpool

from app.config import Settings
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
from app.model.copy_fingerprint import copy_fingerprint
from app.model.decision import Decision, decide
from app.model.dish_input import KetonDishInput
from app.model.dish_text import dish_text
from app.model.runtime import KetonRuntime, Logits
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
from app.services.prediction_log import prediction_record

logger = logging.getLogger("ketoclub.classify")


def keton_reads(source: str, settings: Settings) -> bool:
    """Whether Keton answers a menu from ``source``: whether
    ``KETON_SOURCES`` lists it (#536).

    A source with no converter is refused by the caller whatever this says.
    """
    return source in settings.keton_sources


def cache_model(version: str) -> str:
    """The analysis cache key's ``model`` for a Keton bundle:
    ``keton-0.4+<copy fingerprint>``.

    It stands where ``GEMINI_MODEL`` stands in an LLM key, so the two never
    share a row. It names the bundle version, so a new bundle misses every
    row the old one wrote, and the fingerprint of the copy the analysis is
    written with (``vocabulary.json`` and ``word_bank.json``,
    :func:`app.model.copy_fingerprint.copy_fingerprint`, #551), so a wording
    change misses them too. The engine stamp still names the version only.
    """
    return f"{KETON_MODEL}-{version}+{copy_fingerprint()}"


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
    metrics = context.metrics
    converter = converter_for(source)
    if not keton_reads(source, context.settings):
        metrics.count_keton_fallback("source_not_listed")
        return _rules(menu, options, "notConfigured", now)
    if converter is None:
        metrics.count_keton_fallback("no_converter")
        return _rules(menu, options, "notConfigured", now)
    state = context.keton
    if not isinstance(state, ModelReady):
        # Set to keton with no bundle loaded: the rule engine answers.
        # Never Gemini, so a failed load cannot start paid calls.
        metrics.count_keton_fallback("no_bundle")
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
        metrics.count_keton_fallback("rate_limited")
        return _rules(menu, options, "rateLimited", now)

    all_dishes = menu.all_dishes()
    inputs = converter(menu)
    if [dish_id for dish_id, _ in inputs] != [dish.id for dish in all_dishes]:
        metrics.count_keton_fallback("invalid_input")
        return _rules(menu, options, "badResponse", now)
    valid = [
        (index, dish_input)
        for index, (_, dish_input) in enumerate(inputs)
        if isinstance(dish_input, KetonDishInput)
    ]
    if not valid:
        metrics.count_keton_fallback("invalid_input")
        return _rules(menu, options, "badResponse", now)

    texts = [dish_text(dish_input) for _, dish_input in valid]
    try:
        async with context.keton_slots:
            # Timed inside the slot: the inference, not the queue for it.
            # ``perf_counter`` is monotonic, so a wall-clock step cannot
            # skew it. Observed back on the event loop (#539).
            started = time.perf_counter()
            logits, decided = await run_in_threadpool(_infer_and_decide, runtime, texts)
            metrics.observe_inference(time.perf_counter() - started)
        decisions: list[Decision | None] = [None] * len(all_dishes)
        for (index, _), decision in zip(valid, decided, strict=True):
            decisions[index] = decision
        # In a worker thread too: composing 150 dishes takes a few hundred
        # milliseconds of CPU, which on the event loop would stall every
        # other request, /v1/health included (#532).
        composed = await run_in_threadpool(
            compose_menu,
            menu,
            decisions,
            engine=engine,
            options=options,
            analysed_at=analysed_at,
        )
    except Exception as error:  # noqa: BLE001 - ORT, numpy, the composer: many types
        logger.warning(
            "classify engine=keton inference failed: %s", type(error).__name__
        )
        metrics.count_keton_fallback("inference_error")
        return _rules(menu, options, "badResponse", now)

    analysis = await run_in_threadpool(
        _finished_analysis,
        menu,
        options,
        composed,
        decisions,
        analysed_at=analysed_at,
        rules_needed=len(valid) < len(all_dishes),
    )
    if analysis is None:
        metrics.count_keton_fallback("invalid_analysis")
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
    keton_dishes = [dish for dish in analysis.dishes if dish.confidence is not None]
    metrics.count_keton_answer(
        dishes=len(keton_dishes),
        unsure=sum(1 for dish in keton_dishes if dish.unsure),
        not_a_dish=sum(1 for d in decided if d.colour == "notADish"),
        invalid_input=len(all_dishes) - len(valid),
    )
    _log_predictions(
        context,
        source=source,
        version=runtime.version,
        inputs=[dish_input for _, dish_input in valid],
        logits=logits,
        decided=decided,
        now=now,
    )
    return Classified(analysis=analysis, cache="miss")


def _log_predictions(
    context: ClassifyContext,
    *,
    source: str,
    version: str,
    inputs: Sequence[KetonDishInput],
    logits: Logits,
    decided: Sequence[Decision],
    now: datetime,
) -> None:
    """Hand one record per decided dish to the prediction log (#535).

    Builds nothing when the log is off or ``source`` is skipped; a skipped
    batch is counted (#553). Never raises: a record that cannot be built is
    one ``outcome=failed`` line, a failed batch in the counters, and the
    answer goes out unchanged.
    """
    sink = context.prediction_log
    try:
        if not sink.enabled:
            return
        if source in context.settings.prediction_log_skip_sources:
            context.metrics.count_log_batch("skipped_source")
            return
        created_at = now.astimezone(UTC)
        records: list[dict[str, Any]] = [
            prediction_record(
                dish_input=dish_input.model_dump(mode="json"),
                logits={head: rows[row].tolist() for head, rows in logits.items()},
                decision=decision,
                bundle_version=version,
                source=source,
                created_at=created_at,
            )
            for row, (dish_input, decision) in enumerate(
                zip(inputs, decided, strict=True)
            )
        ]
        sink.record(records)
    except Exception as error:  # noqa: BLE001 - the answer must go out regardless
        context.metrics.count_log_batch("failed")
        logging.getLogger("ketoclub.prediction_log").warning(
            "prediction_log outcome=failed error=%s", type(error).__name__
        )


def _infer_and_decide(
    runtime: KetonRuntime, texts: Sequence[str]
) -> tuple[Logits, list[Decision]]:
    """The raw logits and one decision per text, in order. Blocks: runs in
    a worker thread."""
    logits = runtime.infer(texts)
    decisions = decide(logits, runtime.card_settings)
    if len(decisions) != len(texts):
        raise ValueError(f"{len(decisions)} decisions for {len(texts)} dishes")
    return logits, decisions


def _finished_analysis(
    menu: Menu,
    options: AnalysisOptionsSnapshot,
    composed: MenuAnalysed,
    decisions: Sequence[Decision | None],
    *,
    analysed_at: str,
    rules_needed: bool,
) -> MenuAnalysed | None:
    """``composed`` with the rule engine's verdict for each dish Keton did
    not decide (when ``rules_needed``), validated as a wire model; ``None``
    when it does not validate. Blocks: runs in a worker thread."""
    rules_for_invalid = (
        classify_heuristic(menu, options, analysed_at=analysed_at)
        if rules_needed
        else None
    )
    return _validated(_merged(composed, decisions, rules_for_invalid))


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
