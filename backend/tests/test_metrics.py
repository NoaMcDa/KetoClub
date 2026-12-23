"""Tests for ``app.services.metrics`` and the counting in ``classify`` (#539).

The Keton cases run over the fake runtime of ``test_classify_keton``: no
bundle, no ONNX Runtime, no network.
"""

import ast
import asyncio
import math
from collections.abc import Iterator
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, get_args

import pytest
from sqlalchemy import Engine

from app.config import Settings
from app.db import build_engine
from app.keto.models import AnalysisOptionsSnapshot, MenuSourceName, Verdict
from app.model.runtime_state import NO_BUNDLE
from app.model.sources import website
from app.models import Base
from app.services import classify, keton_classify, metrics
from app.services.metrics import (
    ANSWERS,
    DISH_ENGINES,
    FACTS_REFUSALS,
    FACTS_REQUEST_OUTCOMES,
    FALLBACK_CAUSES,
    IMPROVEMENT_OUTCOMES,
    LATENCY_BUCKETS,
    PHOTO_READER_OUTCOMES,
    PREDICTION_LOG_OUTCOMES,
    RULES_REASONS,
    SOURCES,
    VERDICTS,
    Metrics,
    photo_reader_zero,
)
from app.services.rate_limit import RateLimiter
from tests.test_classify_keton import (
    FakeRuntime,
    _context,
    _menu,
    _menu_of,
    _run,
    _settings,
)

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_OPTIONS = AnalysisOptionsSnapshot(net_carb_limit_grams=6, dietary_constraints=[])
_NOW = datetime(2026, 12, 1, 12, 0, 0, tzinfo=UTC)
_BUCKETS = ("0.25", "0.5", "1", "2.5", "5", "10", "30", "+Inf")
_LOG_ZERO = {
    "configured": False,
    "written_records": 0,
    "written_batches": 0,
    "dropped_batches": 0,
    "failed_batches": 0,
    "skipped_source_batches": 0,
    "last_written_at": None,
}


@pytest.fixture
def db() -> Iterator[Engine]:
    built = build_engine(Settings(DATABASE_URL="sqlite:///:memory:"))
    Base.metadata.create_all(built)
    yield built
    built.dispose()


def _keys(value: Any, prefix: str = "") -> set[str]:
    """Every key path of a nested dict, ``a.b.c``."""
    if not isinstance(value, dict):
        return set()
    found: set[str] = set()
    for key, item in value.items():
        path = f"{prefix}{key}"
        found.add(path)
        found |= _keys(item, f"{path}.")
    return found


def _zero(value: Any) -> bool:
    if isinstance(value, dict):
        return all(_zero(item) for item in value.values())
    return value == 0 or value is None or isinstance(value, str)


# --- the label sets ---------------------------------------------------------


def test_every_label_set_is_closed_and_named() -> None:
    assert ANSWERS == ("cache_hit", "keton", "rules")
    assert SOURCES == get_args(MenuSourceName)
    assert VERDICTS == get_args(Verdict) == ("orderAsIs", "modifiable", "nonKeto")
    assert DISH_ENGINES == ("keton", "rules")
    assert FALLBACK_CAUSES == (
        "source_not_listed",
        "no_converter",
        "no_bundle",
        "rate_limited",
        "invalid_input",
        "inference_error",
        "invalid_analysis",
        "queue_timeout",
    )
    assert LATENCY_BUCKETS == (0.25, 0.5, 1.0, 2.5, 5.0, 10.0, 30.0)


def test_the_prediction_log_outcomes_are_closed_and_named() -> None:
    assert PREDICTION_LOG_OUTCOMES == ("written", "dropped", "failed", "skipped_source")


def test_the_photo_reader_block_is_the_readers_own_shape() -> None:
    from app.reading.surya import OUTCOMES, SuryaCounters

    assert PHOTO_READER_OUTCOMES == OUTCOMES
    assert SuryaCounters().snapshot() == photo_reader_zero()


def test_an_attached_photo_reader_is_reported_as_counted() -> None:
    from app.reading.surya import SuryaCounters

    reader = SuryaCounters()
    reader.count_skipped("too_small")
    reader.count_skipped("no_text")
    reader.count_skipped("readable")
    counters = Metrics()
    counters.attach_photo_reader(reader.snapshot)
    block = counters.snapshot()["photo_reader"]
    assert block == photo_reader_zero() | {
        "skipped_too_small": 1,
        "skipped_no_text": 1,
    }
    # A copy: changing it changes nothing counted.
    block["pages"]["surya"] = 9
    assert counters.snapshot()["photo_reader"]["pages"]["surya"] == 0


def test_the_rules_reasons_are_classifys() -> None:
    assert RULES_REASONS == get_args(classify.RulesReason)


def test_the_module_imports_no_web_http_or_database_code() -> None:
    tree = ast.parse(Path(metrics.__file__).read_text(encoding="utf-8"))
    imported: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            imported |= {alias.name for alias in node.names}
        elif isinstance(node, ast.ImportFrom) and node.module:
            imported.add(node.module)
    assert imported <= {
        "math",
        "collections.abc",
        "datetime",
        "typing",
        "app.keto.models",
    }


# --- the snapshot -----------------------------------------------------------


def test_a_new_snapshot_holds_every_key_at_zero() -> None:
    started = datetime(2026, 12, 1, 12, 0, tzinfo=UTC)
    snapshot = Metrics(now=started).snapshot()

    assert snapshot["started_at"] == "2026-12-01T12:00:00+00:00"
    assert set(snapshot) == {
        "started_at",
        "menus",
        "dishes",
        "unclassified",
        "rules_reasons",
        "keton",
        "prediction_log",
        "scan_improvements",
        "menu_improvements",
        "photo_reader",
        "app_check",
        "menu_store",
        "facts",
    }
    assert snapshot["facts"] == {
        "answers": {"hit": 0, "miss": 0},
        "refusals": dict.fromkeys(FACTS_REFUSALS, 0),
        "dishes": {"read": 0, "unread": 0},
        "requests": dict.fromkeys(FACTS_REQUEST_OUTCOMES, 0),
        "near_cap": 0,
    }
    assert snapshot["menu_store"] == {
        "near_cap": {"hour": 0, "day": 0},
        "refused": {"hour": 0, "day": 0},
    }
    assert snapshot["menu_improvements"] == dict.fromkeys(IMPROVEMENT_OUTCOMES, 0)
    assert snapshot["photo_reader"] == photo_reader_zero()
    assert snapshot["prediction_log"] == _LOG_ZERO
    assert snapshot["menus"] == {a: dict.fromkeys(SOURCES, 0) for a in ANSWERS}
    assert snapshot["dishes"] == {e: dict.fromkeys(VERDICTS, 0) for e in DISH_ENGINES}
    assert snapshot["unclassified"] == 0
    assert snapshot["rules_reasons"] == dict.fromkeys(RULES_REASONS, 0)
    assert snapshot["keton"] == {
        "dishes": 0,
        "unsure": 0,
        "not_a_dish": 0,
        "invalid_input": 0,
        "over_max_dishes": 0,
        "fallbacks": dict.fromkeys(FALLBACK_CAUSES, 0),
        "inference_seconds": {
            "buckets": dict.fromkeys(_BUCKETS, 0),
            "count": 0,
            "sum": 0.0,
        },
    }
    assert _zero(snapshot)


def test_the_key_set_is_fixed_whatever_the_labels_carry() -> None:
    counters = Metrics()
    before = _keys(counters.snapshot())
    free_text = ("Pasta carbonara", "venue-1", "fedcba98", "", "rules ", "+Inf")

    for text in free_text:
        counters.count_menu(text, "website")
        counters.count_menu("keton", text)
        counters.count_dish(text, "orderAsIs")
        counters.count_dish("keton", text)
        counters.count_rules_reason(text)
        counters.count_keton_fallback(text)
        counters.count_log_batch(text, records=3)
        counters.count_store_cap(text, "hour")
        counters.count_store_cap("refused", text)

    after = counters.snapshot()
    assert _keys(after) == before
    assert _zero(after)


def test_a_snapshot_is_a_copy() -> None:
    counters = Metrics()
    snapshot = counters.snapshot()
    snapshot["menus"]["keton"]["website"] = 99
    snapshot["keton"]["fallbacks"]["no_bundle"] = 99

    assert counters.snapshot()["menus"]["keton"]["website"] == 0
    assert counters.snapshot()["keton"]["fallbacks"]["no_bundle"] == 0


# --- each counter -----------------------------------------------------------


def test_each_counter_counts_its_own_label_only() -> None:
    counters = Metrics()
    counters.count_menu("keton", "website")
    counters.count_menu("keton", "website")
    counters.count_menu("cache_hit", "scan")
    counters.count_dish("keton", "modifiable")
    counters.count_dish("rules", "nonKeto")
    counters.count_unclassified(3)
    counters.count_unclassified(-1)
    counters.count_rules_reason("timeout")
    counters.count_keton_fallback("inference_error")
    counters.count_keton_answer(dishes=4, unsure=1, not_a_dish=2, invalid_input=1)

    s = counters.snapshot()
    assert s["menus"]["keton"]["website"] == 2
    assert s["menus"]["cache_hit"]["scan"] == 1
    assert sum(sum(row.values()) for row in s["menus"].values()) == 3
    assert s["dishes"]["keton"]["modifiable"] == 1
    assert s["dishes"]["rules"]["nonKeto"] == 1
    assert sum(sum(row.values()) for row in s["dishes"].values()) == 2
    assert s["unclassified"] == 3
    assert s["rules_reasons"] == {**dict.fromkeys(RULES_REASONS, 0), "timeout": 1}
    assert s["keton"]["fallbacks"] == {
        **dict.fromkeys(FALLBACK_CAUSES, 0),
        "inference_error": 1,
    }
    assert (s["keton"]["dishes"], s["keton"]["unsure"]) == (4, 1)
    assert (s["keton"]["not_a_dish"], s["keton"]["invalid_input"]) == (2, 1)


@pytest.mark.parametrize(
    ("seconds", "bucket"),
    [
        (0.0, "0.25"),
        (0.25, "0.25"),
        (0.2500001, "0.5"),
        (0.5, "0.5"),
        (1.0, "1"),
        (1.01, "2.5"),
        (2.5, "2.5"),
        (5.0, "5"),
        (10.0, "10"),
        (30.0, "30"),
        (30.001, "+Inf"),
        (600.0, "+Inf"),
    ],
)
def test_a_time_lands_in_the_first_bucket_it_does_not_exceed(
    seconds: float, bucket: str
) -> None:
    counters = Metrics()
    counters.observe_inference(seconds)

    histogram = counters.snapshot()["keton"]["inference_seconds"]
    assert histogram["buckets"] == {**dict.fromkeys(_BUCKETS, 0), bucket: 1}
    assert histogram["count"] == 1
    assert histogram["sum"] == pytest.approx(seconds)


@pytest.mark.parametrize("seconds", [-0.1, math.nan, math.inf])
def test_a_time_that_is_no_duration_is_dropped(seconds: float) -> None:
    counters = Metrics()
    counters.observe_inference(seconds)
    assert counters.snapshot()["keton"]["inference_seconds"]["count"] == 0


def test_the_histogram_sums_its_observations() -> None:
    counters = Metrics()
    for seconds in (0.1, 0.3, 4.0):
        counters.observe_inference(seconds)

    histogram = counters.snapshot()["keton"]["inference_seconds"]
    assert histogram["count"] == 3
    assert histogram["sum"] == pytest.approx(4.4)
    assert sum(histogram["buckets"].values()) == 3


# --- the prediction log's counter (#553) ------------------------------------


def test_the_prediction_log_block_counts_each_outcome() -> None:
    counters = Metrics()
    first = datetime(2026, 12, 2, 9, 0, tzinfo=UTC)
    # Another zone: the snapshot reads it back in UTC.
    later = datetime.fromisoformat("2026-12-02T11:30:00+02:00")
    counters.mark_log_configured()
    counters.count_log_batch("written", records=3, at=first)
    counters.count_log_batch("written", records=2, at=later)
    counters.count_log_batch("written", records=-4)  # no time, no negative
    counters.count_log_batch("dropped", records=9)  # records only when written
    counters.count_log_batch("failed")
    counters.count_log_batch("failed")
    counters.count_log_batch("skipped_source")

    assert counters.snapshot()["prediction_log"] == {
        "configured": True,
        "written_records": 5,
        "written_batches": 3,
        "dropped_batches": 1,
        "failed_batches": 2,
        "skipped_source_batches": 1,
        "last_written_at": "2026-12-02T09:30:00+00:00",
    }


def test_the_prediction_log_block_is_a_copy() -> None:
    counters = Metrics()
    counters.snapshot()["prediction_log"]["written_batches"] = 99

    assert counters.snapshot()["prediction_log"] == _LOG_ZERO


# --- counting in classify ---------------------------------------------------


class UnsureRuntime(FakeRuntime):
    """``FakeRuntime``, except that a text naming "steak" is a green under
    a yellow rule code, which the green guard makes ``unsure``."""

    @staticmethod
    def _colour_and_rule(text: str) -> tuple[str, str]:
        if "steak" in text.lower():
            return "orderAsIs", "Y1"
        return FakeRuntime._colour_and_rule(text)


def _snapshot(context: classify.ClassifyContext) -> dict[str, Any]:
    return context.metrics.snapshot()


def test_a_fresh_keton_answer_is_counted_dish_by_dish(db: Engine) -> None:
    context = _context(db, keton=UnsureRuntime())
    menu = _menu_of(
        "website",
        [
            ("Mains", [("d1", "Steak"), ("d2", "Pasta"), ("d3", "Napkin")]),
            (" ", [("d4", "Bread")]),  # does not validate: the rule engine
        ],
    )

    _run(menu, context)

    s = _snapshot(context)
    assert s["menus"]["keton"]["website"] == 1
    assert s["dishes"]["keton"] == {"orderAsIs": 0, "modifiable": 1, "nonKeto": 1}
    assert sum(s["dishes"]["rules"].values()) == 1
    assert set(s["dishes"]) == {"keton", "rules"}
    keton = s["keton"]
    assert (keton["dishes"], keton["unsure"]) == (2, 1)
    assert (keton["not_a_dish"], keton["invalid_input"]) == (1, 1)
    assert keton["inference_seconds"]["count"] == 1
    assert keton["fallbacks"] == dict.fromkeys(FALLBACK_CAUSES, 0)
    assert s["rules_reasons"] == dict.fromkeys(RULES_REASONS, 0)


def test_a_keton_cache_hit_counts_dishes_but_no_inference(db: Engine) -> None:
    context = _context(db, keton=FakeRuntime())

    _run(_menu(), context)
    _run(_menu(), context)

    s = _snapshot(context)
    assert s["menus"]["keton"]["website"] == 1
    assert s["menus"]["cache_hit"]["website"] == 1
    assert sum(s["dishes"]["keton"].values()) == 4
    assert s["keton"]["dishes"] == 2  # the fresh answer's only
    assert s["keton"]["inference_seconds"]["count"] == 1


def _fallbacks(context: classify.ClassifyContext) -> dict[str, int]:
    found: dict[str, int] = _snapshot(context)["keton"]["fallbacks"]
    return {cause: n for cause, n in found.items() if n}


def test_each_fallback_from_keton_is_counted_by_cause(
    db: Engine, monkeypatch: pytest.MonkeyPatch
) -> None:
    website_only = _settings(KETON_SOURCES="website")
    unlisted = _context(db, keton=FakeRuntime(), settings=website_only)
    _run(_menu("scan"), unlisted)
    assert _fallbacks(unlisted) == {"source_not_listed": 1}

    no_bundle = _context(db, keton=NO_BUNDLE)
    _run(_menu(), no_bundle)
    assert _fallbacks(no_bundle) == {"no_bundle": 1}

    no_converter = _context(
        db, keton=FakeRuntime(), settings=_settings(KETON_SOURCES="website,tabit")
    )
    _run(_menu("tabit"), no_converter)
    assert _fallbacks(no_converter) == {"no_converter": 1}

    limited = _context(
        db, keton=FakeRuntime(), keton_limiter=RateLimiter(per_minute=0, per_day=0)
    )
    _run(_menu(), limited)
    assert _fallbacks(limited) == {"rate_limited": 1}

    invalid = _context(db, keton=FakeRuntime())
    _run(_menu_of("website", [(" ", [("d0", "Bread")])]), invalid)
    assert _fallbacks(invalid) == {"invalid_input": 1}

    failing = _context(db, keton=FakeRuntime(error=RuntimeError("boom")))
    _run(_menu(dishes=(("d9", "Other dish"),)), failing)
    assert _fallbacks(failing) == {"inference_error": 1}

    real = keton_classify.compose_menu

    def broken(*args: Any, **kwargs: Any) -> Any:
        composed = real(*args, **kwargs)
        bad = composed.dishes[0].model_copy(update={"modification": None})
        return composed.model_copy(update={"dishes": [bad, *composed.dishes[1:]]})

    monkeypatch.setattr(keton_classify, "compose_menu", broken)
    unvalidated = _context(db, keton=FakeRuntime())
    _run(_menu(dishes=(("d8", "Third dish"),)), unvalidated)
    assert _fallbacks(unvalidated) == {"invalid_analysis": 1}


def test_a_queue_timeout_and_dishes_past_the_cap_are_counted(db: Engine) -> None:
    # #552. Unit level: the cause and the counter take their own label.
    counters = Metrics()
    counters.count_keton_fallback("queue_timeout")
    counters.count_keton_answer(
        dishes=1, unsure=0, not_a_dish=0, invalid_input=0, over_max_dishes=4
    )
    counters.count_keton_answer(dishes=1, unsure=0, not_a_dish=0, invalid_input=0)
    keton = counters.snapshot()["keton"]
    assert keton["fallbacks"]["queue_timeout"] == 1
    assert (keton["over_max_dishes"], keton["dishes"]) == (4, 2)

    # In classify: the slot is held and no time is left.
    late = _settings().model_copy(update={"KETON_DEADLINE_SECONDS": 0})
    context = _context(db, keton=FakeRuntime(), settings=late)

    async def run() -> None:
        await context.keton_slots.acquire()
        await classify.classify(_menu(), _OPTIONS, context, now=_NOW)

    asyncio.run(run())

    assert _fallbacks(context) == {"queue_timeout": 1}
    s = _snapshot(context)
    assert s["menus"]["rules"]["website"] == 1
    assert s["rules_reasons"]["timeout"] == 1

    capped = _context(db, keton=FakeRuntime(), settings=_settings(KETON_MAX_DISHES=1))
    _run(_menu(dishes=(("d7", "Steak"), ("d8", "Fish"), ("d9", "Salad"))), capped)
    keton = _snapshot(capped)["keton"]
    assert (keton["dishes"], keton["over_max_dishes"]) == (1, 2)
    assert sum(_snapshot(capped)["dishes"]["rules"].values()) == 2
    assert _fallbacks(capped) == {}


def test_a_misaligned_converter_is_an_invalid_input_fallback(
    db: Engine, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(
        keton_classify,
        "converter_for",
        lambda source: lambda menu: website.dish_inputs(menu)[1:],
    )
    context = _context(db, keton=FakeRuntime())

    _run(_menu(), context)

    assert _fallbacks(context) == {"invalid_input": 1}
    s = _snapshot(context)
    assert s["menus"]["rules"]["website"] == 1
    assert s["rules_reasons"]["badResponse"] == 1
    assert sum(s["dishes"]["rules"].values()) == 2


def test_the_kill_switch_counts_a_rules_not_configured_answer(
    db: Engine,
) -> None:
    context = _context(
        db, keton=FakeRuntime(), settings=_settings(CLASSIFIER_ENGINE="off")
    )

    _run(_menu(), context)

    s = _snapshot(context)
    assert s["menus"]["rules"]["website"] == 1
    assert s["rules_reasons"] == {
        **dict.fromkeys(RULES_REASONS, 0),
        "notConfigured": 1,
    }
    assert set(s["menus"]) == {"cache_hit", "keton", "rules"}
    assert _fallbacks(context) == {}  # not a fall from Keton


def test_an_empty_menu_is_not_counted(db: Engine) -> None:
    context = _context(db, keton=FakeRuntime())
    empty = _menu_of("website", [])
    assert asyncio.run(classify.classify(empty, _OPTIONS, context, now=_NOW)) is None

    assert _zero(_snapshot(context))


def test_an_empty_keton_bucket_is_counted_as_a_rules_answer(db: Engine) -> None:
    """Never a refused request since #557: a rules answer like any other."""
    context = _context(
        db, keton=FakeRuntime(), keton_limiter=RateLimiter(per_minute=0, per_day=0)
    )

    _run(_menu(), context)

    s = _snapshot(context)
    assert s["menus"]["rules"]["website"] == 1
    assert s["rules_reasons"]["rateLimited"] == 1
    assert _fallbacks(context) == {"rate_limited": 1}


def test_a_counting_failure_never_fails_the_answer(
    db: Engine, monkeypatch: pytest.MonkeyPatch
) -> None:
    context = _context(db, keton=FakeRuntime())

    def broken(*args: object) -> None:
        raise RuntimeError("counter fell over")

    monkeypatch.setattr(context.metrics, "count_menu", broken)

    result = _run(_menu(), context)

    assert result.cache == "miss"


def test_concurrent_answers_are_all_counted(tmp_path: Path) -> None:
    # A file database: the shared in-memory one is one connection, which
    # concurrent cache writes from worker threads would share.
    file_db = build_engine(Settings(DATABASE_URL=f"sqlite:///{tmp_path / 'm.db'}"))
    Base.metadata.create_all(file_db)
    context = _context(file_db, keton=FakeRuntime(delay=0.01), slots=3)
    menus = [_menu(dishes=((f"d{i}", f"Dish number {i}"),)) for i in range(12)]

    async def run() -> None:
        await asyncio.gather(
            *(classify.classify(menu, _OPTIONS, context, now=_NOW) for menu in menus)
        )

    try:
        asyncio.run(run())
    finally:
        file_db.dispose()

    s = _snapshot(context)
    assert s["menus"]["keton"]["website"] == 12
    assert s["keton"]["dishes"] == 12
    assert s["keton"]["inference_seconds"]["count"] == 12


def test_the_facts_counters_drop_what_is_not_a_label() -> None:
    metrics = Metrics()
    metrics.count_facts_answer("miss", read=3, unread=1)
    metrics.count_facts_answer("Secret Bistro", read=5, unread=5)
    metrics.count_facts_refusal("budgetSpent")
    metrics.count_facts_refusal("סטייק")
    metrics.count_facts_request("busy")
    metrics.count_facts_request("a key")
    metrics.count_facts_near_cap()

    counted = metrics.snapshot()["facts"]
    assert counted["answers"] == {"hit": 0, "miss": 1}
    assert counted["dishes"] == {"read": 3, "unread": 1}
    assert sum(counted["refusals"].values()) == 1
    assert sum(counted["requests"].values()) == 1
    assert counted["near_cap"] == 1
