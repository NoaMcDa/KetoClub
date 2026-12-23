"""Tests for Keton's prediction log (#535, D47): the document, the writer,
its wiring into ``classify`` and the app, and its counters (#553).

One document per analysis, every dish in its ``dishes`` array, written
through the store's ``predictions`` repository. The writer runs over
:class:`FakeWriter`, a hand-written stand-in that can fail, hang or be
slow; the app's own wiring writes to the SQL store's ``predictions`` table.
No Firestore, no network.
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
from collections.abc import Callable, Iterator, Mapping, Sequence
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any, cast

import httpx
import pytest
import respx
from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.config import Settings
from app.db import build_engine
from app.keto.models import AnalysisOptionsSnapshot, Menu, to_json
from app.model.decision import HEADS, Decision, decide
from app.model.runtime_state import ModelReady
from app.models import Base, Prediction
from app.services import classify, prediction_log
from app.services.classify import Classified, ClassifyContext
from app.services.metrics import Metrics
from app.services.prediction_log import (
    DISH_KEYS,
    DOCUMENT_KEYS,
    MAX_DISHES_PER_DOCUMENT,
    NULL_PREDICTION_LOG,
    VERDICTS,
    NullPredictionLog,
    PredictionLog,
    PredictionSink,
    PredictionWriter,
    prediction_documents,
    prediction_log_for,
    prediction_record,
    record_key,
)
from app.services.rate_limit import RateLimiter
from app.store.sql import SqlAnalysisCache
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    INSTALL_ID,
    client,
    keton_settings,
    steak_and_salad_menu,
)
from tests.test_classify_keton import FakeRuntime

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_NOW = datetime(2026, 12, 1, 12, 0, 0, tzinfo=UTC)
_OPTIONS = AnalysisOptionsSnapshot(net_carb_limit_grams=6, dietary_constraints=[])
_CONTEXT_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_SECRET_HOST = "firestore.example.invalid"


# --- the stand-in writer ------------------------------------------------------


class FakeWriter:
    """A :class:`PredictionWriter` in memory. ``fail`` makes every write
    raise; ``hold`` (set by the test) keeps every write waiting until
    ``release`` is set."""

    def __init__(self, *, fail: Exception | None = None, hold: bool = False) -> None:
        self.documents: list[dict[str, Any]] = []
        self.fail = fail
        self.hold = hold
        self.release = asyncio.Event() if hold else None
        self.entered = 0

    async def add(self, document: Mapping[str, Any]) -> None:
        self.entered += 1
        if self.release is not None:
            await self.release.wait()
        if self.fail is not None:
            raise self.fail
        self.documents.append(dict(document))

    @property
    def dishes(self) -> list[dict[str, Any]]:
        return [dish for document in self.documents for dish in document["dishes"]]


def _log(writer: PredictionWriter, **kwargs: Any) -> PredictionLog:
    return PredictionLog(writer, **kwargs)


async def _settled(log: PredictionLog) -> None:
    """Wait (on the loop) until every write handed to ``log`` finished."""
    for _ in range(500):
        if log.pending == 0:
            return
        await asyncio.sleep(0.01)
    raise AssertionError("writes still pending")


def _document(*keys: str, source: str = "website") -> dict[str, Any]:
    return {
        "bundle_version": "0.4",
        "source": source,
        "created_at": _NOW,
        "expires_at": _NOW + timedelta(days=90),
        "dishes": [{"key": key, "verdict": "orderAsIs"} for key in keys],
    }


# --- classify over a fake runtime -------------------------------------------


def _settings(**overrides: object) -> Settings:
    fields: dict[str, object] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "CLASSIFIER_ENGINE": "keton",
        "KETON_SOURCES": "website,scan",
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
        analysis_cache=SqlAnalysisCache(lambda: engine),
        install_id=_CONTEXT_INSTALL_ID,
        keton=ModelReady(cast(Any, runtime or FakeRuntime())),
        keton_limiter=roomy if keton_limiter is None else keton_limiter,
        keton_slots=asyncio.Semaphore(1),
        prediction_log=sink,
        metrics=Metrics() if metrics is None else metrics,
    )


def _menu(
    source: str = "website",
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
) -> list[Classified]:
    """Classify each menu in turn on one loop, then wait for the log."""

    async def run() -> list[Classified]:
        results = []
        for menu in menus:
            result = await classify.classify(menu, options, context, now=_NOW)
            assert result is not None
            results.append(result)
        if isinstance(context.prediction_log, PredictionLog):
            await _settled(context.prediction_log)
        return results

    return asyncio.run(run())


def _decision(colour: str = "modifiable") -> Decision:
    runtime = FakeRuntime()
    text = {"nonKeto": "pasta", "notADish": "napkin"}.get(colour, "steak")
    logits = runtime.infer([text])
    return decide(logits, runtime.card_settings)[0]


_INPUT = {"category": "Mains", "name": "Steak", "description": "", "options": []}


def _lines(caplog: pytest.LogCaptureFixture) -> list[str]:
    return [
        r.getMessage() for r in caplog.records if r.name == "ketoclub.prediction_log"
    ]


# --- the document -------------------------------------------------------------


def test_a_dish_has_exactly_its_keys() -> None:
    decision = _decision()
    dish = prediction_record(
        dish_input=_INPUT,
        logits={head: [0.5, -1.0] for head in HEADS},
        decision=decision,
        bundle_version="0.4",
        source="website",
    )

    assert set(dish) == set(DISH_KEYS)
    assert len(DISH_KEYS) == 5
    assert dish["input"] == _INPUT
    assert dish["verdict"] == "modifiable"
    assert dish["unsure"] is False
    assert dish["output"]["logits"]["colour"] == [0.5, -1.0]
    assert dish["output"]["decision"] == {
        "rule_code": "Y1",
        "item_type": decision.item_type,
        "facts": [],
        "flags": [],
        "confidence": decision.confidence,
    }
    assert dish["key"] == record_key("website", "0.4", _INPUT)
    json.dumps(dish)


def test_a_document_has_exactly_its_keys_and_expires_after_the_retention() -> None:
    later = datetime.fromisoformat("2026-12-01T14:00:00+02:00")

    [document] = prediction_documents(
        [{"key": "a"}, {"key": "b"}],
        bundle_version="0.4",
        source="website",
        created_at=later,
        retention_days=90,
    )

    assert set(document) == set(DOCUMENT_KEYS)
    assert document["created_at"] == _NOW
    assert document["created_at"].utcoffset() == timedelta(0)
    assert document["expires_at"] == _NOW + timedelta(days=90)
    assert [dish["key"] for dish in document["dishes"]] == ["a", "b"]
    assert (document["bundle_version"], document["source"]) == ("0.4", "website")


def test_a_long_menu_is_split_so_no_document_passes_the_limit() -> None:
    dishes = [{"key": str(n)} for n in range(MAX_DISHES_PER_DOCUMENT * 2 + 1)]

    documents = prediction_documents(
        dishes,
        bundle_version="0.4",
        source="website",
        created_at=_NOW,
        retention_days=1,
    )

    assert [len(d["dishes"]) for d in documents] == [
        MAX_DISHES_PER_DOCUMENT,
        MAX_DISHES_PER_DOCUMENT,
        1,
    ]
    assert [dish["key"] for d in documents for dish in d["dishes"]] == [
        dish["key"] for dish in dishes
    ]
    assert (
        prediction_documents(
            [],
            bundle_version="0.4",
            source="website",
            created_at=_NOW,
            retention_days=1,
        )
        == []
    )


def test_the_key_is_sha256_of_source_version_and_sorted_input() -> None:
    reordered = dict(reversed(list(_INPUT.items())))
    expected = hashlib.sha256(
        json.dumps(
            {"bundle_version": "0.4", "input": _INPUT, "source": "website"},
            sort_keys=True,
            ensure_ascii=False,
            separators=(",", ":"),
        ).encode("utf-8")
    ).hexdigest()

    assert record_key("website", "0.4", _INPUT) == expected
    assert record_key("website", "0.4", reordered) == expected
    assert record_key("scan", "0.4", _INPUT) != expected
    assert record_key("website", "0.5", _INPUT) != expected


def test_neither_builder_takes_an_install_id_or_a_request() -> None:
    assert set(inspect.signature(prediction_record).parameters) == {
        "dish_input",
        "logits",
        "decision",
        "bundle_version",
        "source",
    }
    assert set(inspect.signature(prediction_documents).parameters) == {
        "dishes",
        "bundle_version",
        "source",
        "created_at",
        "retention_days",
    }


# --- classify hands one document per analysis to the log --------------------


def test_one_analysis_is_one_document_with_every_dish_keton_decided() -> None:
    writer = FakeWriter()
    menu = _menu(dishes=(("d1", "Steak"), ("d2", "Pasta"), ("d3", "Napkin")))

    [result] = _classify(_context(_log(writer, retention_days=90)), menu)

    assert result.cache == "miss"
    [document] = writer.documents
    assert set(document) == set(DOCUMENT_KEYS)
    assert (document["source"], document["bundle_version"]) == ("website", "0.4")
    assert document["created_at"] == _NOW
    assert document["expires_at"] == _NOW + timedelta(days=90)
    for dish in document["dishes"]:
        assert set(dish) == set(DISH_KEYS)
        assert dish["verdict"] in VERDICTS
        assert set(dish["output"]["logits"]) == set(HEADS)
    names = {d["input"]["name"]: d["verdict"] for d in document["dishes"]}
    assert names == {"Steak": "modifiable", "Pasta": "nonKeto", "Napkin": "notADish"}


def test_the_same_dish_in_two_analyses_is_two_documents_one_key() -> None:
    writer = FakeWriter()
    context = _context(_log(writer))

    _classify(context, _menu(dishes=(("d1", "Steak"),)))
    # The same dish under another id: another cache key, the same input.
    _classify(context, _menu(dishes=(("d2", "Steak"),)))

    assert len(writer.documents) == 2
    assert len({dish["key"] for dish in writer.dishes}) == 1


def test_a_dish_that_never_reached_keton_is_not_logged() -> None:
    writer = FakeWriter()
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

    [result] = _classify(_context(_log(writer)), invalid)

    assert [d.dish_id for d in result.analysis.dishes] == ["d1", "d9"]
    assert [dish["input"]["name"] for dish in writer.dishes] == ["Steak"]


def test_a_cache_hit_logs_nothing() -> None:
    writer = FakeWriter()

    first, second = _classify(_context(_log(writer)), _menu(), _menu())

    assert (first.cache, second.cache) == ("miss", "hit")
    assert len(writer.documents) == 1


@pytest.mark.parametrize(
    "case", ["unlisted source", "bucket empty", "inference failed"]
)
def test_a_rules_answer_logs_nothing(case: str) -> None:
    writer = FakeWriter()
    menu = _menu("tenbis") if case == "unlisted source" else _menu()
    runtime = FakeRuntime(
        error=RuntimeError("boom") if case == "inference failed" else None
    )
    empty = RateLimiter(per_minute=0, per_day=0)
    context = _context(
        _log(writer),
        runtime=runtime,
        keton_limiter=empty if case == "bucket empty" else None,
    )

    [result] = _classify(context, menu)

    assert result.analysis.engine.kind == "rules"
    assert writer.entered == 0


def test_the_kill_switch_logs_nothing() -> None:
    writer = FakeWriter()
    runtime = FakeRuntime()
    off = _settings(CLASSIFIER_ENGINE="off")

    [result] = _classify(_context(_log(writer), runtime=runtime, settings=off), _menu())

    assert runtime.calls == []
    assert to_json(result.analysis)["engine"] == {
        "kind": "rules",
        "reason": "notConfigured",
    }
    assert writer.entered == 0
    # And the app never builds a writer with the switch off.
    off = _settings(CLASSIFIER_ENGINE="off", PREDICTION_LOG_ENABLED=True)
    assert prediction_log_for(off, writer) is NULL_PREDICTION_LOG


def test_a_pasted_menu_is_logged_by_default() -> None:
    writer = FakeWriter()

    _classify(_context(_log(writer)), _menu("scan"))

    assert [document["source"] for document in writer.documents] == ["scan"]


def test_a_skipped_source_is_not_logged() -> None:
    writer = FakeWriter()
    settings = _settings(PREDICTION_LOG_SKIP_SOURCES="scan")

    results = _classify(
        _context(_log(writer), settings=settings),
        _menu("scan"),
        _menu("website", dishes=(("d5", "Fish"),)),
    )

    assert all(r.analysis.engine.kind == "model" for r in results)
    assert [document["source"] for document in writer.documents] == ["website"]


def test_an_unknown_skipped_source_fails_at_startup() -> None:
    with pytest.raises(ValidationError, match="PREDICTION_LOG_SKIP_SOURCES"):
        Settings(PREDICTION_LOG_SKIP_SOURCES="scan,paste")
    assert Settings(PREDICTION_LOG_SKIP_SOURCES=" scan ").prediction_log_skip_sources
    assert Settings().prediction_log_skip_sources == frozenset()


def test_the_retention_is_ninety_days_and_at_least_one() -> None:
    assert Settings().PREDICTION_LOG_RETENTION_DAYS == 90
    with pytest.raises(ValidationError):
        Settings(PREDICTION_LOG_RETENTION_DAYS=0)


def test_the_null_log_builds_no_record(monkeypatch: pytest.MonkeyPatch) -> None:
    def refuse(**kwargs: Any) -> dict[str, Any]:
        raise AssertionError("a record was built with the log off")

    monkeypatch.setattr("app.services.keton_classify.prediction_record", refuse)

    [result] = _classify(_context(NullPredictionLog()), _menu())

    assert result.analysis.engine.kind == "model"


def test_a_record_that_cannot_be_built_leaves_the_answer_alone(
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    def broken(**kwargs: Any) -> dict[str, Any]:
        raise KeyError("Steak")

    plain = _classify(_context(NULL_PREDICTION_LOG), _menu())
    monkeypatch.setattr("app.services.keton_classify.prediction_record", broken)
    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        logged = _classify(_context(_log(FakeWriter())), _menu())

    assert logged == plain
    assert _lines(caplog) == ["prediction_log outcome=failed error=KeyError"]


# --- failure and slowness ---------------------------------------------------


def test_a_failing_store_changes_no_answer_and_logs_one_line(
    caplog: pytest.LogCaptureFixture,
) -> None:
    plain = _classify(_context(NULL_PREDICTION_LOG), _menu())
    failing = FakeWriter(fail=ConnectionError(f"cannot reach {_SECRET_HOST}"))

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        logged = _classify(_context(_log(failing)), _menu())

    assert logged == plain
    assert _lines(caplog) == ["prediction_log outcome=failed error=ConnectionError"]
    assert _SECRET_HOST not in caplog.text


def test_a_slow_write_times_out_and_is_counted_failed(
    caplog: pytest.LogCaptureFixture,
) -> None:
    metrics = Metrics()
    writer = FakeWriter(hold=True)
    log = _log(writer, metrics=metrics, timeout_seconds=0.05)

    async def run() -> None:
        log.record(_document("a"))
        await _settled(log)

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        asyncio.run(run())

    assert writer.documents == []
    assert _lines(caplog) == ["prediction_log outcome=failed error=TimeoutError"]
    assert metrics.snapshot()["prediction_log"]["failed_batches"] == 1


def test_the_answer_waits_for_its_own_write() -> None:
    """Cloud Run stops the CPU once the answer is out (#772): what is not
    written by then is lost."""
    writer = FakeWriter()
    add = writer.add

    async def slowly(document: Mapping[str, Any]) -> None:
        await asyncio.sleep(0.05)
        await add(document)

    writer.add = slowly  # type: ignore[method-assign]
    log = _log(writer)

    async def run() -> tuple[int, int]:
        await classify.classify(_menu(), _OPTIONS, _context(log), now=_NOW)
        return len(writer.documents), log.pending

    assert asyncio.run(run()) == (1, 0)


def test_the_wait_for_a_write_is_the_settings() -> None:
    settings = Settings(
        CLASSIFIER_ENGINE="keton",
        PREDICTION_LOG_ENABLED=True,
        PREDICTION_LOG_WAIT_SECONDS=0,
    )
    writer = FakeWriter(hold=True)

    async def run() -> float:
        sink = prediction_log.prediction_log_for(settings, writer)
        sink.record(_document("a"))
        started = time.perf_counter()
        await sink.settle()
        elapsed = time.perf_counter() - started
        await sink.aclose()
        return elapsed

    assert Settings().PREDICTION_LOG_WAIT_SECONDS == 1.0
    assert asyncio.run(run()) < 0.5


def test_closing_finishes_the_writes_under_way() -> None:
    """Shutting down closes the store under them otherwise."""
    writer = FakeWriter(hold=True)
    log = _log(writer)

    async def run() -> None:
        log.record(_document("a"))
        await asyncio.sleep(0)
        assert writer.release is not None
        asyncio.get_running_loop().call_later(0.05, writer.release.set)
        await log.aclose()

    asyncio.run(run())

    assert [dish["key"] for dish in writer.dishes] == ["a"]


def test_a_hanging_store_delays_the_answer_a_bounded_time() -> None:
    writer = FakeWriter(hold=True)
    log = _log(writer)
    context = _context(log)

    async def run() -> tuple[float, Classified | None]:
        started = time.perf_counter()
        result = await classify.classify(_menu(), _OPTIONS, context, now=_NOW)
        elapsed = time.perf_counter() - started
        await asyncio.sleep(0.01)  # the write starts, and hangs
        assert writer.entered == 1 and log.pending == 1
        await log.aclose()
        return elapsed, result

    elapsed, result = asyncio.run(run())

    assert result is not None and result.analysis.engine.kind == "model"
    assert elapsed < 2.0
    assert writer.documents == []


def test_writes_past_the_cap_are_dropped_and_counted(
    caplog: pytest.LogCaptureFixture,
) -> None:
    writer = FakeWriter(hold=True)
    log = _log(writer, max_pending=2)

    async def run() -> list[float]:
        timings = []
        for key in "abcd":
            started = time.perf_counter()
            log.record(_document(key))
            timings.append(time.perf_counter() - started)
        assert log.pending == 2
        assert writer.release is not None
        writer.release.set()
        await _settled(log)
        return timings

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        timings = asyncio.run(run())

    assert max(timings) < 0.5
    assert log.dropped == 2
    assert [dish["key"] for dish in writer.dishes] == ["a", "b"]
    assert "prediction_log outcome=dropped pending=2 dropped=2" in _lines(caplog)


def test_record_never_raises_even_outside_a_loop(
    caplog: pytest.LogCaptureFixture,
) -> None:
    log = _log(FakeWriter())

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        log.record(_document("a"))  # no running loop: RuntimeError inside

    assert _lines(caplog) == ["prediction_log outcome=failed error=RuntimeError"]


def test_a_document_with_no_dish_is_not_written() -> None:
    writer = FakeWriter()
    log = _log(writer)

    async def run() -> None:
        log.record(_document())
        await _settled(log)

    asyncio.run(run())

    assert writer.entered == 0


def test_close_drops_new_records() -> None:
    writer = FakeWriter()
    log = _log(writer)

    async def run() -> None:
        log.record(_document("a"))
        await _settled(log)
        await log.aclose()
        await log.aclose()  # twice is harmless
        log.record(_document("b"))

    asyncio.run(run())

    assert [dish["key"] for dish in writer.dishes] == ["a"]
    assert log.enabled is False


def test_the_null_log_does_nothing() -> None:
    null = NullPredictionLog()
    null.record(_document("a"))
    asyncio.run(null.aclose())
    assert null.enabled is False
    assert null.retention_days == 0


# --- the counters (#553) ----------------------------------------------------


def _block(metrics: Metrics) -> dict[str, Any]:
    block: dict[str, Any] = metrics.snapshot()["prediction_log"]
    return block


def _written(log: PredictionLog, *documents: dict[str, Any]) -> None:
    """Hand each document to ``log`` in turn on one loop, each write
    settled before the next."""

    async def run() -> None:
        for document in documents:
            log.record(document)
            await _settled(log)

    asyncio.run(run())


def test_a_write_counts_its_dishes_its_document_and_its_time() -> None:
    metrics = Metrics()
    log = _log(FakeWriter(), metrics=metrics)
    before = datetime.now(UTC)

    _written(log, _document("a", "b"), _document("c"))

    block = _block(metrics)
    assert block["configured"] is True
    assert (block["written_batches"], block["written_records"]) == (2, 3)
    assert block["failed_batches"] == block["dropped_batches"] == 0
    last = datetime.fromisoformat(block["last_written_at"])
    assert last.utcoffset() == timedelta(0)
    assert before <= last <= datetime.now(UTC)


def test_a_raising_store_counts_a_failed_batch() -> None:
    metrics = Metrics()
    failing = FakeWriter(fail=ConnectionError(f"cannot reach {_SECRET_HOST}"))

    _written(_log(failing, metrics=metrics), _document("a", "b"))

    block = _block(metrics)
    assert block["failed_batches"] == 1
    assert (block["written_batches"], block["written_records"]) == (0, 0)
    assert block["last_written_at"] is None
    assert _SECRET_HOST not in json.dumps(block)


def test_a_full_queue_counts_dropped_batches() -> None:
    metrics = Metrics()
    writer = FakeWriter(hold=True)
    log = _log(writer, metrics=metrics, max_pending=1)

    async def run() -> None:
        for key in "abc":
            log.record(_document(key))
        assert writer.release is not None
        writer.release.set()
        await _settled(log)

    asyncio.run(run())

    block = _block(metrics)
    assert block["dropped_batches"] == 2 == log.dropped
    assert (block["written_batches"], block["written_records"]) == (1, 1)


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


def test_every_count_is_made_on_the_event_loop() -> None:
    metrics = _ThreadNoting()
    writer = FakeWriter(hold=True)
    log = _log(writer, metrics=metrics, max_pending=1)

    async def run() -> int:
        log.record(_document("a"))  # written
        log.record(_document("b"))  # dropped: one is waiting
        assert writer.release is not None
        writer.release.set()
        await _settled(log)
        writer.fail = ConnectionError("down")
        log.record(_document("c"))  # failed
        await _settled(log)
        return threading.get_ident()

    loop_thread = asyncio.run(run())

    assert len(metrics.threads) == 3
    assert set(metrics.threads) == {loop_thread}
    block = _block(metrics)
    counted = ("written_batches", "dropped_batches", "failed_batches")
    assert [block[name] for name in counted] == [1, 1, 1]


def test_a_write_cancelled_at_shutdown_is_not_counted() -> None:
    metrics = Metrics()
    writer = FakeWriter(hold=True)
    log = _log(writer, metrics=metrics)

    async def run() -> None:
        log.record(_document("a"))
        await asyncio.sleep(0.01)
        await log.aclose()

    asyncio.run(run())

    block = _block(metrics)
    assert writer.documents == []
    assert block["written_batches"] == block["failed_batches"] == 0
    assert block["dropped_batches"] == 0


def test_a_batch_that_cannot_be_queued_counts_as_failed() -> None:
    metrics = Metrics()
    log = _log(FakeWriter(), metrics=metrics)

    log.record(_document("a"))  # no running loop: RuntimeError inside

    assert _block(metrics)["failed_batches"] == 1


def test_a_skipped_source_counts_a_skipped_batch() -> None:
    metrics = Metrics()
    settings = _settings(PREDICTION_LOG_SKIP_SOURCES="scan")
    context = _context(
        _log(FakeWriter(), metrics=metrics), settings=settings, metrics=metrics
    )

    _classify(context, _menu("scan"), _menu("website", dishes=(("d5", "Fish"),)))

    block = _block(metrics)
    assert block["skipped_source_batches"] == 1
    assert (block["written_batches"], block["written_records"]) == (1, 1)


def test_a_record_that_cannot_be_built_counts_a_failed_batch(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def broken(**kwargs: Any) -> dict[str, Any]:
        raise KeyError("Steak")

    monkeypatch.setattr("app.services.keton_classify.prediction_record", broken)
    metrics = Metrics()
    writer = FakeWriter()

    _classify(_context(_log(writer, metrics=metrics), metrics=metrics), _menu())

    block = _block(metrics)
    assert block["failed_batches"] == 1
    assert block["written_batches"] == 0 and writer.entered == 0


def test_with_the_log_off_nothing_is_counted() -> None:
    metrics = Metrics()
    settings = _settings(PREDICTION_LOG_SKIP_SOURCES="scan")
    context = _context(NULL_PREDICTION_LOG, settings=settings, metrics=metrics)

    _classify(context, _menu("scan"), _menu())

    assert _block(metrics) == Metrics().snapshot()["prediction_log"]
    assert _block(metrics)["configured"] is False


def test_only_a_real_log_marks_the_counters_configured() -> None:
    writer = FakeWriter()
    for settings in (
        _settings(),  # not enabled
        _settings(PREDICTION_LOG_ENABLED=True, CLASSIFIER_ENGINE="off"),
    ):
        metrics = Metrics()
        assert prediction_log_for(settings, writer, metrics) is NULL_PREDICTION_LOG
        assert _block(metrics)["configured"] is False
    metrics = Metrics()
    on = prediction_log_for(
        _settings(PREDICTION_LOG_ENABLED=True, PREDICTION_LOG_RETENTION_DAYS=30),
        writer,
        metrics,
    )
    assert isinstance(on, PredictionLog)
    assert on.retention_days == 30
    assert _block(metrics)["configured"] is True
    asyncio.run(on.aclose())


def test_the_app_log_is_off_unless_enabled() -> None:
    assert Settings().prediction_log_configured is False
    assert prediction_log_for(_settings(), FakeWriter()) is NULL_PREDICTION_LOG


# --- the route --------------------------------------------------------------


def _post(test_client: Any, menu: dict[str, Any] | None = None) -> httpx.Response:
    body = json.dumps(
        {
            "menu": menu or steak_and_salad_menu(),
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


def _with_writer(
    monkeypatch: pytest.MonkeyPatch, writer: FakeWriter
) -> list[PredictionLog]:
    """Have the app's log write to ``writer`` instead of the store."""
    built: list[PredictionLog] = []
    real = prediction_log.prediction_log_for

    def tracked(
        settings: Settings, _store_writer: Any, metrics: Metrics | None = None
    ) -> PredictionSink:
        sink = real(settings, writer, metrics)
        if isinstance(sink, PredictionLog):
            built.append(sink)
        return sink

    monkeypatch.setattr("app.main.prediction_log_for", tracked)
    return built


def _wait_for(condition: Callable[[], bool]) -> None:
    for _ in range(500):
        if condition():
            return
        time.sleep(0.01)
    raise AssertionError("condition never held")


def _stored(test_client: Any) -> list[Prediction]:
    engine = test_client.app.state.engine
    with Session(engine) as session:
        return list(session.scalars(select(Prediction)))


def test_the_route_logs_one_document_to_the_store_and_no_install_id(
    keton_bundle: Path,
    google: respx.Route,
    caplog: pytest.LogCaptureFixture,
) -> None:
    menu = Menu.model_validate(steak_and_salad_menu())

    with caplog.at_level(logging.DEBUG):
        with client(
            keton_settings(keton_bundle, PREDICTION_LOG_ENABLED=True)
        ) as test_client:
            sink = test_client.app.state.prediction_log
            first = _post(test_client)
            # Wait on the log, never by reading the table: an in-memory
            # SQLite is one connection, and a read's rollback from this
            # thread could undo the writer's insert before it commits.
            _wait_for(lambda: sink.pending == 0)
            second = _post(test_client)
            _wait_for(lambda: sink.pending == 0)
            [row] = _stored(test_client)

    assert first.status_code == 200
    assert second.headers["X-KetoClub-Cache"] == "hit"  # the hit wrote nothing
    document = json.loads(row.document_json)
    assert set(document) == set(DOCUMENT_KEYS)
    assert len(document["dishes"]) == len(menu.all_dishes())
    assert document["source"] == "website" and document["bundle_version"] == "0.4"
    assert row.expires_at - row.created_at == timedelta(days=90)
    stored = row.document_json + row.id
    for secret in (INSTALL_ID, INSTALL_ID[:8], "testclient", "testserver"):
        assert secret not in stored
    assert INSTALL_ID not in caplog.text and INSTALL_ID[:8] not in caplog.text
    assert "prediction_log outcome=written records=2" in caplog.text
    assert not google.called


def test_a_failing_store_leaves_the_route_response_identical(
    keton_bundle: Path,
    google: respx.Route,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    with client(keton_settings(keton_bundle)) as test_client:
        plain = _post(test_client)
    built = _with_writer(monkeypatch, FakeWriter(fail=TimeoutError("deadline")))

    with caplog.at_level(logging.INFO, logger="ketoclub.prediction_log"):
        with client(
            keton_settings(keton_bundle, PREDICTION_LOG_ENABLED=True)
        ) as test_client:
            logged = _post(test_client)
            _wait_for(lambda: built[0].pending == 0)

    assert _comparable(logged) == _comparable(plain)
    assert _lines(caplog) == ["prediction_log outcome=failed error=TimeoutError"]


def test_a_hanging_store_delays_the_route_a_bounded_time(
    keton_bundle: Path, google: respx.Route, monkeypatch: pytest.MonkeyPatch
) -> None:
    writer = FakeWriter()
    gate = threading.Event()

    async def hang(document: Mapping[str, Any]) -> None:
        writer.entered += 1
        while not gate.is_set():
            await asyncio.sleep(0.01)

    writer.add = hang  # type: ignore[method-assign]
    _with_writer(monkeypatch, writer)
    other = to_json(_menu(dishes=(("x1", "Grilled fish"),)))
    try:
        with client(
            keton_settings(keton_bundle, PREDICTION_LOG_ENABLED=True)
        ) as test_client:
            first = _post(test_client)  # its write starts, and hangs
            _wait_for(lambda: writer.entered == 1)
            started = time.perf_counter()
            second = _post(test_client, other)  # a fresh menu: one more write
            elapsed = time.perf_counter() - started
    finally:
        gate.set()

    assert first.status_code == second.status_code == 200
    assert second.headers["X-KetoClub-Cache"] == "miss"
    assert second.json()["analysis"]["engine"]["kind"] == "model"
    assert elapsed < 2.0


def test_with_the_log_off_the_app_holds_the_null_log(
    keton_bundle: Path, google: respx.Route
) -> None:
    with client(keton_settings(keton_bundle)) as test_client:
        response = _post(test_client)
        sink = test_client.app.state.prediction_log
        rows = _stored(test_client)

    assert response.status_code == 200
    assert response.json()["analysis"]["engine"]["kind"] == "model"
    assert sink is NULL_PREDICTION_LOG
    assert rows == []


_NO_FIRESTORE_SCRIPT = """
import json, sys
from pathlib import Path
from fastapi.testclient import TestClient
from app.main import create_app
from tests.analysis_support import HEADERS, keton_settings, steak_and_salad_menu
from tests.keton_bundle import build_bundle

bundle = build_bundle(Path(sys.argv[1]))
menu = steak_and_salad_menu()
# A Hebrew description each: a menu an engine answers (D40). This process
# has no english_served fixture.
for dish in menu["categories"][0]["dishes"]:
    dish["description"] = "\\u05de\\u05e0\\u05d4"
body = json.dumps({"menu": menu,
                   "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []}})
with TestClient(create_app(keton_settings(bundle, PREDICTION_LOG_ENABLED=True))) as c:
    r = c.post("/v1/classify", content=body,
               headers={"Content-Type": "application/json", **HEADERS})
    assert r.json()["analysis"]["engine"]["kind"] == "model", r.text
print(any(name.startswith("google.cloud.firestore") for name in sys.modules))
"""


def test_a_process_on_the_sql_store_never_imports_firestore(tmp_path: Path) -> None:
    backend = Path(__file__).resolve().parents[1]
    done = subprocess.run(
        [sys.executable, "-c", _NO_FIRESTORE_SCRIPT, str(tmp_path / "bundle")],
        cwd=backend,
        env={**os.environ, "ALLOWED_HOSTS": "testserver", "STORE_BACKEND": "sql"},
        capture_output=True,
        text=True,
        timeout=120,
    )

    assert done.returncode == 0, done.stderr
    assert done.stdout.strip().splitlines()[-1] == "False"
