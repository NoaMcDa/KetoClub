"""The shared store's own analysis of an uploaded menu (D55, #704).

``POST /v1/menus`` never stores the verdicts an upload carries: anyone who
can reach the backend could otherwise put a pasta menu on the map as all
green. The upload's ``analysis`` is still read and checked (#688), then
dropped. What the store keeps beside the menu is :func:`own_analysis`'s:
the server's own engine, the one ``/v1/classify``,
``/v1/scan`` and ``/v1/website-menu`` answer with (D25, #527), never a
language model (D34).

* **The analysis cache first.** The app's analysis normally came from this
  server, which kept it under the menu's digest (``analysis_cache``, 7
  days), so an honest upload costs no inference: the cached Keton analysis
  is stored, exactly what the app was shown (minus its ``options``).
* **Else one Keton inference**, under Keton's slot and deadline, as any
  route's. The cache then keeps it, so a
  menu is classified at most once per ``ANALYSIS_CACHE_TTL_SECONDS``
  however often it is uploaded.
* **Else nothing.** When only the rule engine could answer (Keton off or
  not loaded, a source Keton does not read, a bundle still loading or no
  slot before the deadline, a failure), the menu is stored with no analysis,
  as a rules-only menu always was (D24): a rules result never counts.

The analysis is made under :func:`store_options` (the default net-carb
limit, no dietary toggle), not the uploader's own settings: Keton's verdicts
ignore them (#526), and the dishes the rule engine decided inside a Keton
analysis are decided again under them, so the stored analysis depends on
the menu alone.

It counts in ``app.state.metrics`` only what Keton did (an inference, a
fallback); the ``menus`` counters are for answers a client was shown.
"""

from dataclasses import replace
from datetime import UTC, datetime

from starlette.concurrency import run_in_threadpool

from app.keto.language import menu_language
from app.keto.models import (
    AnalysisOptionsSnapshot,
    Menu,
    MenuAnalysed,
    counts_as_analysis,
)
from app.keto.unsure import without_unsure_greens
from app.keto.vocabulary import vocabulary
from app.model.runtime_state import may_answer
from app.services.classify import ClassifyContext, engine_plan


def store_options() -> AnalysisOptionsSnapshot:
    """The options the store's own analysis is made under: the default
    net-carb limit (``defaultNetCarbLimitGrams``) and no dietary toggle."""
    return AnalysisOptionsSnapshot(
        net_carb_limit_grams=vocabulary().caps.default_net_carb_limit_grams,
        dietary_constraints=[],
    )


async def own_analysis(
    menu: Menu,
    context: ClassifyContext,
    *,
    now: datetime | None = None,
) -> MenuAnalysed | None:
    """The server's own analysis of ``menu`` for the shared store, or
    ``None`` when the server has none that counts (module docstring).

    Never raises for an engine failure; makes no network
    request. ``now`` stamps a fresh analysis and measures the cache's TTL.
    """
    if not menu.all_dishes():
        return None
    plan = engine_plan(
        context.settings,
        menu.venue_ref.source,
        language=await run_in_threadpool(menu_language, menu),
        has_bundle=may_answer(context.keton),
    )
    if plan != "keton":
        # The rule engine would answer, and a rules result is never stored.
        return None
    # Imported here, not at the top: Keton's modules import numpy, and a
    # server that does not run Keton never imports them (#522).
    from app.services import keton_classify

    result = await keton_classify.classify_with_keton(
        menu,
        store_options(),
        # The upload has spent the store's write cap itself (D56, D74).
        replace(context, write_cap=None),
        now=now or datetime.now(UTC),
    )
    if not counts_as_analysis(result.analysis.engine):
        return None
    # Keton's cache holds what it judged; the store holds what may be shown.
    return without_unsure_greens(menu, result.analysis)
