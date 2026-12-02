"""In-process counters for text classification, Keton's above all (#539).

One :class:`Metrics` lives in ``app.state.metrics`` (built in
``create_app``) and reaches :func:`app.services.classify.classify` through
``ClassifyContext.metrics``. ``GET /v1/admin/metrics``
(``app.routers.admin``) returns :meth:`Metrics.snapshot` as JSON.

**No user record.** Every label is a name from a closed set defined here:
the answer (:data:`ANSWERS`), the menu source (:data:`SOURCES`, the
``MenuSourceName`` literal), the dish engine (:data:`DISH_ENGINES`), the
verdict (:data:`VERDICTS`), the rules reason (:data:`RULES_REASONS`, the
``RulesReason`` literal) and Keton's fallback cause
(:data:`FALLBACK_CAUSES`). Every counter is created at zero when the object
is built, and a value outside its set is dropped rather than added, so the
snapshot's key set is fixed: no venue, dish, install id, fingerprint or any
other text a request carried can ever become a key. The methods take only
labels and numbers.

**Concurrency.** Every method is called on the event loop, by ``async``
code between two awaits (after an inference's await has returned), and the
admin route that reads the snapshot is ``async`` too. The loop runs one
coroutine at a time, so an increment and a snapshot never interleave and no
lock is needed. Nothing here awaits, blocks or does I/O, and every method
is a few dictionary updates, so counting cannot slow a request down.

**Lifetime.** The counters live in process memory and start from zero at
every restart (one process, one worker, like ``RateLimiter``; #109). The
snapshot carries :attr:`Metrics.started_at` so an operator reads the numbers
as "since then".

**Relation to the prediction log** (#535, ``app.services.prediction_log``).
That log is the per-dish record of a fresh Keton answer, kept in MongoDB
when ``MONGODB_URI`` is set, and it counts its own dropped writes in its log
lines. These counters are the always-on summary: they need no database, hold
no dish, and also cover cache hits, Gemini answers and rules answers, which
the log never sees. Nothing here counts the log's writes.

Imports no web, HTTP or database code.
"""

import math
from datetime import UTC, datetime
from typing import Any, Final, Literal, get_args

from app.keto.models import MenuSourceName, Verdict

Answer = Literal["cache_hit", "keton", "llm", "rules"]
"""What answered one menu: an analysis-cache hit (of a Gemini or a Keton
analysis), a fresh Keton analysis, a fresh Gemini analysis, or the rule
engine."""

DishEngine = Literal["keton", "llm", "rules"]
"""What gave one dish its verdict. In a Keton analysis a dish whose input
did not validate (#544) holds the rule engine's verdict and counts as
``rules``."""

RulesReason = Literal[
    "notConfigured", "offline", "timeout", "rateLimited", "badResponse", "unavailable"
]
"""``app.services.classify.RulesReason``, repeated here so this module
imports nothing from a module that imports web code; a test pins the two
equal."""

FallbackCause = Literal[
    "source_not_listed",
    "no_converter",
    "no_bundle",
    "rate_limited",
    "invalid_input",
    "inference_error",
    "invalid_analysis",
    "queue_timeout",
]
"""Why a menu meant for Keton was answered by the rule engine:

* ``source_not_listed``: the source is not in ``KETON_SOURCES`` (#536).
* ``no_converter``: the source is listed but Keton has no converter for it.
* ``no_bundle``: no bundle is loaded.
* ``rate_limited``: Keton's bucket was empty and the caller takes rules.
* ``invalid_input``: no dish's input validated, or the converter did not
  answer dish for dish (#544).
* ``inference_error``: inference, the decision or the composer raised.
* ``invalid_analysis``: the composed analysis did not validate.
* ``queue_timeout``: no inference slot came free before
  ``KETON_DEADLINE_SECONDS`` (#552).
"""

ANSWERS: Final[tuple[Answer, ...]] = get_args(Answer)
"""Every :data:`Answer`."""
SOURCES: Final[tuple[MenuSourceName, ...]] = get_args(MenuSourceName)
"""Every ``MenuSourceName``."""
DISH_ENGINES: Final[tuple[DishEngine, ...]] = get_args(DishEngine)
"""Every :data:`DishEngine`."""
VERDICTS: Final[tuple[Verdict, ...]] = get_args(Verdict)
"""Every ``Verdict``: ``orderAsIs``, ``modifiable``, ``nonKeto``."""
RULES_REASONS: Final[tuple[RulesReason, ...]] = get_args(RulesReason)
"""Every :data:`RulesReason`."""
FALLBACK_CAUSES: Final[tuple[FallbackCause, ...]] = get_args(FallbackCause)
"""Every :data:`FallbackCause`."""

LATENCY_BUCKETS: Final[tuple[float, ...]] = (0.25, 0.5, 1.0, 2.5, 5.0, 10.0, 30.0)
"""The upper edges, in seconds, of the inference-time histogram. A time
lands in the first bucket whose edge it does not exceed (an edge belongs to
its own bucket: 0.25 s is in ``"0.25"``); past 30 s it lands in ``"+Inf"``.
The buckets are not cumulative."""

_BUCKET_NAMES: Final[tuple[str, ...]] = (
    *(f"{edge:g}" for edge in LATENCY_BUCKETS),
    "+Inf",
)


class Metrics:
    """Integer counters with fixed labels, and an inference-time histogram.

    See the module docstring for the label sets, why no lock is needed and
    what a restart does.
    """

    def __init__(self, *, now: datetime | None = None) -> None:
        self.started_at: Final[datetime] = (now or datetime.now(UTC)).astimezone(UTC)
        """When counting began: this process's start, in UTC."""
        # Keyed by ``str`` so a label of any type can be looked up (and
        # dropped when it is not in the set); every key is from a set above.
        self._menus: dict[str, dict[str, int]] = {
            a: dict.fromkeys(SOURCES, 0) for a in ANSWERS
        }
        self._dishes: dict[str, dict[str, int]] = {
            e: dict.fromkeys(VERDICTS, 0) for e in DISH_ENGINES
        }
        self._unclassified = 0
        self._rules_reasons: dict[str, int] = dict.fromkeys(RULES_REASONS, 0)
        self._fallbacks: dict[str, int] = dict.fromkeys(FALLBACK_CAUSES, 0)
        self._keton = {
            "dishes": 0,
            "unsure": 0,
            "not_a_dish": 0,
            "invalid_input": 0,
            "over_max_dishes": 0,
        }
        self._buckets = dict.fromkeys(_BUCKET_NAMES, 0)
        self._latency_count = 0
        self._latency_sum = 0.0

    def count_menu(self, answer: str, source: str) -> None:
        """One menu answered by ``answer`` for a menu from ``source``."""
        row = self._menus.get(answer)
        if row is not None and source in row:
            row[source] += 1

    def count_dish(self, engine: str, verdict: str) -> None:
        """One dish given ``verdict`` by ``engine``."""
        row = self._dishes.get(engine)
        if row is not None and verdict in row:
            row[verdict] += 1

    def count_unclassified(self, names: int) -> None:
        """``names`` dishes an analysis listed as unclassified."""
        self._unclassified += max(0, names)

    def count_rules_reason(self, reason: str) -> None:
        """One rules answer stamped ``reason``."""
        if reason in self._rules_reasons:
            self._rules_reasons[reason] += 1

    def count_keton_fallback(self, cause: str) -> None:
        """One menu meant for Keton answered by the rule engine, for
        ``cause``."""
        if cause in self._fallbacks:
            self._fallbacks[cause] += 1

    def count_keton_answer(
        self,
        *,
        dishes: int,
        unsure: int,
        not_a_dish: int,
        invalid_input: int,
        over_max_dishes: int = 0,
    ) -> None:
        """One fresh Keton answer: the ``dishes`` Keton gave a verdict, of
        which ``unsure`` the green guard marked unsure, the ``not_a_dish``
        items it called not a dish, the ``invalid_input`` dishes that took
        the rule engine's verdict because their input did not validate, and
        the ``over_max_dishes`` that took it because they came after the
        first ``KETON_MAX_DISHES`` (#552)."""
        self._keton["dishes"] += max(0, dishes)
        self._keton["unsure"] += max(0, unsure)
        self._keton["not_a_dish"] += max(0, not_a_dish)
        self._keton["invalid_input"] += max(0, invalid_input)
        self._keton["over_max_dishes"] += max(0, over_max_dishes)

    def observe_inference(self, seconds: float) -> None:
        """One Keton inference of a whole menu that took ``seconds``."""
        if not math.isfinite(seconds) or seconds < 0:
            return
        for name, edge in zip(_BUCKET_NAMES, LATENCY_BUCKETS, strict=False):
            if seconds <= edge:
                self._buckets[name] += 1
                break
        else:
            self._buckets["+Inf"] += 1
        self._latency_count += 1
        self._latency_sum += seconds

    def snapshot(self) -> dict[str, Any]:
        """Every counter as a plain, JSON-ready dict of fresh copies.

        Always holds every key of every closed set, with zero for what has
        not happened::

            {"started_at", "menus": {answer: {source: n}},
             "dishes": {engine: {verdict: n}}, "unclassified",
             "rules_reasons": {reason: n},
             "keton": {"dishes", "unsure", "not_a_dish", "invalid_input",
                       "over_max_dishes", "fallbacks": {cause: n},
                       "inference_seconds": {"buckets": {edge: n},
                                             "count", "sum"}}}
        """
        return {
            "started_at": self.started_at.isoformat(),
            "menus": {a: dict(row) for a, row in self._menus.items()},
            "dishes": {e: dict(row) for e, row in self._dishes.items()},
            "unclassified": self._unclassified,
            "rules_reasons": dict(self._rules_reasons),
            "keton": {
                **self._keton,
                "fallbacks": dict(self._fallbacks),
                "inference_seconds": {
                    "buckets": dict(self._buckets),
                    "count": self._latency_count,
                    "sum": self._latency_sum,
                },
            },
        }
