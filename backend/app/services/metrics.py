"""In-process counters for text classification, Keton's above all (#539).

One :class:`Metrics` lives in ``app.state.metrics`` (built in
``create_app``) and reaches :func:`app.services.classify.classify` through
``ClassifyContext.metrics``. ``GET /v1/admin/metrics``
(``app.routers.admin``) returns :meth:`Metrics.snapshot` as JSON.

**No user record.** Every label is a name from a closed set defined here:
the answer (:data:`ANSWERS`), the menu source (:data:`SOURCES`, the
``MenuSourceName`` literal), the dish engine (:data:`DISH_ENGINES`), the
verdict (:data:`VERDICTS`), the rules reason (:data:`RULES_REASONS`, the
``RulesReason`` literal), Keton's fallback cause (:data:`FALLBACK_CAUSES`),
the prediction log's outcome (:data:`PREDICTION_LOG_OUTCOMES`), the App
Check status of a write (:data:`APP_CHECK_STATUSES`, D52) and what the
menu-store write cap did in which window (:data:`STORE_CAP_EVENTS`,
:data:`STORE_CAP_WINDOWS`, D56), and for the dish facts (D64) the answer
(:data:`FACTS_ANSWERS`), the refusal (:data:`FACTS_REFUSALS`) and what
became of a request to the paid model (:data:`FACTS_REQUEST_OUTCOMES`). Every
counter is created at zero when the object is built, and a value outside
its set is dropped rather than added, so the snapshot's key set is fixed: no
venue, dish, install id, fingerprint, URI or any other text a request or a
setting carried can ever become a key. The methods take only labels,
numbers and (for the log's last write) a time.

**Concurrency.** Every method is called on the event loop, by ``async``
code between two awaits (after an inference's await has returned) or by a
done callback the loop runs (the prediction log's ``_finished``), and the
admin route that reads the snapshot is ``async`` too. The loop runs one
coroutine at a time, so an increment and a snapshot never interleave and no
lock is needed. Nothing here awaits, blocks or does I/O, and every method
is a few dictionary updates, so counting cannot slow a request down.

**The photo reader's counters** (#561) are the exception to "every method
runs on the loop": Surya reads in worker threads, so its pages, requests,
loop-guard lines and gate skips are counted by the reader's own
thread-safe ``app.reading.surya.SuryaCounters``. :meth:`Metrics.attach_photo_reader`
hands this object that counter's ``snapshot``, and :meth:`Metrics.snapshot`
copies it under ``photo_reader``; with no Surya reader the block is all
zeros (:func:`photo_reader_zero`), so the key set is the same either way.

**Lifetime.** The counters live in process memory and start from zero at
every restart (one process, one worker, like ``RateLimiter``; #109). The
snapshot carries :attr:`Metrics.started_at` so an operator reads the numbers
as "since then".

**Relation to the prediction log** (#535, ``app.services.prediction_log``).
That log is the record of each fresh Keton answer, one document per
analysis in the store (D47), when ``PREDICTION_LOG_ENABLED`` is set. These
counters are the always-on summary: they need no database, hold no dish,
and also cover cache hits and rules answers, which the log never sees. They
also count what became of the log's writes (#553): whether it is
configured, each batch (one document, one menu's dishes) by
:data:`PredictionLogOutcome`, the records (dishes) written and when it last
wrote, so a deployment that answers every menu while saving nothing shows
it here. The writer counts on the event loop too: its writes are tasks
there.

Imports no web, HTTP or database code.
"""

import math
from collections.abc import Callable, Mapping
from datetime import UTC, datetime
from typing import Any, Final, Literal, get_args

from app.keto.models import MenuSourceName, Verdict

Answer = Literal["cache_hit", "keton", "rules"]
"""What answered one menu: an analysis-cache hit (of a Keton analysis), a
fresh Keton analysis, or the rule engine."""

DishEngine = Literal["keton", "rules"]
"""What gave one dish its verdict. In a Keton analysis a dish whose input
did not validate (#544), or that came past ``KETON_MAX_DISHES`` (#552),
holds the rule engine's verdict and counts as ``rules``."""

RulesReason = Literal["notConfigured", "timeout", "rateLimited", "badResponse"]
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
* ``rate_limited``: Keton's bucket was empty (every route takes the rules,
  #557).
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

PredictionLogOutcome = Literal["written", "dropped", "failed", "skipped_source"]
"""What became of one batch (one menu's records) meant for Keton's
prediction log (#553):

* ``written``: the store took it.
* ``dropped``: ``MAX_PENDING`` writes were already waiting, so it was never
  queued.
* ``failed``: its records could not be built, or it could not be queued, or
  opening the client or the write raised (the server down or slow, a wrong
  URI).
* ``skipped_source``: its source is in ``PREDICTION_LOG_SKIP_SOURCES``, so
  it was never handed to the writer.
"""

PREDICTION_LOG_OUTCOMES: Final[tuple[PredictionLogOutcome, ...]] = get_args(
    PredictionLogOutcome
)
"""Every :data:`PredictionLogOutcome`."""

ImprovementOutcome = Literal["queued", "queue_full", "finished", "failed", "kept_first"]
"""What became of a scan offered a background improvement (#567):

* ``queued``: a job was queued and its id answered.
* ``queue_full``: ``SCAN_IMPROVE_MAX_QUEUE`` jobs were already waiting, so
  the scan answered with no improvement.
* ``finished``: a job ended ``done`` (whichever reading it kept).
* ``failed``: a job ended ``failed`` (the reader raised or ran past
  ``SCAN_IMPROVE_JOB_TIMEOUT_SECONDS``).
* ``kept_first``: a finished job kept the first reading (counted in
  ``finished`` too).

A menu job (D38, ``menu_improvements``) is counted under the same names;
its ``kept_first`` is a job that ended without judging the rest (Keton was
gone, or the answer it was given no longer fit the menu).
"""

IMPROVEMENT_OUTCOMES: Final[tuple[ImprovementOutcome, ...]] = get_args(
    ImprovementOutcome
)
"""Every :data:`ImprovementOutcome`."""

PAGE_SECONDS_BUCKETS: Final[tuple[float, ...]] = (10.0, 30.0, 60.0, 120.0, 300.0, 600.0)
"""The upper edges, in seconds, of the improvement's seconds-per-page
histogram (#567): Surya took 9 s a page on a GPU and 200 to 490 s on 8 CPU
cores (#561). Read like :data:`LATENCY_BUCKETS`."""

_PAGE_BUCKET_NAMES: Final[tuple[str, ...]] = (
    *(f"{edge:g}" for edge in PAGE_SECONDS_BUCKETS),
    "+Inf",
)


AppCheckStatus = Literal["valid", "invalid", "missing", "unavailable"]
"""``app.services.app_check.AppCheckStatus``, repeated here so this module
imports no web code; a test pins the two equal. What one write's App Check
token was, counted while ``APP_CHECK_MODE`` is not ``off`` (D52)."""

APP_CHECK_STATUSES: Final[tuple[AppCheckStatus, ...]] = get_args(AppCheckStatus)
"""Every :data:`AppCheckStatus`."""

StoreCapWindow = Literal["hour", "day"]
"""A window of the server-wide cap on menu-store writes (D56, #705):
``MENU_STORE_WRITES_PER_HOUR`` or ``MENU_STORE_WRITES_PER_DAY``."""

STORE_CAP_WINDOWS: Final[tuple[StoreCapWindow, ...]] = get_args(StoreCapWindow)
"""Every :data:`StoreCapWindow`."""

StoreCapEvent = Literal["near_cap", "refused"]
"""What the write cap did (D56): a write brought a window to 80% of its cap
(once per climb past it), or a write was refused because a window was
full."""

STORE_CAP_EVENTS: Final[tuple[StoreCapEvent, ...]] = get_args(StoreCapEvent)
"""Every :data:`StoreCapEvent`."""


FactsAnswer = Literal["hit", "miss"]
"""How ``POST /v1/facts`` answered a menu (D64): from the facts cache alone,
or with something just read by the model."""

FACTS_ANSWERS: Final[tuple[FactsAnswer, ...]] = get_args(FactsAnswer)
"""Every :data:`FactsAnswer`."""

FactsRefusal = Literal[
    "notConfigured",
    "budgetSpent",
    "rateLimited",
    "badResponse",
    "timeout",
    "internalError",
]
"""Why ``POST /v1/facts`` answered no facts for a menu it could read (D64):
the reason in its error body."""

FACTS_REFUSALS: Final[tuple[FactsRefusal, ...]] = get_args(FactsRefusal)
"""Every :data:`FactsRefusal`."""

FactsRequestOutcome = Literal["answered", "busy", "refused", "timeout", "failed"]
"""What became of one request to the paid model (D64): it answered (whatever
the answer was worth), it was busy (429, 503, 529), it refused the request
(another 4xx: a wrong key or model id), it did not answer in time, or it
failed some other way."""

FACTS_REQUEST_OUTCOMES: Final[tuple[FactsRequestOutcome, ...]] = get_args(
    FactsRequestOutcome
)
"""Every :data:`FactsRequestOutcome`."""


PHOTO_READER_OUTCOMES: Final = ("surya", "truncated", "tesseract", "unread")
"""How a page the photo reader read was read (``app.reading.surya.Outcome``;
a test pins the two equal): by Surya, by Surya cut off at the token limit,
by Tesseract in Surya's place, or not at all."""


def photo_reader_zero() -> dict[str, Any]:
    """The ``photo_reader`` block when no page was read: the shape of
    ``SuryaCounters.snapshot()`` (a test pins the two equal), all zeros."""
    return {
        "pages": dict.fromkeys(PHOTO_READER_OUTCOMES, 0),
        "requests": 0,
        "retries": 0,
        "loop_guard_lines_removed": 0,
        "loop_guard_lines_shortened": 0,
        "skipped_too_small": 0,
        "skipped_no_text": 0,
    }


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
        # The prediction log's writes (#553).
        self._log_configured = False
        self._log_batches: dict[str, int] = dict.fromkeys(PREDICTION_LOG_OUTCOMES, 0)
        self._log_records = 0
        self._log_last_written_at: datetime | None = None
        # Scan improvement jobs (#567).
        self._improvements: dict[str, int] = dict.fromkeys(IMPROVEMENT_OUTCOMES, 0)
        # Menu jobs: a Keton answer's dishes past KETON_MAX_DISHES, judged
        # in the background (KETON_BACKGROUND_TAIL).
        self._menu_improvements: dict[str, int] = dict.fromkeys(IMPROVEMENT_OUTCOMES, 0)
        self._page_buckets = dict.fromkeys(_PAGE_BUCKET_NAMES, 0)
        self._page_count = 0
        self._page_sum = 0.0
        # The photo reader's own thread-safe counters (#561), when one is.
        self._photo_reader: Callable[[], Mapping[str, Any]] | None = None
        # App Check on the writes (D52): one count per checked write.
        self._app_check: dict[str, int] = dict.fromkeys(APP_CHECK_STATUSES, 0)
        # The server-wide cap on menu-store writes (D56).
        self._store_cap: dict[str, dict[str, int]] = {
            event: dict.fromkeys(STORE_CAP_WINDOWS, 0) for event in STORE_CAP_EVENTS
        }
        # The dish facts a paid model reads (D64).
        self._facts_answers: dict[str, int] = dict.fromkeys(FACTS_ANSWERS, 0)
        self._facts_refusals: dict[str, int] = dict.fromkeys(FACTS_REFUSALS, 0)
        self._facts_requests: dict[str, int] = dict.fromkeys(FACTS_REQUEST_OUTCOMES, 0)
        self._facts_dishes = {"read": 0, "unread": 0}
        self._facts_near_cap = 0

    def attach_photo_reader(self, snapshot: Callable[[], Mapping[str, Any]]) -> None:
        """Report the photo reader's counters (``SuryaCounters.snapshot``)
        under ``photo_reader`` (#561)."""
        self._photo_reader = snapshot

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

    def mark_log_configured(self) -> None:
        """The prediction log is a real writer (``PREDICTION_LOG_ENABLED`` and
        Keton on). The null log never calls this, so it reads ``false``."""
        self._log_configured = True

    def count_log_batch(
        self, outcome: str, *, records: int = 0, at: datetime | None = None
    ) -> None:
        """One batch meant for the prediction log ended as ``outcome``. A
        ``written`` one also adds its ``records`` and, with ``at``, sets
        when the log last wrote."""
        if outcome not in self._log_batches:
            return
        self._log_batches[outcome] += 1
        if outcome == "written":
            self._log_records += max(0, records)
            if at is not None:
                self._log_last_written_at = at.astimezone(UTC)

    def count_app_check(self, status: str) -> None:
        """One write whose App Check token was ``status`` (D52)."""
        if status in self._app_check:
            self._app_check[status] += 1

    def count_store_cap(self, event: str, window: str) -> None:
        """One ``event`` of the menu-store write cap in ``window`` (D56)."""
        row = self._store_cap.get(event)
        if row is not None and window in row:
            row[window] += 1

    def count_facts_answer(self, answer: str, *, read: int, unread: int) -> None:
        """One menu answered with facts (D64): ``read`` dishes with a record
        and ``unread`` without."""
        if answer not in self._facts_answers:
            return
        self._facts_answers[answer] += 1
        self._facts_dishes["read"] += max(0, read)
        self._facts_dishes["unread"] += max(0, unread)

    def count_facts_refusal(self, reason: str) -> None:
        """One menu answered with no facts, for ``reason`` (D64)."""
        if reason in self._facts_refusals:
            self._facts_refusals[reason] += 1

    def count_facts_request(self, outcome: str) -> None:
        """One request to the paid model that ended as ``outcome`` (D64)."""
        if outcome in self._facts_requests:
            self._facts_requests[outcome] += 1

    def count_facts_near_cap(self) -> None:
        """The month's spend reached 80% of its cap (D64)."""
        self._facts_near_cap += 1

    def count_improvement(self, outcome: str, *, kind: str = "scan") -> None:
        """One scan improvement ended as ``outcome`` (#567); with ``kind``
        ``menu``, one menu job judging a Keton answer's dishes past
        ``KETON_MAX_DISHES``, counted under ``menu_improvements``."""
        family = self._menu_improvements if kind == "menu" else self._improvements
        if outcome in family:
            family[outcome] += 1

    def observe_improved_page(self, seconds: float) -> None:
        """One page an improvement job read, in ``seconds`` (#567)."""
        if not math.isfinite(seconds) or seconds < 0:
            return
        for name, edge in zip(_PAGE_BUCKET_NAMES, PAGE_SECONDS_BUCKETS, strict=False):
            if seconds <= edge:
                self._page_buckets[name] += 1
                break
        else:
            self._page_buckets["+Inf"] += 1
        self._page_count += 1
        self._page_sum += seconds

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
                                             "count", "sum"}},
             "prediction_log": {"configured", "written_records",
                                "written_batches", "dropped_batches",
                                "failed_batches",
                                "skipped_source_batches",
                                "last_written_at"},
             "scan_improvements": {outcome: n,
                                   "page_seconds": {"buckets": {edge: n},
                                                    "count", "sum"}},
             "menu_improvements": {outcome: n},
             "photo_reader": {"pages": {outcome: n}, "requests", "retries",
                              "loop_guard_lines_removed",
                              "loop_guard_lines_shortened",
                              "skipped_too_small", "skipped_no_text"},
             "app_check": {status: n},
             "menu_store": {"near_cap": {window: n}, "refused": {window: n}},
             "facts": {"answers": {answer: n}, "refusals": {reason: n},
                       "dishes": {"read", "unread"},
                       "requests": {outcome: n}, "near_cap"}}

        ``last_written_at`` is UTC ISO 8601, or ``None`` before the first
        write.
        """
        last = self._log_last_written_at
        reader = self._photo_reader
        photo_reader = (
            photo_reader_zero()
            if reader is None
            else {
                key: dict(value) if isinstance(value, Mapping) else value
                for key, value in reader().items()
            }
        )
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
            "prediction_log": {
                "configured": self._log_configured,
                "written_records": self._log_records,
                **{f"{o}_batches": n for o, n in self._log_batches.items()},
                "last_written_at": None if last is None else last.isoformat(),
            },
            "scan_improvements": {
                **self._improvements,
                "page_seconds": {
                    "buckets": dict(self._page_buckets),
                    "count": self._page_count,
                    "sum": self._page_sum,
                },
            },
            "menu_improvements": dict(self._menu_improvements),
            "photo_reader": photo_reader,
            "app_check": dict(self._app_check),
            "menu_store": {event: dict(row) for event, row in self._store_cap.items()},
            "facts": {
                "answers": dict(self._facts_answers),
                "refusals": dict(self._facts_refusals),
                "dishes": dict(self._facts_dishes),
                "requests": dict(self._facts_requests),
                "near_cap": self._facts_near_cap,
            },
        }
