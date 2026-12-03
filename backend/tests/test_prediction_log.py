"""Tests for Keton's prediction log (#535): the record, the writer, its
wiring into ``classify`` and the app, and its counters (#553).

No MongoDB server is used or reachable: the writer runs over
:class:`FakeStore`, a hand-written stand-in that applies the writer's upserts
the way MongoDB does, and the pymongo adapter over a fake ``pymongo`` module.
"""

import asyncio
import hashlib
import inspect
import json
import logging
import os
import subprocess
import sys
import threading
import time
import types
from collections.abc import Callable, Iterator, Sequence
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any, cast

import httpx
import pytest
import respx
from pydantic import ValidationError

from app.config import Settings
from app.db import build_engine
from app.keto.models import AnalysisOptionsSnapshot, Menu, to_json
from app.model.decision import HEADS, Decision, decide
from app.model.runtime_state import ModelReady
from app.models import Base
from app.services import classify, gemini, prediction_log
from app.services.classify import Classified, ClassifyContext
from app.services.metrics import Metrics
from app.services.prediction_log import (
    INDEX_NAME,
    NULL_PREDICTION_LOG,
    RECORD_KEYS,
    TTL_INDEX_NAME,
    VERDICTS,
    NullPredictionLog,
    PredictionLog,
    PredictionSink,
    Upsert,
    mongo_store_opener,
    prediction_log_for,
    prediction_record,
    record_key,
)
from app.services.rate_limit import RateLimiter
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    INSTALL_ID,
    client,
    golden,
    keton_settings,
)
from tests.test_classify_keton import FakeRuntime, GeminiRecorder

_NOW = datetime(2026, 12, 1, 12, 0, 0, tzinfo=UTC)
_OPTIONS = AnalysisOptionsSnapshot(net_carb_limit_grams=6, dietary_constraints=[])
_URI = "mongodb://keton-user:s3cret-password@mongo.example.invalid:27017/?tls=true"
_CONTEXT_INSTALL_ID = "0123456789abcdef0123456789abcdef"


# --- the stand-in store -----------------------------------------------------


class FakeStore:
    """A ``PredictionStore`` in memory, applying ``$setOnInsert`` and
    ``$inc`` upserts as MongoDB does. ``block`` holds every write until it is
    set; ``fail`` and ``index_error`` make writes or index creation raise."""

    def __init__(
        self,
        *,
        fail: Exception | None = None,
        index_error: Exception | None = None,
        block: threading.Event | None = None,
    ) -> None:
        self.docs: dict[str, dict[str, Any]] = {}
        self.indexes: list[tuple[list[tuple[str, int]], str, int | None]] = []
        self.writes = 0
        self.closed = False
        self.threads: set[str] = set()
        self.fail = fail
        self.index_error = index_error
        self.block = block
        self.entered = threading.Event()

    def upsert(self, operations: Sequence[Upsert]) -> None:
        self.threads.add(threading.current_thread().name)
        self.entered.set()
        if self.block is not None:
            self.block.wait(timeout=30)
        if self.fail is not None:
            raise self.fail
        for where, update in operations:
            assert set(where) == {"_id"}
            assert set(update) == {"$setOnInsert", "$inc"}
            doc = self.docs.get(where["_id"])
            if doc is None:
                doc = {"_id": where["_id"], **update["$setOnInsert"]}
                self.docs[where["_id"]] = doc
            for key, step in update["$inc"].items():
                doc[key] = doc.get(key, 0) + step
        self.writes += 1

    def create_index(
        self,
        keys: Sequence[tuple[str, int]],
        *,
        name: str,
        expire_after_seconds: int | None = None,
    ) -> None:
        if self.index_error is not None:
            raise self.index_error
        self.indexes.append((list(keys), name, expire_after_seconds))

    def close(self) -> None:
        self.closed = True


def _opener(store: FakeStore) -> Callable[[], FakeStore]:
    return lambda: store


def _log(store: FakeStore, **kwargs: Any) -> PredictionLog:
    return PredictionLog(_opener(store), **kwargs)


async def _settled(log: PredictionLog) -> None:
    """Wait (on the loop) until every write handed to ``log`` finished."""
    for _ in range(500):
        if log.pending == 0:
            return
        await asyncio.sleep(0.01)
    raise AssertionError("writes still pending")


# --- classify over a fake runtime -------------------------------------------


@pytest.fixture
def gemini_calls(monkeypatch: pytest.MonkeyPatch) -> GeminiRecorder:
    recorder = GeminiRecorder()
    monkeypatch.setattr(gemini, "complete", recorder)
    return recorder


def _settings(**overrides: object) -> Settings:
    fields: dict[str, object] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "CLASSIFIER_ENGINE": "keton",
        "KETON_SOURCES": "wolt,scan",
    }
    fields.update(overrides)
    return Settings(**fields)  # type: ignore[arg-type]


def _context(
    sink: PredictionSink,
    *,
    runtime: FakeRuntime | None = None,
    settings: Settings | None = None,
    keton_limiter: RateLimiter | None = None,
    metrics: Metrics | None = None,
) -> ClassifyContext:
    engine = build_engine(Settings(DATABASE_URL="sqlite:///:memory:"))
    Base.metadata.create_all(engine)
    roomy = RateLimiter(per_minute=100, per_day=1000)
    return ClassifyContext(
        settings=settings or _settings(),
        engine=engine,
        http_client=cast(httpx.AsyncClient, None),
        limiter=roomy,
        install_id=_CONTEXT_INSTALL_ID,
        keton=ModelReady(cast(Any, runtime or FakeRuntime())),
        keton_limiter=roomy if keton_limiter is None else keton_limiter,
        keton_slots=asyncio.Semaphore(1),
        prediction_log=sink,
        metrics=Metrics() if metrics is None else metrics,
    )


def _menu(
    source: str = "wolt",
    dishes: Sequence[tuple[str, str]] = (
        ("d1", "Steak with fries"),
        ("d2", "Pasta carbonara"),
    ),
    heading: str = "Mains",
) -> Menu:
    return Menu.model_validate(
        {
            "venueRef": {"source": source, "platformId": "venue-1"},
            "currency": "ILS",
            "fetchedAt": "2026-12-01T12:00:00.000Z",
            "categories": [
                {
                    "id": "c0",
                    "name": heading,
                    "dishes": [
                        {"id": i, "name": n, "price": 50, "options": []}
                        for i, n in dishes
                    ],
                }
            ],
        }
    )


def _classify(
    context: ClassifyContext,
    *menus: Menu,
    options: AnalysisOptionsSnapshot = _OPTIONS,
    when_rate_limited: classify.WhenRateLimited = "refuse",
) -> list[Classified]:
    """Classify each menu in turn on one loop, then wait for the log."""

    async def run() -> list[Classified]:
        results = []
        for menu in menus:
            result = await classify.classify(
                menu,
                options,
                context,
                when_rate_limited=when_rate_limited,
                now=_NOW,
            )
            assert result is not None
            results.append(result)
        if isinstance(context.prediction_log, PredictionLog):
            await _settled(context.prediction_log)
        return results

    return asyncio.run(run())


def _decision(colour: str = "modifiable", rule: str = "Y1") -> Decision:
    runtime = FakeRuntime()
    text = {"nonKeto": "pasta", "notADish": "napkin"}.get(colour, "steak")
    logits = runtime.infer([text])
    return decide(logits, runtime.card_settings)[0]


_INPUT = {"category": "Mains", "name": "Steak", "description": "", "options": []}


# --- the record -------------------------------------------------------------


def test_a_record_has_exactly_the_keys_of_the_issue() -> None:
    decision = _decision()
    record = prediction_record(
        dish_input=_INPUT,
        logits={head: [0.5, -1.0] for head in HEADS},
        decision=decision,
        bundle_version="0.4",
        source="wolt",
        created_at=_NOW,
    )

    assert set(record) == set(RECORD_KEYS)
    assert len(RECORD_KEYS) == 8
    assert record["input"] == _INPUT
    assert record["verdict"] == "modifiable"
    assert record["unsure"] is False
    assert record["bundle_version"] == "0.4"
    assert record["source"] == "wolt"
    assert record["created_at"] == _NOW
    assert record["output"]["logits"]["colour"] == [0.5, -1.0]
    assert record["output"]["decision"] == {
        "rule_code": "Y1",
        "item_type": decision.item_type,
        "facts": [],
        "flags": [],
        "confidence": decision.confidence,
    }
    assert record["_id"] == record_key("wolt", "0.4", _INPUT)
    json.dumps({k: v for k, v in record.items() if k != "created_at"})


def test_the_key_is_sha256_of_source_version_and_sorted_input() -> None:
    reordered = dict(reversed(list(_INPUT.items())))
    expected = hashlib.sha256(
        json.dumps(
            {"bundle_version": "0.4", "input": _INPUT, "source": "wolt"},
            sort_keys=True,
            ensure_ascii=False,
            separators=(",", ":"),
        ).encode("utf-8")
    ).hexdigest()

    assert record_key("wolt", "0.4", _INPUT) == expected
    assert record_key("wolt", "0.4", reordered) == expected
    assert record_key("tenbis", "0.4", _INPUT) != expected
    assert record_key("wolt", "0.5", _INPUT) != expected


def test_prediction_record_takes_no_install_id_or_request() -> None:
    names = set(inspect.signature(prediction_record).parameters)
    assert names == {
        "dish_input",
        "logits",
        "decision",
        "bundle_version",
        "source",
        "created_at",
    }


# --- classify hands each decided dish to the log ----------------------------


def test_every_dish_keton_decided_is_one_record(gemini_calls: GeminiRecorder) -> None:
    store = FakeStore()
    menu = _menu(dishes=(("d1", "Steak"), ("d2", "Pasta"), ("d3", "Napkin")))

    [result] = _classify(_context(_log(store)), menu)

    assert result.cache == "miss"
    docs = list(store.docs.values())
    assert len(docs) == 3
    for doc in docs:
        assert set(doc) == {*RECORD_KEYS, "seen"}
        assert doc["seen"] == 1
        assert doc["verdict"] in VERDICTS
        assert doc["source"] == "wolt"
        assert doc["bundle_version"] == "0.4"
        assert set(doc["output"]["logits"]) == set(HEADS)
    names = {doc["input"]["name"]: doc["verdict"] for doc in docs}
    assert names == {"Steak": "modifiable", "Pasta": "nonKeto", "Napkin": "notADish"}
    assert store.indexes == [([("bundle_version", 1), ("source", 1)], INDEX_NAME, None)]
    assert all(name.startswith("prediction-log") for name in store.threads)


def test_the_same_dish_twice_is_one_record_seen_twice(
    gemini_calls: GeminiRecorder,
) -> None:
    store = FakeStore()
    menu = _menu(dishes=(("d1", "Steak"),))
    # The same dish under another id: another cache key, the same input.
    again = _menu(dishes=(("d2", "Steak"),))
    context = _context(_log(store))

    _classify(context, menu)
    # Other options no longer miss the cache (#552); another menu does, so
    # Keton decides the dish again.
    _classify(context, again)

    assert len(store.docs) == 1
    [doc] = store.docs.values()
    assert doc["seen"] == 2
    assert len(store.indexes) == 1  # made once


def test_a_dish_that_never_reached_keton_is_not_logged(
    gemini_calls: GeminiRecorder,
) -> None:
    store = FakeStore()
    valid = _menu(dishes=(("d1", "Steak"),))
    invalid = Menu.model_validate(
        {
            **to_json(valid),
            "categories": [
                *to_json(valid)["categories"],
                {
                    "id": "c9",
                    "name": " ",
                    "dishes": [
                        {"id": "d9", "name": "Bread", "price": 5, "options": []}
                    ],
                },
            ],
        }
    )

    [result] = _classify(_context(_log(store)), invalid)

    assert [d.dish_id for d in result.analysis.dishes] == ["d1", "d9"]
    assert [doc["input"]["name"] for doc in store.docs.values()] == ["Steak"]


def test_a_cache_hit_logs_nothing(gemini_calls: GeminiRecorder) -> None:
    store = FakeStore()
    context = _context(_log(store))

    first, second = _classify(context, _menu(), _menu())

    assert (first.cache, second.cache) == ("miss", "hit")
    assert store.writes == 1
    assert {doc["seen"] for doc in store.docs.values()} == {1}


@pytest.mark.parametrize(
    "case", ["unlisted source", "bucket empty", "inference failed"]
)
def test_a_rules_answer_logs_nothing(case: str, gemini_calls: GeminiRecorder) -> None:
    store = FakeStore()
    log = _log(store)
    menu = _menu("tenbis") if case == "unlisted source" else _menu()
    runtime = FakeRuntime(
        error=RuntimeError("boom") if case == "inference failed" else None
    )
    empty = RateLimiter(per_minute=0, per_day=0)
    context = _context(
        log,
        runtime=runtime,
        keton_limiter=empty if case == "bucket empty" else None,
    )

    [result] = _classify(context, menu, when_rate_limited="rules")

    assert result.analysis.engine.kind == "rules"
    assert store.writes == 0 and store.docs == {}


def test_the_kill_switch_logs_nothing(gemini_calls: GeminiRecorder) -> None:
    store = FakeStore()
    runtime = FakeRuntime()
    off = _settings(CLASSIFIER_ENGINE="off", GEMINI_API_KEY="test-key")
    context = _context(_log(store), runtime=runtime, settings=off)

    [result] = _classify(context, _menu())

    assert runtime.calls == []
    assert gemini_calls.calls == 1  # today's path: Gemini (failing), then rules
    assert result.analysis.engine.kind == "rules"
    assert store.writes == 0
    # And the app never builds a writer with the switch off.
    off = _settings(CLASSIFIER_ENGINE="off", MONGODB_URI=_URI)
    assert prediction_log_for(off) is NULL_PREDICTION_LOG


def test_a_pasted_menu_is_logged_by_default(gemini_calls: GeminiRecorder) -> None:
    store = FakeStore()

    _classify(_context(_log(store)), _menu("scan"))

    assert {doc["source"] for doc in store.docs.values()} == {"scan"}


def test_a_skipped_source_is_not_logged(gemini_calls: GeminiRecorder) -> None:
    store = FakeStore()
    settings = _settings(PREDICTION_LOG_SKIP_SOURCES="scan")

    results = _classify(
        _context(_log(store), settings=settings),
        _menu("scan"),
        _menu("wolt", dishes=(("d5", "Fish"),)),
    )

    assert all(r.analysis.engine.kind == "model" for r in results)
    assert {doc["source"] for doc in store.docs.values()} == {"wolt"}


def test_an_unknown_skipped_source_fails_at_startup() -> None:
    with pytest.raises(ValidationError, match="PREDICTION_LOG_SKIP_SOURCES"):
        Settings(PREDICTION_LOG_SKIP_SOURCES="scan,paste")
    assert Settings(PREDICTION_LOG_SKIP_SOURCES=" scan ").prediction_log_skip_sources
    assert Settings().prediction_log_skip_sources == frozenset()


def test_the_null_log_builds_no_record(
    gemini_calls: GeminiRecorder, monkeypatch: pytest.MonkeyPatch
) -> None:
    def refuse(**kwargs: Any) -> dict[str, Any]:
        raise AssertionError("a record was built with the log off")

    monkeypatch.setattr("app.services.keton_classify.prediction_record", refuse)

    [result] = _classify(_context(NullPredictionLog()), _menu())

    assert result.analysis.engine.kind == "model"


def test_a_record_that_cannot_be_built_leaves_the_answer_alone(
    gemini_calls: GeminiRecorder,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    def broken(**kwargs: Any) -> dict[str, Any]:
        raise KeyError("Steak")

    plain = _classify(_context(NULL_PREDICTION_LOG), _menu())
    monkeypatch.setattr("app.services.keton_classify.prediction_record", broken)
    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        logged = _classify(_context(_log(FakeStore())), _menu())

    assert logged == plain
    assert _lines(caplog) == ["prediction_log outcome=failed error=KeyError"]


# --- failure and slowness ---------------------------------------------------


def _lines(caplog: pytest.LogCaptureFixture) -> list[str]:
    return [
        r.getMessage() for r in caplog.records if r.name == "ketoclub.prediction_log"
    ]


def test_a_failing_store_changes_no_answer_and_logs_one_line(
    gemini_calls: GeminiRecorder, caplog: pytest.LogCaptureFixture
) -> None:
    plain = _classify(_context(NULL_PREDICTION_LOG), _menu())
    failing = FakeStore(fail=ConnectionError(f"cannot reach {_URI}"))

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        logged = _classify(_context(_log(failing)), _menu())

    assert logged == plain
    assert _lines(caplog) == ["prediction_log outcome=failed error=ConnectionError"]
    assert "s3cret" not in caplog.text and "mongo.example" not in caplog.text


def test_a_failed_open_is_logged_and_tried_again(
    caplog: pytest.LogCaptureFixture,
) -> None:
    store = FakeStore()
    attempts: list[int] = []

    def flaky() -> FakeStore:
        attempts.append(1)
        if len(attempts) == 1:
            raise ValueError(f"bad uri {_URI}")
        return store

    log = PredictionLog(flaky)

    async def run() -> None:
        log.record([_record("a")])
        await _settled(log)
        log.record([_record("b")])
        await _settled(log)

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        asyncio.run(run())

    assert len(attempts) == 2
    assert list(store.docs) == ["b"]
    assert _lines(caplog) == [
        "prediction_log outcome=failed error=ValueError",
        "prediction_log outcome=written records=1",
    ]
    assert "s3cret" not in caplog.text


def test_an_index_failure_is_logged_and_the_records_still_go_in(
    caplog: pytest.LogCaptureFixture,
) -> None:
    store = FakeStore(index_error=PermissionError("not allowed"))
    log = _log(store)

    async def run() -> None:
        log.record([_record("a")])
        await _settled(log)
        log.record([_record("b")])
        await _settled(log)

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        asyncio.run(run())

    assert sorted(store.docs) == ["a", "b"]
    assert (
        _lines(caplog).count(
            "prediction_log outcome=index_failed error=PermissionError"
        )
        == 1
    )


def test_a_retention_adds_a_ttl_index() -> None:
    store = FakeStore()
    log = _log(store, retention_days=30)

    async def run() -> None:
        log.record([_record("a")])
        await _settled(log)

    asyncio.run(run())

    assert store.indexes == [
        ([("bundle_version", 1), ("source", 1)], INDEX_NAME, None),
        ([("created_at", 1)], TTL_INDEX_NAME, 30 * 86400),
    ]


def test_a_hanging_store_does_not_delay_the_answer(
    gemini_calls: GeminiRecorder,
) -> None:
    gate = threading.Event()
    hanging = FakeStore(block=gate)
    log = _log(hanging)
    context = _context(log)
    try:

        async def run() -> tuple[float, Classified | None]:
            started = time.perf_counter()
            result = await classify.classify(
                _menu(), _OPTIONS, context, when_rate_limited="refuse", now=_NOW
            )
            return time.perf_counter() - started, result

        elapsed, result = asyncio.run(run())

        assert result is not None and result.analysis.engine.kind == "model"
        assert hanging.entered.wait(5)  # the write did start, and is stuck
        assert not gate.is_set()
        assert elapsed < 2.0
        assert hanging.writes == 0
    finally:
        gate.set()


def test_writes_past_the_cap_are_dropped_and_counted(
    caplog: pytest.LogCaptureFixture,
) -> None:
    gate = threading.Event()
    hanging = FakeStore(block=gate)
    log = _log(hanging, max_pending=2)

    async def run() -> list[float]:
        timings = []
        for key in "abcd":
            started = time.perf_counter()
            log.record([_record(key)])
            timings.append(time.perf_counter() - started)
        assert log.pending == 2
        gate.set()
        await _settled(log)
        return timings

    try:
        with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
            timings = asyncio.run(run())
    finally:
        gate.set()

    assert max(timings) < 0.5
    assert log.dropped == 2
    assert sorted(hanging.docs) == ["a", "b"]
    assert "prediction_log outcome=dropped pending=2 dropped=2" in _lines(caplog)


def test_record_never_raises_even_outside_a_loop(
    caplog: pytest.LogCaptureFixture,
) -> None:
    log = _log(FakeStore())

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        log.record([_record("a")])  # no running loop: RuntimeError inside

    assert _lines(caplog) == ["prediction_log outcome=failed error=RuntimeError"]


def test_close_drops_new_records_and_closes_the_store() -> None:
    store = FakeStore()
    log = _log(store)

    async def run() -> None:
        log.record([_record("a")])
        await _settled(log)
        await log.aclose()
        await log.aclose()  # twice is harmless
        log.record([_record("b")])

    asyncio.run(run())

    assert store.closed is True
    assert list(store.docs) == ["a"]
    assert log.enabled is False


def test_a_stuck_close_gives_up(caplog: pytest.LogCaptureFixture) -> None:
    gate = threading.Event()

    class StuckClose(FakeStore):
        def close(self) -> None:
            gate.wait(timeout=30)

    store = StuckClose()
    log = PredictionLog(lambda: store, close_timeout_seconds=0.05)

    async def run() -> None:
        log.record([_record("a")])
        await _settled(log)
        await log.aclose()

    try:
        with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
            asyncio.run(run())
    finally:
        gate.set()

    assert "prediction_log outcome=failed error=TimeoutError" in _lines(caplog)


def test_a_close_that_raises_is_logged(caplog: pytest.LogCaptureFixture) -> None:
    class BadClose(FakeStore):
        def close(self) -> None:
            raise OSError("socket gone")

    log = PredictionLog(BadClose)

    async def run() -> None:
        log.record([_record("a")])
        await _settled(log)
        await log.aclose()

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        asyncio.run(run())

    assert "prediction_log outcome=failed error=OSError" in _lines(caplog)


def test_a_close_before_any_write_opens_nothing() -> None:
    opened: list[int] = []
    log = PredictionLog(lambda: opened.append(1) or FakeStore())  # type: ignore[func-returns-value]

    asyncio.run(log.aclose())

    assert opened == []


def test_the_null_log_does_nothing() -> None:
    null = NullPredictionLog()
    null.record([_record("a")])
    asyncio.run(null.aclose())
    assert null.enabled is False


def _record(key: str) -> dict[str, Any]:
    return {"_id": key, "verdict": "orderAsIs"}


# --- the counters (#553) ----------------------------------------------------


def _block(metrics: Metrics) -> dict[str, Any]:
    block: dict[str, Any] = metrics.snapshot()["prediction_log"]
    return block


def _written(log: PredictionLog, *batches: Sequence[dict[str, Any]]) -> None:
    """Hand each batch to ``log`` in turn on one loop, each write settled
    before the next."""

    async def run() -> None:
        for batch in batches:
            log.record(batch)
            await _settled(log)

    asyncio.run(run())


def test_a_write_counts_its_records_its_batch_and_its_time() -> None:
    metrics = Metrics()
    log = _log(FakeStore(), metrics=metrics)
    before = datetime.now(UTC)

    _written(log, [_record("a"), _record("b")], [_record("c")])

    block = _block(metrics)
    assert block["configured"] is True
    assert (block["written_batches"], block["written_records"]) == (2, 3)
    assert block["failed_batches"] == block["dropped_batches"] == 0
    last = datetime.fromisoformat(block["last_written_at"])
    assert last.utcoffset() == timedelta(0)
    assert before <= last <= datetime.now(UTC)


def test_a_raising_store_counts_a_failed_batch() -> None:
    metrics = Metrics()
    failing = FakeStore(fail=ConnectionError(f"cannot reach {_URI}"))

    _written(_log(failing, metrics=metrics), [_record("a"), _record("b")])

    block = _block(metrics)
    assert block["failed_batches"] == 1
    assert (block["written_batches"], block["written_records"]) == (0, 0)
    assert block["last_written_at"] is None
    assert "s3cret" not in json.dumps(block)


def test_a_failed_open_counts_failed_then_the_retry_counts_written() -> None:
    metrics = Metrics()
    store = FakeStore()
    opens: list[int] = []

    def flaky() -> FakeStore:
        opens.append(1)
        if len(opens) == 1:
            raise ValueError(f"bad uri {_URI}")
        return store

    _written(PredictionLog(flaky, metrics=metrics), [_record("a")], [_record("b")])

    block = _block(metrics)
    assert (block["failed_batches"], block["written_batches"]) == (1, 1)
    assert block["written_records"] == 1


def test_a_full_queue_counts_dropped_batches() -> None:
    gate = threading.Event()
    metrics = Metrics()
    log = _log(FakeStore(block=gate), metrics=metrics, max_pending=1)

    async def run() -> None:
        for key in "abc":
            log.record([_record(key)])
        gate.set()
        await _settled(log)

    try:
        asyncio.run(run())
    finally:
        gate.set()

    block = _block(metrics)
    assert block["dropped_batches"] == 2 == log.dropped
    assert (block["written_batches"], block["written_records"]) == (1, 1)


@pytest.mark.parametrize("write_fails", [False, True])
def test_an_index_failure_is_counted_once(write_fails: bool) -> None:
    metrics = Metrics()
    store = FakeStore(
        index_error=PermissionError("not allowed"),
        fail=ConnectionError("down") if write_fails else None,
    )

    _written(_log(store, metrics=metrics), [_record("a")], [_record("b")])

    block = _block(metrics)
    assert block["index_failed"] == 1
    outcome = "failed_batches" if write_fails else "written_batches"
    assert block[outcome] == 2


class _ThreadNoting(Metrics):
    """``Metrics`` that notes the thread of every count the writer makes."""

    def __init__(self) -> None:
        super().__init__()
        self.threads: list[int] = []

    def count_log_batch(
        self, outcome: str, *, records: int = 0, at: datetime | None = None
    ) -> None:
        self.threads.append(threading.get_ident())
        super().count_log_batch(outcome, records=records, at=at)

    def count_log_index_failed(self) -> None:
        self.threads.append(threading.get_ident())
        super().count_log_index_failed()


def test_every_count_is_made_on_the_event_loop() -> None:
    metrics = _ThreadNoting()
    gate = threading.Event()
    store = FakeStore(index_error=PermissionError("no"), block=gate)
    log = _log(store, metrics=metrics, max_pending=1)

    async def run() -> int:
        log.record([_record("a")])  # written, after an index failure
        log.record([_record("b")])  # dropped: one is waiting
        gate.set()
        await _settled(log)
        store.fail = ConnectionError("down")
        log.record([_record("c")])  # failed
        await _settled(log)
        return threading.get_ident()

    try:
        loop_thread = asyncio.run(run())
    finally:
        gate.set()

    assert len(metrics.threads) == 4
    assert set(metrics.threads) == {loop_thread}
    block = _block(metrics)
    counted = ("written_batches", "dropped_batches", "failed_batches", "index_failed")
    assert [block[name] for name in counted] == [1, 1, 1, 1]


def test_a_write_cancelled_at_shutdown_is_not_counted() -> None:
    gate = threading.Event()
    metrics = Metrics()
    store = FakeStore(block=gate)
    log = _log(store, metrics=metrics)

    async def run() -> None:
        log.record([_record("a")])  # starts, and hangs
        log.record([_record("b")])  # waits behind it
        assert store.entered.wait(5)
        await log.aclose()  # cancels "b"; "a" cannot be interrupted
        gate.set()
        await _settled(log)

    try:
        asyncio.run(run())
    finally:
        gate.set()

    block = _block(metrics)
    assert list(store.docs) == ["a"]
    assert (block["written_batches"], block["written_records"]) == (1, 1)
    assert block["failed_batches"] == block["dropped_batches"] == 0


def test_a_batch_that_cannot_be_queued_counts_as_failed() -> None:
    metrics = Metrics()
    log = _log(FakeStore(), metrics=metrics)

    log.record([_record("a")])  # no running loop: RuntimeError inside

    assert _block(metrics)["failed_batches"] == 1


def test_a_skipped_source_counts_a_skipped_batch(
    gemini_calls: GeminiRecorder,
) -> None:
    metrics = Metrics()
    settings = _settings(PREDICTION_LOG_SKIP_SOURCES="scan")
    context = _context(
        _log(FakeStore(), metrics=metrics), settings=settings, metrics=metrics
    )

    _classify(context, _menu("scan"), _menu("wolt", dishes=(("d5", "Fish"),)))

    block = _block(metrics)
    assert block["skipped_source_batches"] == 1
    assert (block["written_batches"], block["written_records"]) == (1, 1)


def test_a_record_that_cannot_be_built_counts_a_failed_batch(
    gemini_calls: GeminiRecorder, monkeypatch: pytest.MonkeyPatch
) -> None:
    def broken(**kwargs: Any) -> dict[str, Any]:
        raise KeyError("Steak")

    monkeypatch.setattr("app.services.keton_classify.prediction_record", broken)
    metrics = Metrics()
    store = FakeStore()

    _classify(_context(_log(store, metrics=metrics), metrics=metrics), _menu())

    block = _block(metrics)
    assert block["failed_batches"] == 1
    assert block["written_batches"] == 0 and store.writes == 0


def test_with_the_log_off_nothing_is_counted(gemini_calls: GeminiRecorder) -> None:
    metrics = Metrics()
    settings = _settings(PREDICTION_LOG_SKIP_SOURCES="scan")
    context = _context(NULL_PREDICTION_LOG, settings=settings, metrics=metrics)

    _classify(context, _menu("scan"), _menu())

    assert _block(metrics) == Metrics().snapshot()["prediction_log"]
    assert _block(metrics)["configured"] is False


def test_only_a_real_log_marks_the_counters_configured() -> None:
    for settings in (
        _settings(),  # no URI
        _settings(MONGODB_URI=_URI, CLASSIFIER_ENGINE="off"),  # the kill switch
    ):
        metrics = Metrics()
        assert prediction_log_for(settings, metrics) is NULL_PREDICTION_LOG
        assert _block(metrics)["configured"] is False
    metrics = Metrics()
    on = prediction_log_for(_settings(MONGODB_URI=_URI), metrics)
    assert isinstance(on, PredictionLog)
    assert _block(metrics)["configured"] is True
    assert "s3cret" not in json.dumps(metrics.snapshot())
    asyncio.run(on.aclose())


# --- the pymongo adapter, over a fake pymongo module ------------------------


class _FakeCollection:
    def __init__(self) -> None:
        self.bulk: list[tuple[list[Any], bool]] = []
        self.indexes: list[tuple[list[tuple[str, int]], dict[str, Any]]] = []

    def bulk_write(self, requests: list[Any], ordered: bool) -> None:
        self.bulk.append((requests, ordered))

    def create_index(self, keys: list[tuple[str, int]], **kwargs: Any) -> None:
        self.indexes.append((keys, kwargs))


class _FakeClient:
    made: list["_FakeClient"] = []

    def __init__(self, uri: str, **kwargs: Any) -> None:
        self.uri = uri
        self.kwargs = kwargs
        self.closed = False
        self.collection = _FakeCollection()
        self.names: list[tuple[str, str]] = []
        _FakeClient.made.append(self)

    def __getitem__(self, database: str) -> Any:
        client = self

        class _Database:
            def __getitem__(self, name: str) -> _FakeCollection:
                client.names.append((database, name))
                return client.collection

        return _Database()

    def close(self) -> None:
        self.closed = True


def _update_one(where: Any, update: Any, upsert: bool = False) -> tuple[Any, ...]:
    return ("UpdateOne", where, update, upsert)


@pytest.fixture
def fake_pymongo(monkeypatch: pytest.MonkeyPatch) -> types.ModuleType:
    module = types.ModuleType("pymongo")
    module.MongoClient = _FakeClient  # type: ignore[attr-defined]
    module.UpdateOne = _update_one  # type: ignore[attr-defined]
    _FakeClient.made = []
    monkeypatch.setitem(sys.modules, "pymongo", module)
    return module


def test_the_opener_opens_nothing_until_called(fake_pymongo: types.ModuleType) -> None:
    mongo_store_opener(_settings(MONGODB_URI=_URI))
    assert _FakeClient.made == []


def test_the_opener_sets_every_timeout_and_names_the_collection(
    fake_pymongo: types.ModuleType,
) -> None:
    settings = _settings(
        MONGODB_URI=_URI, MONGODB_DATABASE="keton_eval", MONGODB_TIMEOUT_MS=1500
    )
    store = mongo_store_opener(settings)()
    [made] = _FakeClient.made

    store.upsert([({"_id": "a"}, {"$inc": {"seen": 1}})])
    store.create_index([("bundle_version", 1), ("source", 1)], name=INDEX_NAME)
    store.create_index([("created_at", 1)], name=TTL_INDEX_NAME, expire_after_seconds=9)
    store.close()

    assert made.uri == _URI
    assert made.kwargs == {
        "serverSelectionTimeoutMS": 1500,
        "connectTimeoutMS": 1500,
        "socketTimeoutMS": 1500,
        "timeoutMS": 1500,
        "appname": "ketoclub-prediction-log",
    }
    assert made.names == [("keton_eval", "predictions")]
    assert made.collection.bulk == [
        ([("UpdateOne", {"_id": "a"}, {"$inc": {"seen": 1}}, True)], False)
    ]
    assert made.collection.indexes == [
        ([("bundle_version", 1), ("source", 1)], {"name": INDEX_NAME}),
        ([("created_at", 1)], {"name": TTL_INDEX_NAME, "expireAfterSeconds": 9}),
    ]
    assert made.closed is True


def test_the_app_log_is_null_unless_the_uri_is_set() -> None:
    assert prediction_log_for(_settings()) is NULL_PREDICTION_LOG
    assert Settings().prediction_log_configured is False
    on = prediction_log_for(_settings(MONGODB_URI=_URI))
    assert isinstance(on, PredictionLog)
    asyncio.run(on.aclose())


# --- the route --------------------------------------------------------------


def _wolt_menu() -> dict[str, Any]:
    entry: dict[str, Any] = next(
        e for e in golden("parser.json")["text"] if e["name"] == "llm_skipped_dish.json"
    )
    menu: dict[str, Any] = entry["sourceMenu"]
    return menu


def _post(test_client: Any, menu: dict[str, Any] | None = None) -> httpx.Response:
    body = json.dumps(
        {
            "menu": menu or _wolt_menu(),
            "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
        }
    ).encode()
    response: httpx.Response = test_client.post(
        "/v1/classify",
        content=body,
        headers={"Content-Type": "application/json", **HEADERS},
    )
    return response


@pytest.fixture
def google() -> Iterator[respx.Route]:
    with respx.mock(assert_all_called=False) as router:
        yield router.route(host=GOOGLE_HOST).respond(500)


def _comparable(response: httpx.Response) -> tuple[int, dict[str, str], Any]:
    headers = {k: v for k, v in response.headers.items() if k.lower() != "x-request-id"}
    body = response.json()
    body["analysis"].pop("analysedAt")
    return response.status_code, headers, body


def _with_store(
    monkeypatch: pytest.MonkeyPatch, store: FakeStore
) -> list[PredictionLog]:
    built: list[PredictionLog] = []
    real = prediction_log.prediction_log_for

    def opener(settings: Settings) -> Callable[[], FakeStore]:
        return _opener(store)

    def tracked(settings: Settings, metrics: Metrics | None = None) -> PredictionSink:
        sink = real(settings, metrics)
        if isinstance(sink, PredictionLog):
            built.append(sink)
        return sink

    monkeypatch.setattr(prediction_log, "mongo_store_opener", opener)
    monkeypatch.setattr("app.main.prediction_log_for", tracked)
    return built


def _wait_for(condition: Callable[[], bool]) -> None:
    for _ in range(500):
        if condition():
            return
        time.sleep(0.01)
    raise AssertionError("condition never held")


def test_the_route_logs_each_dish_and_no_install_id(
    keton_bundle: Path,
    google: respx.Route,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    store = FakeStore()
    _with_store(monkeypatch, store)
    menu = Menu.model_validate(_wolt_menu())

    with caplog.at_level(logging.DEBUG):
        with client(keton_settings(keton_bundle, MONGODB_URI=_URI)) as test_client:
            first = _post(test_client)
            _wait_for(lambda: store.writes == 1)
            second = _post(test_client)

    assert first.status_code == 200
    assert second.headers["X-KetoClub-Cache"] == "hit"
    assert len(store.docs) == len(menu.all_dishes())
    assert store.writes == 1  # the hit wrote nothing
    for doc in store.docs.values():
        assert set(doc) == {*RECORD_KEYS, "seen"}
        assert doc["source"] == "wolt" and doc["bundle_version"] == "0.4"
    stored = repr(list(store.docs.values()))
    for secret in (INSTALL_ID, INSTALL_ID[:8], "testclient", "testserver"):
        assert secret not in stored
    assert INSTALL_ID not in caplog.text and INSTALL_ID[:8] not in caplog.text
    assert "s3cret" not in caplog.text and "mongo.example" not in caplog.text
    assert "prediction_log outcome=written records=" in caplog.text
    assert store.closed is True  # shut down with the app
    assert not google.called


def test_a_failing_store_leaves_the_route_response_identical(
    keton_bundle: Path,
    google: respx.Route,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    with client(keton_settings(keton_bundle)) as test_client:
        plain = _post(test_client)
    failing = FakeStore(fail=TimeoutError("server selection timed out"))
    built = _with_store(monkeypatch, failing)

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        with client(keton_settings(keton_bundle, MONGODB_URI=_URI)) as test_client:
            logged = _post(test_client)
            _wait_for(lambda: built[0].pending == 0)

    assert _comparable(logged) == _comparable(plain)
    assert _lines(caplog) == ["prediction_log outcome=failed error=TimeoutError"]


def test_a_hanging_store_does_not_delay_the_route(
    keton_bundle: Path, google: respx.Route, monkeypatch: pytest.MonkeyPatch
) -> None:
    gate = threading.Event()
    hanging = FakeStore(block=gate)
    _with_store(monkeypatch, hanging)
    other = to_json(_menu(dishes=(("x1", "Grilled fish"),)))
    try:
        with client(keton_settings(keton_bundle, MONGODB_URI=_URI)) as test_client:
            first = _post(test_client)  # its write starts, and hangs
            assert hanging.entered.wait(5)
            started = time.perf_counter()
            second = _post(test_client, other)  # a fresh menu: one more write
            elapsed = time.perf_counter() - started
            assert not gate.is_set() and hanging.writes == 0
    finally:
        gate.set()

    assert first.status_code == second.status_code == 200
    assert second.headers["X-KetoClub-Cache"] == "miss"
    assert second.json()["analysis"]["engine"]["kind"] == "model"
    assert elapsed < 2.0


# --- with MONGODB_URI unset -------------------------------------------------


def test_with_no_uri_the_app_holds_the_null_log_and_never_imports_pymongo(
    keton_bundle: Path, google: respx.Route, monkeypatch: pytest.MonkeyPatch
) -> None:
    # Any import of pymongo now raises ImportError.
    monkeypatch.setitem(sys.modules, "pymongo", None)
    with client(keton_settings(keton_bundle)) as test_client:
        response = _post(test_client)
        sink = test_client.app.state.prediction_log  # type: ignore[attr-defined]

    assert response.status_code == 200
    assert response.json()["analysis"]["engine"]["kind"] == "model"
    assert sink is NULL_PREDICTION_LOG


_NO_PYMONGO_SCRIPT = """
import json, sys
from pathlib import Path
from fastapi.testclient import TestClient
from app.main import create_app
from tests.analysis_support import HEADERS, golden, keton_settings
from tests.keton_bundle import build_bundle

bundle = build_bundle(Path(sys.argv[1]))
menu = next(e for e in golden("parser.json")["text"]
            if e["name"] == "llm_skipped_dish.json")["sourceMenu"]
body = json.dumps({"menu": menu,
                   "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []}})
with TestClient(create_app(keton_settings(bundle, GEMINI_API_KEY=""))) as c:
    r = c.post("/v1/classify", content=body,
               headers={"Content-Type": "application/json", **HEADERS})
    assert r.json()["analysis"]["engine"]["kind"] == "model", r.text
print("pymongo" in sys.modules)
"""


def test_a_fresh_process_with_no_uri_never_imports_pymongo(tmp_path: Path) -> None:
    backend = Path(__file__).resolve().parents[1]
    done = subprocess.run(
        [sys.executable, "-c", _NO_PYMONGO_SCRIPT, str(tmp_path / "bundle")],
        cwd=backend,
        env={**os.environ, "ALLOWED_HOSTS": "testserver", "MONGODB_URI": ""},
        capture_output=True,
        text=True,
        timeout=120,
    )

    assert done.returncode == 0, done.stderr
    assert done.stdout.strip().splitlines()[-1] == "False"
