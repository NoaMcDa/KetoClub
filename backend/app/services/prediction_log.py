"""Keton's prediction log: every dish Keton decides, saved to MongoDB (#535).

So that Keton's accuracy on real menus can be measured against our own
labels (``tools/prediction_stats.py``), each dish of a fresh Keton answer
becomes one document of the ``predictions`` collection. A record
(:func:`prediction_record`) holds exactly :data:`RECORD_KEYS`: the dish as
Keton received it (the #544 input JSON), Keton's raw output (the five heads'
logits and the #517 decision), the final verdict, whether the green guard
made it unsure, the bundle version, the menu source and the time.

What a record never holds: an install id, an IP address, a header, a
request, a venue reference or anything else that names a user or a device
(CLAUDE.md, D24). :func:`prediction_record` takes none of them, so none can
reach it. Leaving the venue (``venue_ref.platform_id``) out is an open point
of #535; adding it means adding a key to :data:`RECORD_KEYS` and a parameter
here, and nothing else.

The log is off unless ``MONGODB_URI`` is set: the app then holds a
:class:`NullPredictionLog` and ``pymongo`` is never imported. ``pymongo`` is
imported only inside :func:`mongo_store_opener`'s ``open_store``, which runs
on the writer's own thread on the first write.

**Why the log can never slow down or fail a request.** :meth:`PredictionLog.
record` is a plain function that does no I/O: it hands the records to a
dedicated one-thread executor (its own, not the event loop's default one, so
a stuck database cannot take the threads DNS lookups and ``asyncio.to_thread``
callers need) and returns. Its whole body is inside ``try``, so it never
raises. The write itself (opening the client, the index, the upserts) runs
on that thread inside its own ``try``; any error is one log line,
``prediction_log outcome=failed error=<type name>``, and is dropped. Nothing
awaits the write. At most :data:`MAX_PENDING` writes wait at once; past that
a new write is dropped and counted (``outcome=dropped``), so a slow database
cannot fill memory. pymongo's own timeouts (``MONGODB_TIMEOUT_MS``) bound
each write, so a dead server frees the thread too.

A log line here never carries dish text, a dish id, the URI or an error's
message (which may name the host): only the outcome, counts and the error's
type name.
"""

import asyncio
import hashlib
import json
import logging
import threading
from collections.abc import Callable, Mapping, Sequence
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from typing import TYPE_CHECKING, Any, Final, Protocol

from app.config import Settings

if TYPE_CHECKING:
    from app.model.decision import Decision

logger = logging.getLogger("ketoclub.prediction_log")
"""Prints through the ``ketoclub`` parent's handler (``app.logs``, #467)."""

COLLECTION: Final = "predictions"
"""The collection, in ``MONGODB_DATABASE``, that holds the records."""

RECORD_KEYS: Final[tuple[str, ...]] = (
    "_id",
    "input",
    "output",
    "verdict",
    "unsure",
    "bundle_version",
    "source",
    "created_at",
)
"""Every key of a record, and no other. The stored document adds ``seen``."""

VERDICTS: Final[tuple[str, ...]] = ("orderAsIs", "modifiable", "nonKeto", "notADish")
"""A record's ``verdict``: Keton's colour after the green guard."""

MAX_PENDING: Final = 64
"""The most writes (one per menu) that may wait at once; more are dropped."""

INDEX_NAME: Final = "bundle_version_source"
"""The one index the writer creates, on ``(bundle_version, source)``."""

TTL_INDEX_NAME: Final = "created_at_ttl"
"""The TTL index on ``created_at``, made only when ``MONGODB_RETENTION_DAYS``
is positive."""

_SECONDS_PER_DAY: Final = 86400


def record_key(source: str, bundle_version: str, dish_input: Mapping[str, Any]) -> str:
    """A record's ``_id``: the SHA-256 hex of the UTF-8 JSON
    ``{"bundle_version": ..., "input": ..., "source": ...}`` written with
    sorted keys, no spaces and non-ASCII kept as is.

    The same dish from the same source under the same bundle is one key.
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
    created_at: datetime,
) -> dict[str, Any]:
    """One dish's record, with exactly :data:`RECORD_KEYS`. Pure.

    ``dish_input`` is the dish's #544 input JSON, ``logits`` its row of each
    head's raw logits, ``decision`` what #517 decided for it, ``created_at``
    a UTC time. It takes no install id and no request, so neither can reach
    a record.
    """
    return {
        "_id": record_key(source, bundle_version, dish_input),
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
        "bundle_version": bundle_version,
        "source": source,
        "created_at": created_at,
    }


Upsert = tuple[dict[str, Any], dict[str, Any]]
"""One upsert: its filter and its update document."""


def upsert_of(record: Mapping[str, Any]) -> Upsert:
    """The upsert that writes ``record``: its fields only on insert, and one
    more on its ``seen`` counter, so a repeated dish stays one document."""
    fields = {key: value for key, value in record.items() if key != "_id"}
    return {"_id": record["_id"]}, {"$setOnInsert": fields, "$inc": {"seen": 1}}


class PredictionStore(Protocol):
    """The part of a MongoDB collection the writer calls; tests fake it."""

    def upsert(self, operations: Sequence[Upsert]) -> None:
        """Apply each upsert (filter, update), unordered."""
        ...

    def create_index(
        self,
        keys: Sequence[tuple[str, int]],
        *,
        name: str,
        expire_after_seconds: int | None = None,
    ) -> None:
        """Create an index (a TTL index with ``expire_after_seconds``)."""
        ...

    def close(self) -> None:
        """Close the connection."""
        ...


class PredictionSink(Protocol):
    """What ``classify`` calls: :class:`PredictionLog` or the null one."""

    @property
    def enabled(self) -> bool:
        """Whether a record handed in may be written: build none if not."""
        ...

    def record(self, records: Sequence[Mapping[str, Any]]) -> None:
        """Hand records over to be written; returns at once, never raises."""
        ...

    async def aclose(self) -> None:
        """Drop waiting writes and close the connection (app shutdown)."""
        ...


class NullPredictionLog:
    """The log when ``MONGODB_URI`` is unset: :meth:`record` does nothing."""

    @property
    def enabled(self) -> bool:
        """Always false: nothing is ever written."""
        return False

    def record(self, records: Sequence[Mapping[str, Any]]) -> None:
        """Does nothing."""

    async def aclose(self) -> None:
        """Does nothing."""


NULL_PREDICTION_LOG: Final = NullPredictionLog()
"""The shared null log."""


class PredictionLog:
    """Writes records to a :class:`PredictionStore` on its own thread.

    ``open_store`` is called on that thread at the first write (and again
    after a failed open), so building a ``PredictionLog`` opens nothing.
    See the module docstring for why :meth:`record` never blocks or fails.
    """

    def __init__(
        self,
        open_store: Callable[[], PredictionStore],
        *,
        retention_days: int = 0,
        max_pending: int = MAX_PENDING,
        close_timeout_seconds: float = 5.0,
    ) -> None:
        """Wrap ``open_store``; nothing is opened yet."""
        self._open_store = open_store
        self._retention_days = retention_days
        self._max_pending = max_pending
        self._close_timeout = close_timeout_seconds
        self._executor = ThreadPoolExecutor(
            max_workers=1, thread_name_prefix="prediction-log"
        )
        # Touched on the writer's thread only.
        self._store: PredictionStore | None = None
        self._indexed = False
        # Touched on the event loop only.
        self._pending = 0
        self._closed = False
        self.dropped = 0
        """Writes dropped because :data:`MAX_PENDING` were waiting."""

    @property
    def enabled(self) -> bool:
        """True until :meth:`aclose`."""
        return not self._closed

    @property
    def pending(self) -> int:
        """Writes handed over and not finished yet."""
        return self._pending

    def record(self, records: Sequence[Mapping[str, Any]]) -> None:
        """Queue one write of ``records`` and return at once. Never raises."""
        try:
            if self._closed or not records:
                return
            if self._pending >= self._max_pending:
                self.dropped += 1
                logger.warning(
                    "prediction_log outcome=dropped pending=%d dropped=%d",
                    self._pending,
                    self.dropped,
                )
                return
            operations = [upsert_of(record) for record in records]
            future = asyncio.get_running_loop().run_in_executor(
                self._executor, self._write, operations
            )
            self._pending += 1
            future.add_done_callback(self._finished)
        except Exception as error:  # noqa: BLE001 - the request must never see it
            _failed(error)

    def _finished(self, future: "asyncio.Future[None]") -> None:
        self._pending -= 1
        if not future.cancelled():
            future.exception()  # _write never raises; this marks it retrieved

    def _write(self, operations: Sequence[Upsert]) -> None:
        """One write, on the writer's thread. Never raises."""
        try:
            store = self._opened()
            self._ensure_indexes(store)
            store.upsert(operations)
            logger.info("prediction_log outcome=written records=%d", len(operations))
        except Exception as error:  # noqa: BLE001 - server down, timeout, bad URI
            _failed(error)

    def _opened(self) -> PredictionStore:
        if self._store is None:
            self._store = self._open_store()
        return self._store

    def _ensure_indexes(self, store: PredictionStore) -> None:
        """The index on ``(bundle_version, source)`` (and the TTL index when
        records expire), tried once; a failure is logged and ignored."""
        if self._indexed:
            return
        self._indexed = True
        try:
            store.create_index([("bundle_version", 1), ("source", 1)], name=INDEX_NAME)
            if self._retention_days > 0:
                store.create_index(
                    [("created_at", 1)],
                    name=TTL_INDEX_NAME,
                    expire_after_seconds=self._retention_days * _SECONDS_PER_DAY,
                )
        except Exception as error:  # noqa: BLE001 - the records still go in
            logger.warning(
                "prediction_log outcome=index_failed error=%s", type(error).__name__
            )

    async def aclose(self) -> None:
        """Drop the writes still waiting and close the store, giving a stuck
        close at most ``close_timeout_seconds``.

        The close runs on a daemon thread of its own, not the loop's default
        executor, so a stuck one can delay neither the loop's shutdown nor
        the process's exit.
        """
        if self._closed:
            return
        self._closed = True
        self._executor.shutdown(wait=False, cancel_futures=True)
        store = self._store
        if store is None:
            return
        done = threading.Event()

        def close() -> None:
            try:
                store.close()
            except Exception as error:  # noqa: BLE001 - shutdown goes on
                _failed(error)
            finally:
                done.set()

        threading.Thread(target=close, name="prediction-log-close", daemon=True).start()
        loop = asyncio.get_running_loop()
        deadline = loop.time() + self._close_timeout
        while not done.is_set():
            if loop.time() >= deadline:
                _failed(TimeoutError())
                return
            await asyncio.sleep(0.01)


def _failed(error: BaseException) -> None:
    logger.warning("prediction_log outcome=failed error=%s", type(error).__name__)


class _MongoStore:
    """:class:`PredictionStore` over a pymongo collection."""

    def __init__(self, client: Any, collection: Any, update_one: Any) -> None:
        self._client = client
        self._collection = collection
        self._update_one = update_one

    def upsert(self, operations: Sequence[Upsert]) -> None:
        requests = [
            self._update_one(where, update, upsert=True) for where, update in operations
        ]
        self._collection.bulk_write(requests, ordered=False)

    def create_index(
        self,
        keys: Sequence[tuple[str, int]],
        *,
        name: str,
        expire_after_seconds: int | None = None,
    ) -> None:
        extra: dict[str, Any] = {}
        if expire_after_seconds is not None:
            extra["expireAfterSeconds"] = expire_after_seconds
        self._collection.create_index(list(keys), name=name, **extra)

    def close(self) -> None:
        self._client.close()


def mongo_store_opener(settings: Settings) -> Callable[[], PredictionStore]:
    """A function that opens the ``predictions`` collection of
    ``MONGODB_DATABASE`` at ``MONGODB_URI``, every timeout set to
    ``MONGODB_TIMEOUT_MS``. Calling this imports and opens nothing."""
    uri = settings.MONGODB_URI
    database = settings.MONGODB_DATABASE
    timeout = settings.MONGODB_TIMEOUT_MS

    def open_store() -> PredictionStore:
        from pymongo import MongoClient, UpdateOne

        client: Any = MongoClient(
            uri,
            serverSelectionTimeoutMS=timeout,
            connectTimeoutMS=timeout,
            socketTimeoutMS=timeout,
            timeoutMS=timeout,
            appname="ketoclub-prediction-log",
        )
        return _MongoStore(client, client[database][COLLECTION], UpdateOne)

    return open_store


def prediction_log_for(settings: Settings) -> PredictionSink:
    """The app's log: a :class:`PredictionLog` over MongoDB when
    ``MONGODB_URI`` is set and ``CLASSIFIER_ENGINE`` is ``keton``, else the
    null log. With the kill switch (``off``) Keton answers nothing, so
    nothing is logged and no client is ever built."""
    if not (settings.prediction_log_configured and settings.keton_selected):
        return NULL_PREDICTION_LOG
    return PredictionLog(
        mongo_store_opener(settings), retention_days=settings.MONGODB_RETENTION_DAYS
    )
