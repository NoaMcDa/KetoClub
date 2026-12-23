"""Keton's prediction log: every fresh Keton answer, kept for 90 days (#535,
D47).

So that Keton's accuracy on real menus can be measured against our own
labels (``tools/prediction_stats.py``), each fresh Keton analysis becomes
**one document** of the store's ``predictions`` (a Firestore collection in
the cloud, a table on the SQL store; owner's decision on #649,
2026-12-13). A document (:func:`prediction_document`) holds exactly
:data:`DOCUMENT_KEYS`: the bundle version, the menu source, when it was
made, when it expires (``PREDICTION_LOG_RETENTION_DAYS`` later; Firestore's
TTL policy deletes it then) and ``dishes``, one entry per dish Keton
decided (:func:`prediction_record`) with exactly :data:`DISH_KEYS`: a key
naming the dish, the dish as Keton received it (the #544 input JSON),
Keton's raw output (the heads' logits and the #517 decision), the final
verdict and whether the green guard made it unsure. A menu with more than
:data:`MAX_DISHES_PER_DOCUMENT` dishes is split over several documents, so
none passes Firestore's 1 MiB.

What a document never holds: an install id, an IP address, a header, a
request, a venue reference or anything else that names a user or a device
(CLAUDE.md, D24). Neither function takes any of them, so none can reach a
document. Leaving the venue out is an open point of #535; adding it means
adding a key to :data:`DOCUMENT_KEYS` and a parameter here, and nothing
else.

The log is off unless ``PREDICTION_LOG_ENABLED`` is set (and Keton is on):
the app then holds a :class:`NullPredictionLog` and nothing is ever built.

**Why the log can never fail a request, and hardly delays one.**
:meth:`PredictionLog.record` is a plain function that does no I/O: it starts
one task on the event loop that hands the document to the store, and
returns. Its whole body is inside ``try``, so it never raises. The write is
bounded by ``PREDICTION_LOG_TIMEOUT_SECONDS``; any error or timeout is one
log line, ``prediction_log outcome=failed error=<type name>``, and is
dropped.

The answer then waits for the write (:meth:`PredictionLog.settle`), at most
``PREDICTION_LOG_WAIT_SECONDS`` (#772): Cloud Run gives an instance a CPU
only while it answers a request, so a write left for after the answer stood
still, timed out when the next request woke the process, and was lost. A
write takes some tens of milliseconds beside an inference of seconds. One
that takes longer goes on in the background, as far as it can.

At most :data:`MAX_PENDING` writes wait at once; past that a new write is
dropped and counted (``outcome=dropped``), so a slow store cannot fill
memory. Firestore's client is asynchronous; the SQL store writes on a
one-thread executor of its own (``app.store.sql``), so a stuck database
never takes the threads other work needs.

A log line here never carries dish text, a dish id or an error's message
(which may name a host): only the outcome, counts and the error's type name.

**Counted for the operator** (#553). The writer is handed the app's
:class:`~app.services.metrics.Metrics` and counts each document by outcome
there (``GET /v1/admin/metrics``, block ``prediction_log``): a batch is one
document, a record one dish. Everything runs on the event loop, so the
counting keeps that module's no-lock rule. :meth:`PredictionLog.aclose`
waits for the writes under way as an answer does, then cancels what is
left; a cancelled write is not counted: the process is shutting down.
"""

import asyncio
import hashlib
import json
import logging
from collections.abc import Mapping, Sequence
from datetime import UTC, datetime, timedelta
from typing import TYPE_CHECKING, Any, Final, Protocol

from app.config import Settings
from app.keto.models import MenuSourceName
from app.services.metrics import Metrics

if TYPE_CHECKING:
    from app.model.decision import Decision

logger = logging.getLogger("ketoclub.prediction_log")
"""Prints through the ``ketoclub`` parent's handler (``app.logs``, #467)."""

DOCUMENT_KEYS: Final[tuple[str, ...]] = (
    "bundle_version",
    "source",
    "created_at",
    "expires_at",
    "dishes",
)
"""Every key of a prediction document, and no other."""

DISH_KEYS: Final[tuple[str, ...]] = ("key", "input", "output", "verdict", "unsure")
"""Every key of one dish of a document, and no other."""

VERDICTS: Final[tuple[str, ...]] = ("orderAsIs", "modifiable", "nonKeto", "notADish")
"""A dish's ``verdict``: Keton's colour after the green guard."""

PREDICTION_LOG_RETENTION_DAYS: Final = 90
"""How many days a document is kept (the owner's decision in #649)."""

PREDICTION_LOG_TIMEOUT_SECONDS: Final = 5.0
"""The longest one write may take; a slower one is dropped and counted."""

PREDICTION_LOG_WAIT_SECONDS: Final = 1.0
"""The longest an answer waits for its write (#772); a slower write goes on
behind it."""

PREDICTION_LOG_SKIP_SOURCES: Final[frozenset[MenuSourceName]] = frozenset()
"""Sources whose predictions are not logged. None: a pasted menu is logged
like any other until the owner decides otherwise (#535)."""

MAX_PENDING: Final = 64
"""The most writes (one per document) that may wait at once; more are
dropped."""

MAX_DISHES_PER_DOCUMENT: Final = 200
"""The most dishes one document holds. One dish is about 1 KB (its input
and five heads' logits), so 200 stay far under Firestore's 1 MiB."""


def record_key(source: str, bundle_version: str, dish_input: Mapping[str, Any]) -> str:
    """A dish's ``key``: the SHA-256 hex of the UTF-8 JSON
    ``{"bundle_version": ..., "input": ..., "source": ...}`` written with
    sorted keys, no spaces and non-ASCII kept as is.

    The same dish from the same source under the same bundle is one key,
    which is how ``tools/prediction_stats.py`` joins labels to dishes.
    """
    text = json.dumps(
        {"bundle_version": bundle_version, "input": dish_input, "source": source},
        sort_keys=True,
        ensure_ascii=False,
        separators=(",", ":"),
    )
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def prediction_record(
    *,
    dish_input: Mapping[str, Any],
    logits: Mapping[str, Sequence[float]],
    decision: "Decision",
    bundle_version: str,
    source: str,
) -> dict[str, Any]:
    """One dish of a document, with exactly :data:`DISH_KEYS`. Pure.

    ``dish_input`` is the dish's #544 input JSON, ``logits`` its row of each
    head's raw logits, ``decision`` what #517 decided for it. It takes no
    install id and no request, so neither can reach a record.
    """
    return {
        "key": record_key(source, bundle_version, dish_input),
        "input": dict(dish_input),
        "output": {
            "logits": {head: [float(v) for v in row] for head, row in logits.items()},
            "decision": {
                "rule_code": decision.rule_code,
                "item_type": decision.item_type,
                "facts": list(decision.facts),
                "flags": list(decision.flags),
                "confidence": decision.confidence,
            },
        },
        "verdict": decision.colour,
        "unsure": decision.unsure,
    }


def prediction_documents(
    dishes: Sequence[Mapping[str, Any]],
    *,
    bundle_version: str,
    source: str,
    created_at: datetime,
    retention_days: int,
) -> list[dict[str, Any]]:
    """The documents of one analysis, each with exactly
    :data:`DOCUMENT_KEYS`: one, unless it has more than
    :data:`MAX_DISHES_PER_DOCUMENT` dishes. Pure. ``created_at`` is UTC;
    ``expires_at`` is ``retention_days`` later."""
    made = created_at.astimezone(UTC)
    return [
        {
            "bundle_version": bundle_version,
            "source": source,
            "created_at": made,
            "expires_at": made + timedelta(days=retention_days),
            "dishes": [
                dict(dish) for dish in dishes[start : start + MAX_DISHES_PER_DOCUMENT]
            ],
        }
        for start in range(0, len(dishes), MAX_DISHES_PER_DOCUMENT)
    ]


class PredictionWriter(Protocol):
    """Where documents go: the store's ``predictions`` repository."""

    async def add(self, document: Mapping[str, Any]) -> None:
        """Keep one document."""
        ...


class PredictionSink(Protocol):
    """What ``classify`` calls: :class:`PredictionLog` or the null one."""

    @property
    def enabled(self) -> bool:
        """Whether a document handed in may be written: build none if not."""
        ...

    @property
    def retention_days(self) -> int:
        """How many days a document is kept."""
        ...

    def record(self, document: Mapping[str, Any]) -> None:
        """Hand one document over to be written; returns at once, never
        raises."""
        ...

    async def settle(self) -> None:
        """Wait a bounded time for the writes under way; never raises."""
        ...

    async def aclose(self) -> None:
        """Settle, then drop the writes still waiting (app shutdown)."""
        ...


class NullPredictionLog:
    """The log when it is off: :meth:`record` does nothing."""

    @property
    def enabled(self) -> bool:
        """Always false: nothing is ever written."""
        return False

    @property
    def retention_days(self) -> int:
        """Nothing is kept."""
        return 0

    def record(self, document: Mapping[str, Any]) -> None:
        """Does nothing."""

    async def settle(self) -> None:
        """Does nothing."""

    async def aclose(self) -> None:
        """Does nothing."""


NULL_PREDICTION_LOG: Final = NullPredictionLog()
"""The shared null log."""


class PredictionLog:
    """Hands documents to a :class:`PredictionWriter` in the background.

    See the module docstring for why :meth:`record` never blocks or fails.
    Each document's outcome is counted in ``metrics`` (#553), which is
    marked ``configured``; without one the writer counts in a private one.
    """

    def __init__(
        self,
        writer: PredictionWriter,
        *,
        metrics: Metrics | None = None,
        retention_days: int = 90,
        timeout_seconds: float = 5.0,
        wait_seconds: float = 1.0,
        max_pending: int = MAX_PENDING,
    ) -> None:
        """Wrap ``writer``; nothing is written yet."""
        self._writer = writer
        self._retention_days = retention_days
        self._timeout = timeout_seconds
        self._wait = wait_seconds
        self._max_pending = max_pending
        self._tasks: set[asyncio.Task[None]] = set()
        self._closed = False
        self._metrics = Metrics() if metrics is None else metrics
        self._metrics.mark_log_configured()
        self.dropped = 0
        """Writes dropped because :data:`MAX_PENDING` were waiting."""

    @property
    def enabled(self) -> bool:
        """True until :meth:`aclose`."""
        return not self._closed

    @property
    def retention_days(self) -> int:
        """How many days a document is kept."""
        return self._retention_days

    @property
    def pending(self) -> int:
        """Writes handed over and not finished yet."""
        return len(self._tasks)

    def record(self, document: Mapping[str, Any]) -> None:
        """Start one write of ``document`` and return at once. Never raises."""
        try:
            if self._closed or not document.get("dishes"):
                return
            if len(self._tasks) >= self._max_pending:
                self.dropped += 1
                self._metrics.count_log_batch("dropped")
                logger.warning(
                    "prediction_log outcome=dropped pending=%d dropped=%d",
                    len(self._tasks),
                    self.dropped,
                )
                return
            task = asyncio.get_running_loop().create_task(self._write(document))
            self._tasks.add(task)
            task.add_done_callback(self._tasks.discard)
        except Exception as error:  # noqa: BLE001 - the request must never see it
            self._metrics.count_log_batch("failed")
            _failed(error)

    async def _write(self, document: Mapping[str, Any]) -> None:
        """One write, counted; never raises (a cancel at shutdown aside)."""
        dishes = len(document.get("dishes") or ())
        try:
            async with asyncio.timeout(self._timeout):
                await self._writer.add(document)
        except asyncio.CancelledError:
            raise
        except Exception as error:  # noqa: BLE001 - store down, timeout, too big
            self._metrics.count_log_batch("failed")
            _failed(error)
            return
        self._metrics.count_log_batch("written", records=dishes, at=datetime.now(UTC))
        logger.info("prediction_log outcome=written records=%d", dishes)

    async def settle(self) -> None:
        """Wait until the writes under way are done, or ``wait_seconds`` have
        passed; one that is not done goes on. Never raises."""
        if self._tasks and self._wait > 0:
            await asyncio.wait(set(self._tasks), timeout=self._wait)

    async def aclose(self) -> None:
        """Settle, then drop the writes still waiting (not counted: shutting
        down)."""
        if self._closed:
            return
        self._closed = True
        await self.settle()
        tasks = list(self._tasks)
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


def _failed(error: BaseException) -> None:
    logger.warning("prediction_log outcome=failed error=%s", type(error).__name__)


def prediction_log_for(
    settings: Settings,
    writer: PredictionWriter,
    metrics: Metrics | None = None,
) -> PredictionSink:
    """The app's log: a :class:`PredictionLog` over the store's
    ``predictions`` (``writer``) when ``PREDICTION_LOG_ENABLED`` is set and
    ``CLASSIFIER_ENGINE`` is ``keton``, else the null log. With the kill
    switch (``off``) Keton answers nothing, so nothing is logged.

    ``metrics`` (the app's counters, #553) is where the writer counts its
    documents and is marked ``configured``; the null log leaves it alone,
    so it reads ``configured: false``."""
    if not (settings.PREDICTION_LOG_ENABLED and settings.keton_selected):
        return NULL_PREDICTION_LOG
    return PredictionLog(
        writer,
        metrics=metrics,
        retention_days=PREDICTION_LOG_RETENTION_DAYS,
        timeout_seconds=PREDICTION_LOG_TIMEOUT_SECONDS,
        wait_seconds=PREDICTION_LOG_WAIT_SECONDS,
    )
