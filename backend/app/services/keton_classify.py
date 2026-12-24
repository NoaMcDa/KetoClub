"""A text menu analysed by Keton, the trained dish classifier (#527).

:func:`app.services.classify.classify` calls :func:`classify_with_keton`
when ``CLASSIFIER_ENGINE`` is ``keton``. With no bundle the rule engine
answers, stamped ``notConfigured``. While the bundle is still loading (D88)
the request waits for it until ``KETON_DEADLINE_SECONDS`` after this call
began, the same deadline as step 4's; then the rule engine answers, stamped
``timeout``. Every answer is Keton's or the rule engine's.
The steps, in order:

1. **The source.** ``menu.venue_ref.source`` must be one Keton reads
   (listed in ``app.services.classify.KETON_SOURCES``, #536) and
   have a converter (``app.model.sources.converter_for``). Otherwise the rule
   engine answers, stamped ``notConfigured``. No cache read.
   ``app.services.classify.engine_plan`` already sends an unlisted source to
   the rule engine; the check here keeps a direct call just as safe.
2. **The analysis cache**, under the key whose ``model`` is
   ``keton-<bundle version>+<copy fingerprint>`` (:func:`cache_model`) and
   which holds no options (#552): a row another engine wrote is never
   read, a new bundle version or a change to Keton's copy (#551) misses
   every row of the old one, and one row serves every
   set of options. A row is served only when its engine is exactly this
   bundle's stamp and ``_fits`` accepts it with the request's options in
   place of its own; it goes out with them, so the client's options check
   passes (D25). A dish in it that the rule engine decided is decided
   again under the request's options, as a fresh answer would decide it.
   A hit runs no inference.
3. **Convert and validate** every dish (#544). A menu the converter does not
   answer dish for dish, or one in which no dish of the first
   ``KETON_MAX_DISHES`` validates, is the rule engine stamped
   ``badResponse``. Only the first ``KETON_MAX_DISHES`` dishes, in menu
   order, go to Keton (#552).
4. **Infer and decide**: the texts of the valid dishes (#521) run through
   the runtime (#522) and :func:`app.model.decision.decide` (#517) in a
   worker thread, at most ``MODEL_MAX_CONCURRENT_INFERENCES`` at once across
   the server (``ClassifyContext.keton_slots``). A request waits for a slot
   only until ``KETON_DEADLINE_SECONDS`` after this call began (#552); then
   it is the rule engine stamped ``timeout``. A free slot is taken whatever
   the time, and a running inference is never interrupted. Any error in
   the inference is the rule engine stamped ``badResponse``.
5. **Compose** (#524). A dish whose input did not validate, or that came
   after the first ``KETON_MAX_DISHES``, takes the rule engine's verdict
   (``rule_verdicts`` run once over the menu), in menu order; the
   analysis keeps the Keton stamp. Composing, the rule engine and
   the validation of step 6 run in worker threads as well: for a 150-dish
   menu they take a few hundred milliseconds, too long for the event loop
   (#532).
6. **Validate** the analysis as a wire model; a failure is the rule engine
   stamped ``badResponse``. Then it is written to the analysis cache and
   returned (``cache="miss"``). A rules answer is never cached.
7. **Count** (#539): each fallback above adds one to
   ``ClassifyContext.metrics`` under its cause, a finished inference adds
   its time to the histogram, and a fresh answer adds its Keton dishes,
   unsure dishes, not-a-dish items, dishes whose input did not validate and
   dishes past ``KETON_MAX_DISHES``.
   :func:`app.services.classify.classify` counts the answer itself.
8. **Log** (#535): just before returning, each dish Keton decided (a
   ``notADish`` too, not a dish that did not validate) is handed to
   ``ClassifyContext.prediction_log`` as one entry of the answer's one
   document (:func:`app.services.prediction_log.prediction_documents`,
   D47), unless its
   source is in ``PREDICTION_LOG_SKIP_SOURCES``. It never raises, and
   the answer waits for the write for ``PREDICTION_LOG_WAIT_SECONDS`` at
   most (#772). A cache hit and every rules answer log nothing:
   no new prediction was made. A batch skipped for its source, or whose
   records could not be built, is counted in ``ClassifyContext.metrics``
   (#553); the writer counts the rest.

9. **The second pass** (D38). An answer whose dishes past
    ``KETON_MAX_DISHES`` took the rule engine's verdict (a fresh one, or a
    cache hit still holding such dishes) comes back with a
    :class:`KetonTail` on :attr:`Classified.tail` when
    ``KETON_BACKGROUND_TAIL`` is on: the route queues it
    (``app.services.scan_improve.MenuImprovementQueue``) and the job runs
    :func:`finish_tail`, which judges exactly those dishes with Keton,
    ``KETON_MAX_DISHES`` at a time, each batch taking a slot only when one is
    idle (:func:`slot_when_idle`), and writes the whole analysis to the
    cache under the same key.

The request's options are recorded on the analysis (so the client's options
check keeps working) but change no Keton verdict: the dietary toggles and the
carb limit are #526's. They do change the rule engine's verdicts, which is
why a cache hit decides its rule-engine dishes again (step 2).
"""

import asyncio
import logging
import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any

from pydantic import ValidationError
from starlette.concurrency import run_in_threadpool

from app.keto.dish_kind import DishKind, dish_kinds_of
from app.keto.heuristic import rule_verdicts
from app.keto.models import (
    ANALYSIS_SCHEMA_VERSION,
    AnalysedDish,
    AnalysisOptionsSnapshot,
    Dish,
    Menu,
    MenuAnalysed,
    ModelEngine,
    to_json,
)
from app.keto.unsure import without_unsure_greens
from app.model.compose import KETON_MODEL, compose_dish, compose_menu
from app.model.copy_fingerprint import copy_fingerprint
from app.model.decision import Decision, decide
from app.model.dish_input import KetonDishInput
from app.model.dish_text import dish_text
from app.model.runtime import KetonRuntime, Logits
from app.model.runtime_state import ModelLoading, ModelReady, settled
from app.model.sources import DishInputs, converter_for
from app.services import analysis_cache, classify, prediction_log
from app.services.classify import (
    Classified,
    ClassifyContext,
    _fits,
    dart_now,
    rules_answer,
    scrubbed,
)
from app.services.prediction_log import prediction_documents, prediction_record
from app.store.base import ANALYSIS_CACHE_TTL_SECONDS

logger = logging.getLogger("ketoclub.classify")


@dataclass(frozen=True, slots=True)
class KetonTail:
    """The dishes of a Keton answer that took the rule engine's verdict
    because they came after the first ``KETON_MAX_DISHES`` (D38), for
    :func:`finish_tail` to judge in the background.

    ``analysis`` is the answer given (its dishes in menu order),
    ``indexes`` the places of the dishes to judge in ``menu.all_dishes()``
    and ``inputs`` their validated inputs, in the same order. ``key`` is
    the analysis cache key the answer is kept under, and ``version`` the
    bundle that made it.

    For a menu printed in Hebrew and then in English (#725), ``menu`` and
    ``analysis`` are its Hebrew part's, what the cache holds; ``shown`` is
    the whole menu and ``withheld`` the names set aside from the engine, both
    set by ``app.services.classify``, so the second pass answers the menu
    as it was shown, its copies still unclassified (:meth:`shown_answer`).
    """

    menu: Menu
    analysis: MenuAnalysed
    indexes: tuple[int, ...]
    inputs: tuple[KetonDishInput, ...]
    key: str
    version: str
    shown: Menu | None = None
    withheld: tuple[str, ...] = ()

    def shown_answer(self, analysis: MenuAnalysed) -> tuple[Menu, MenuAnalysed]:
        """The menu as it was shown and ``analysis``, the served part judged
        whole, with :attr:`withheld` added to its ``unclassified`` (#725) and no
        unsure dish as "order as it is" (D107)."""
        menu = self.shown or self.menu
        if self.withheld:
            unclassified = [*analysis.unclassified, *self.withheld]
            analysis = analysis.model_copy(update={"unclassified": unclassified})
        return menu, without_unsure_greens(menu, analysis)


def cache_model(version: str) -> str:
    """The analysis cache key's ``model`` for a Keton bundle:
    ``keton-0.4+<copy fingerprint>``.

    It names the bundle version, so a new bundle misses every row the old
    one wrote, and the fingerprint of the copy the analysis is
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
    now: datetime,
) -> Classified:
    """``menu`` (which holds at least one dish) analysed by Keton.

    See the module docstring for the steps. Never raises: every failure is a
    rules answer stamped with its reason (#557).
    ``now`` stamps ``analysedAt`` and measures the cache's TTL.
    """
    # The latest an inference may start (#552), from the start of this call;
    # monotonic, so a wall-clock step cannot move it.
    deadline = time.monotonic() + context.keton_pass.deadline_seconds
    analysed_at = dart_now(now)
    source = menu.venue_ref.source
    metrics = context.metrics
    converter = converter_for(source)
    if source not in classify.KETON_SOURCES:
        metrics.count_keton_fallback("source_not_listed")
        return await rules_answer(menu, options, "notConfigured", context, now=now)
    if converter is None:
        metrics.count_keton_fallback("no_converter")
        return await rules_answer(menu, options, "notConfigured", context, now=now)
    state = await settled(context.keton, deadline - time.monotonic())
    if isinstance(state, ModelLoading):
        metrics.count_keton_fallback("load_timeout")
        return await rules_answer(menu, options, "timeout", context, now=now)
    if not isinstance(state, ModelReady):
        # Set to keton with no bundle loaded: the rule engine answers.
        metrics.count_keton_fallback("no_bundle")
        return await rules_answer(menu, options, "notConfigured", context, now=now)
    runtime: KetonRuntime = state.runtime
    engine = ModelEngine(model=KETON_MODEL, version=runtime.version)
    key = analysis_cache.cache_key(
        menu,
        model=cache_model(runtime.version),
        schema_version=ANALYSIS_SCHEMA_VERSION,
        # No options (#552): they change no Keton verdict (#526).
        options=None,
    )

    cached = await context.analysis_cache.read(key, ANALYSIS_CACHE_TTL_SECONDS, now)
    if cached is not None and cached.engine == engine:
        served = await _served(cached, menu, options)
        if served is not None:
            logger.info(
                "classify engine=keton cache=hit dishes=%d unclassified=%d",
                len(served.dishes),
                len(served.unclassified),
            )
            # A row a live answer wrote may still hold dishes past the cap
            # in the rule engine's hands (its second pass not done): D38.
            tail = await _tail_of_hit(menu, served, converter, key, runtime, context)
            return Classified(analysis=served, cache="hit", tail=tail)

    all_dishes = menu.all_dishes()
    inputs: DishInputs = await run_in_threadpool(converter, menu)
    if [dish_id for dish_id, _ in inputs] != [dish.id for dish in all_dishes]:
        metrics.count_keton_fallback("invalid_input")
        return await rules_answer(menu, options, "badResponse", context, now=now)
    # Only the first KETON_MAX_DISHES go to Keton (#552); the rest take the
    # rule engine's verdict in step 5, as a dish whose input is invalid does.
    max_dishes = context.keton_pass.max_dishes
    over_max = max(0, len(all_dishes) - max_dishes)
    valid = [
        (index, dish_input)
        for index, (_, dish_input) in enumerate(inputs[:max_dishes])
        if isinstance(dish_input, KetonDishInput)
    ]
    if not valid:
        metrics.count_keton_fallback("invalid_input")
        return await rules_answer(menu, options, "badResponse", context, now=now)

    texts = [dish_text(dish_input) for _, dish_input in valid]
    if not await _slot_by(context.keton_slots, deadline):
        # No slot in time (#552): the rule engine answers now, inside the
        # app's own wait, rather than an answer nobody is waiting for.
        metrics.count_keton_fallback("queue_timeout")
        return await rules_answer(menu, options, "timeout", context, now=now)
    try:
        try:
            # Timed inside the slot: the inference, not the queue for it.
            # ``perf_counter`` is monotonic, so a wall-clock step cannot
            # skew it. Observed back on the event loop (#539).
            started = time.perf_counter()
            logits, decided = await run_in_threadpool(_infer_and_decide, runtime, texts)
            metrics.observe_inference(time.perf_counter() - started)
        finally:
            context.keton_slots.release()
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
        return await rules_answer(menu, options, "badResponse", context, now=now)

    analysis = await run_in_threadpool(
        _finished_analysis,
        menu,
        options,
        composed,
        decisions,
        rules_needed=len(valid) < len(all_dishes),
    )
    if analysis is None:
        metrics.count_keton_fallback("invalid_analysis")
        return await rules_answer(menu, options, "badResponse", context, now=now)

    keep = context.may_keep_answer()
    if keep:
        await context.analysis_cache.write(key, analysis, now)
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
        invalid_input=len(all_dishes) - over_max - len(valid),
        over_max_dishes=over_max,
    )
    if keep:
        await _log_predictions(
            context,
            source=source,
            version=runtime.version,
            inputs=[dish_input for _, dish_input in valid],
            logits=logits,
            decided=decided,
            now=now,
        )
    if over_max == 0 or not context.settings.KETON_BACKGROUND_TAIL:
        return Classified(analysis=analysis, cache="miss")
    # The dishes past the cap, for the second pass (D38).
    tail = _tail_of(
        menu, analysis, inputs, key, runtime.version, max_dishes, fresh=True
    )
    return Classified(analysis=analysis, cache="miss", tail=tail)


async def _tail_of_hit(
    menu: Menu,
    served: MenuAnalysed,
    converter: Callable[[Menu], DishInputs],
    key: str,
    runtime: KetonRuntime,
    context: ClassifyContext,
) -> KetonTail | None:
    """The second pass a cache hit still needs (D38), or ``None``: none
    with ``KETON_BACKGROUND_TAIL`` off (the answer is then exactly what it
    was before D38), when the menu fits under ``KETON_MAX_DISHES``, or when
    no dish past the cap is left to the rule engine (the second pass
    already ran)."""
    max_dishes = context.keton_pass.max_dishes
    if (
        not context.settings.KETON_BACKGROUND_TAIL
        or len(menu.all_dishes()) <= max_dishes
    ):
        return None
    inputs: DishInputs = await run_in_threadpool(converter, menu)
    if [dish_id for dish_id, _ in inputs] != [dish.id for dish in menu.all_dishes()]:
        return None
    return _tail_of(menu, served, inputs, key, runtime.version, max_dishes, fresh=False)


def _tail_of(
    menu: Menu,
    analysis: MenuAnalysed,
    inputs: DishInputs,
    key: str,
    version: str,
    max_dishes: int,
    *,
    fresh: bool,
) -> KetonTail | None:
    """The dishes of ``analysis`` the second pass judges (D38): those at
    ``max_dishes`` or later in menu order whose input validates and whose
    verdict is the rule engine's (no Keton ``confidence``), with those the
    rules did not know (D91) beside them. ``None`` when there is none, or when
    ``analysis`` does not pair with ``menu``.

    A dish with no verdict is one the rules did not know or one Keton called
    ``notADish``. In an answer just made (``fresh``) it is the first. In a kept
    one it is the first only while another dish past the cap still has the
    rules' verdict: the second pass leaves none."""
    paired = _paired(menu.all_dishes(), analysis.dishes)
    if paired is None:
        return None
    indexes: list[int] = []
    chosen: list[KetonDishInput] = []
    ruled = fresh
    for index, ((_, dish_input), base) in enumerate(zip(inputs, paired, strict=True)):
        if (
            index >= max_dishes
            and (base is None or base.confidence is None)
            and isinstance(dish_input, KetonDishInput)
        ):
            ruled = ruled or base is not None
            indexes.append(index)
            chosen.append(dish_input)
    if not indexes or not ruled:
        return None
    return KetonTail(menu, analysis, tuple(indexes), tuple(chosen), key, version)


def _paired(
    dishes: Sequence[Dish], analysed: Sequence[AnalysedDish]
) -> list[AnalysedDish | None] | None:
    """Each of ``dishes`` (a menu's, in order) with its verdict in
    ``analysed`` (an analysis's, in the same order, a dish Keton called
    ``notADish`` left out), or ``None`` for a dish with none; ``None`` in
    place of the list when a verdict is left over (they do not pair)."""
    paired: list[AnalysedDish | None] = []
    position = 0
    for dish in dishes:
        if position < len(analysed) and analysed[position].dish_id == dish.id:
            paired.append(analysed[position])
            position += 1
        else:
            paired.append(None)
    return paired if position == len(analysed) else None


async def finish_tail(
    tail: KetonTail,
    context: ClassifyContext,
    *,
    now: datetime | None = None,
) -> MenuAnalysed | None:
    """``tail.analysis`` with its dishes past the cap judged by Keton: the
    second pass (D38). ``None`` when the bundle that made it is gone, or
    the inference or the analysis fails (each logged by its class name).

    The dishes run ``KETON_MAX_DISHES`` at a time, each batch in a slot
    taken only when one is idle (:func:`slot_when_idle`): a live request
    never queues behind this, and waits at most one batch, as long as one
    live inference. The whole analysis is written to the cache under
    ``tail.key``, each decided dish goes to the prediction log, and the
    dishes are counted as a fresh answer's are. Cancelled (the job timed
    out, or the server is stopping): the slot is given back and nothing
    is written.
    """
    state = context.keton
    if not isinstance(state, ModelReady) or state.runtime.version != tail.version:
        return None
    runtime: KetonRuntime = state.runtime
    moment = now or datetime.now(UTC)
    step = context.keton_pass.max_dishes
    decisions: list[Decision | None] = [None] * len(tail.menu.all_dishes())
    decided_all: list[Decision] = []
    keep = context.may_keep_answer()
    try:
        for start in range(0, len(tail.inputs), step):
            chunk = tail.inputs[start : start + step]
            await slot_when_idle(context.keton_slots)
            try:
                started = time.perf_counter()
                logits, decided = await run_in_threadpool(
                    _infer_and_decide, runtime, [dish_text(i) for i in chunk]
                )
                context.metrics.observe_inference(time.perf_counter() - started)
            finally:
                context.keton_slots.release()
            for index, decision in zip(
                tail.indexes[start : start + step], decided, strict=True
            ):
                decisions[index] = decision
            decided_all.extend(decided)
            if keep:
                await _log_predictions(
                    context,
                    source=tail.menu.venue_ref.source,
                    version=runtime.version,
                    inputs=chunk,
                    logits=logits,
                    decided=decided,
                    now=moment,
                )
        analysis = await run_in_threadpool(
            _with_tail, tail, decisions, dart_now(moment)
        )
    except Exception as error:  # noqa: BLE001 - ORT, numpy, the composer: many types
        logger.warning(
            "classify engine=keton second pass failed: %s", type(error).__name__
        )
        context.metrics.count_keton_fallback("inference_error")
        return None
    if analysis is None:
        context.metrics.count_keton_fallback("invalid_analysis")
        return None
    if keep:
        await context.analysis_cache.write(tail.key, analysis, moment)
    all_dishes = tail.menu.all_dishes()
    tail_ids = {all_dishes[index].id for index in tail.indexes}
    judged = [
        dish
        for dish in analysis.dishes
        if dish.dish_id in tail_ids and dish.confidence is not None
    ]
    logger.info("classify engine=keton second pass dishes=%d", len(tail.indexes))
    context.metrics.count_keton_answer(
        dishes=len(judged),
        unsure=sum(1 for dish in judged if dish.unsure),
        not_a_dish=sum(1 for d in decided_all if d.colour == "notADish"),
        invalid_input=0,
    )
    return analysis


def _with_tail(
    tail: KetonTail, decisions: Sequence[Decision | None], analysed_at: str
) -> MenuAnalysed | None:
    """``tail.analysis`` with Keton's verdict for each dish ``decisions``
    holds one for, validated; ``None`` when it does not pair with the menu
    or does not validate. A dish Keton calls ``notADish`` leaves the
    dishes, and a food one joins ``unclassified``, as in
    :func:`app.model.compose.compose_menu`. Blocks: runs in a worker
    thread."""
    menu = tail.menu
    all_dishes = menu.all_dishes()
    paired = _paired(all_dishes, tail.analysis.dishes)
    if paired is None:
        return None
    verdicts = [
        base if decision is None else compose_dish(dish, decision)
        for dish, base, decision in zip(all_dishes, paired, decisions, strict=True)
    ]
    return _validated(
        tail.analysis.model_copy(
            update={**_placed(menu, verdicts), "analysed_at": analysed_at}
        )
    )


async def _log_predictions(
    context: ClassifyContext,
    *,
    source: str,
    version: str,
    inputs: Sequence[KetonDishInput],
    logits: Logits,
    decided: Sequence[Decision],
    now: datetime,
) -> None:
    """Hand this answer's predictions to the log as one document (#535,
    D47), one dish entry per decided dish, and wait a bounded time for it
    to be written.

    Builds nothing when the log is off or ``source`` is skipped; a skipped
    batch is counted (#553). Never raises: a document that cannot be built
    is one ``outcome=failed`` line, a failed batch in the counters, and the
    answer goes out unchanged.
    """
    sink = context.prediction_log
    try:
        if not sink.enabled:
            return
        if source in prediction_log.PREDICTION_LOG_SKIP_SOURCES:
            context.metrics.count_log_batch("skipped_source")
            return
        dishes: list[dict[str, Any]] = [
            prediction_record(
                dish_input=dish_input.model_dump(mode="json"),
                logits={head: rows[row].tolist() for head, rows in logits.items()},
                decision=decision,
                bundle_version=version,
                source=source,
            )
            for row, (dish_input, decision) in enumerate(
                zip(inputs, decided, strict=True)
            )
        ]
        for document in prediction_documents(
            dishes,
            bundle_version=version,
            source=source,
            created_at=now.astimezone(UTC),
            retention_days=sink.retention_days,
        ):
            sink.record(document)
        await sink.settle()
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
    rules_needed: bool,
) -> MenuAnalysed | None:
    """``composed`` with the rule engine's verdict for each dish Keton did
    not decide (when ``rules_needed``), validated as a wire model; ``None``
    when it does not validate. Blocks: runs in a worker thread."""
    if rules_needed:
        composed = _merged(menu, composed, decisions, rule_verdicts(menu, options))
    return _validated(composed)


def _merged(
    menu: Menu,
    composed: MenuAnalysed,
    decisions: Sequence[Decision | None],
    rules: Sequence[AnalysedDish | None],
) -> MenuAnalysed:
    """``composed`` with the rule engine's verdict in place of each dish
    Keton did not decide, every dish in menu order.

    ``compose_menu`` keeps menu order and gives one ``AnalysedDish`` per
    decided dish that is not ``notADish``; ``rules`` holds one entry per dish
    of the menu, by position, ``None`` for one the rules do not know (D91).
    """
    keton_dishes = iter(composed.dishes)
    verdicts: list[AnalysedDish | None] = []
    for decision, rule in zip(decisions, rules, strict=True):
        if decision is None:
            verdicts.append(rule)
        elif decision.colour != "notADish":
            verdicts.append(next(keton_dishes))
        else:
            verdicts.append(None)
    return composed.model_copy(update=_placed(menu, verdicts))


def _placed(menu: Menu, verdicts: Sequence[AnalysedDish | None]) -> dict[str, object]:
    """``dishes`` and ``unclassified`` for one verdict per dish of ``menu``:
    a food dish with none is named, as in
    :func:`app.model.compose.compose_menu`."""
    kinds = dish_kinds_of(menu)
    return {
        "dishes": [verdict for verdict in verdicts if verdict is not None],
        "unclassified": [
            dish.name
            for dish, verdict in zip(menu.all_dishes(), verdicts, strict=True)
            if verdict is None and kinds[dish.id] is DishKind.FOOD
        ],
    }


def _validated(analysis: MenuAnalysed) -> MenuAnalysed | None:
    """``analysis`` validated as a wire model, lone surrogates made U+FFFD,
    or ``None`` when it does not validate."""
    try:
        return MenuAnalysed.model_validate(scrubbed(to_json(analysis)))
    except ValidationError:
        return None


async def _slot_by(slots: asyncio.Semaphore, deadline: float) -> bool:
    """Take one of ``slots``, waiting no later than ``deadline`` (a
    ``time.monotonic`` reading); whether one was taken (#552).

    A free slot is taken at once, whatever the time. A wait that times out
    leaves ``slots`` whole: ``Semaphore.acquire`` passes a slot it was
    handed just as it was cancelled on to the next waiter.
    """
    if not slots.locked():
        await slots.acquire()  # returns at once: a slot is free
        return True
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        return False
    try:
        await asyncio.wait_for(slots.acquire(), remaining)
    except TimeoutError:
        return False
    return True


IDLE_POLL_SECONDS = 0.05
"""How often the second pass looks for an idle Keton slot."""


async def slot_when_idle(
    slots: asyncio.Semaphore, poll_seconds: float = IDLE_POLL_SECONDS
) -> None:
    """Take one of ``slots`` for the second pass (D38), only at a moment
    when one is free and no live request is waiting for one.

    It never joins the semaphore's queue, so a live request that comes
    while it waits is always served first; holding at most one slot for
    one inference, it delays a live request by at most that inference,
    which the live request's own deadline (#552) still bounds. It waits as
    long as it must: the caller cancels it (a job stopped or timed out).
    ``locked()`` is true while a woken waiter has yet to run, so a slot
    just handed to a live request is never taken from it.
    """
    while slots.locked():
        await asyncio.sleep(poll_seconds)
    await slots.acquire()  # returns at once: a slot is free and none waits


async def _served(
    cached: MenuAnalysed, menu: Menu, options: AnalysisOptionsSnapshot
) -> MenuAnalysed | None:
    """The cached Keton analysis as the answer to ``menu`` under
    ``options``, or ``None`` when it does not answer this menu (a miss).

    It carries ``options`` in place of the options it was made under (#552):
    they change no Keton verdict (#526). A dish in it that the rule engine
    decided (input invalid, or past ``KETON_MAX_DISHES``) is decided again
    under ``options`` when they differ, because the rule engine applies the
    dietary toggles: the answer is the one a fresh inference would give.
    """
    served = cached.model_copy(update={"options": options})
    if not _fits(served, menu, options):
        return None
    if cached.options == options or all(
        dish.confidence is not None for dish in cached.dishes
    ):
        return served
    return await run_in_threadpool(_rules_dishes_redecided, served, menu, options)


def _rules_dishes_redecided(
    analysis: MenuAnalysed, menu: Menu, options: AnalysisOptionsSnapshot
) -> MenuAnalysed | None:
    """``analysis`` with each dish the rule engine decided (no Keton
    ``confidence``) replaced by the rule engine's verdict under ``options``,
    validated; ``None`` when its dishes are not in menu order or it does not
    validate. Blocks: runs in a worker thread."""
    paired = _paired(menu.all_dishes(), analysis.dishes)
    if paired is None:
        return None
    dishes: list[AnalysedDish] = []
    for kept, rule in zip(paired, rule_verdicts(menu, options), strict=True):
        if kept is None:
            continue
        again = kept if kept.confidence is not None else rule
        if again is None:
            return None
        dishes.append(again)
    return _validated(analysis.model_copy(update={"dishes": dishes}))
