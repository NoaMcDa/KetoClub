"""Tests for the Keton path of ``app.services.classify`` (#527), over a fake
runtime: no bundle, no ONNX Runtime, no network.

Every test that could reach Gemini replaces ``gemini.complete`` with a
recorder, so "Gemini was never called" is an assertion, not a hope.
"""

import asyncio
import hashlib
import logging
import threading
import time
from collections.abc import Iterator, Sequence
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any, cast

import httpx
import numpy as np
import pytest
from pydantic import ValidationError
from sqlalchemy import Engine, func, select
from sqlalchemy.orm import Session

from app.config import Settings
from app.db import build_engine
from app.errors import BackendError
from app.keto.heuristic import classify_heuristic
from app.keto.models import (
    AnalysisOptionsSnapshot,
    LlmEngine,
    Menu,
    MenuAnalysed,
    ModelEngine,
    RulesEngine,
    to_json,
)
from app.keto.parser import SCHEMA_VERSION
from app.keto.vocabulary import VOCABULARY_PATH
from app.model import copy_fingerprint
from app.model.decision import read_card
from app.model.runtime_state import NO_BUNDLE, ModelReady, ModelState
from app.model.sources import wolt
from app.model.word_bank import BANK_PATH
from app.models import AnalysisCache, Base
from app.services import analysis_cache, classify, gemini, keton_classify
from app.services.classify import Classified, ClassifyContext
from app.services.rate_limit import RateLimiter
from tests.analysis_support import database_text
from tests.keton_bundle import example_card

_NOW = datetime(2026, 12, 1, 12, 0, 0, tzinfo=UTC)
_OPTIONS = AnalysisOptionsSnapshot(net_carb_limit_grams=6, dietary_constraints=[])
_INSTALL_ID = "0123456789abcdef0123456789abcdef"
_KEY = "test-gemini-key-that-keton-must-never-need"


class FakeRuntime:
    """Stands in for ``KetonRuntime``: logits from the text, no graph.

    A text naming "pasta" is ``nonKeto`` under ``R1``, one naming "napkin"
    is ``notADish``, any other ``modifiable`` under ``Y1``.
    """

    def __init__(
        self,
        version: str = "0.4",
        *,
        error: Exception | None = None,
        delay: float = 0.0,
        barrier: threading.Barrier | None = None,
    ) -> None:
        self.version = version
        self.card_settings = read_card(example_card())
        self.error = error
        self.delay = delay
        self.barrier = barrier
        self.calls: list[list[str]] = []
        self.running = 0
        self.most_at_once = 0
        self._lock = threading.Lock()

    @staticmethod
    def _colour_and_rule(text: str) -> tuple[str, str]:
        if "pasta" in text.lower():
            return "nonKeto", "R1"
        if "napkin" in text.lower():
            return "notADish", "Y1"
        return "modifiable", "Y1"

    def infer(self, texts: Sequence[str]) -> dict[str, Any]:
        with self._lock:
            self.running += 1
            self.most_at_once = max(self.most_at_once, self.running)
        try:
            if self.barrier is not None:
                # Every party must be inside infer at once to pass.
                self.barrier.wait()
            if self.delay:
                time.sleep(self.delay)
            self.calls.append(list(texts))
            if self.error is not None:
                raise self.error
            s = self.card_settings
            n = len(texts)
            colour = np.full((n, len(s.colour_labels)), -20.0, np.float32)
            rule = np.full((n, len(s.rule_labels)), -20.0, np.float32)
            for i, text in enumerate(texts):
                wanted, code = self._colour_and_rule(text)
                colour[i, s.colour_labels.index(wanted)] = 20.0
                rule[i, s.rule_labels.index(code)] = 20.0
            return {
                "colour": colour,
                "rule": rule,
                "type": np.zeros((n, len(s.type_labels)), np.float32),
                "facts": np.full((n, len(s.fact_names)), -20.0, np.float32),
                "flags": np.full((n, len(s.flag_names)), -20.0, np.float32),
            }
        finally:
            with self._lock:
                self.running -= 1


class GeminiRecorder:
    """Replaces ``gemini.complete``: counts every call and fails it."""

    def __init__(self) -> None:
        self.calls = 0

    async def __call__(self, *args: object, **kwargs: object) -> object:
        self.calls += 1
        raise BackendError(502, "offline")


@pytest.fixture
def db() -> Iterator[Engine]:
    built = build_engine(Settings(DATABASE_URL="sqlite:///:memory:"))
    Base.metadata.create_all(built)
    yield built
    built.dispose()


@pytest.fixture
def file_db(tmp_path: Path) -> Iterator[Engine]:
    """A file database, for the tests that classify menus at once: the
    in-memory one is a single shared connection (``StaticPool``), and two
    worker threads writing the analysis cache through it at the same moment
    fail with "cannot start a transaction within a transaction" (#532)."""
    built = build_engine(Settings(DATABASE_URL=f"sqlite:///{tmp_path / 'k.db'}"))
    Base.metadata.create_all(built)
    yield built
    built.dispose()


@pytest.fixture
def gemini_calls(monkeypatch: pytest.MonkeyPatch) -> GeminiRecorder:
    recorder = GeminiRecorder()
    monkeypatch.setattr(gemini, "complete", recorder)
    return recorder


def _settings(**overrides: object) -> Settings:
    """Keton selected, and a Gemini key set that the Keton path must ignore."""
    fields: dict[str, object] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "GEMINI_API_KEY": _KEY,
        "CLASSIFIER_ENGINE": "keton",
    }
    fields.update(overrides)
    return Settings(**fields)  # type: ignore[arg-type]


def _context(
    db: Engine,
    *,
    keton: ModelState | FakeRuntime,
    settings: Settings | None = None,
    analysis_limiter: RateLimiter | None = None,
    keton_limiter: RateLimiter | None = None,
    slots: int = 1,
) -> ClassifyContext:
    state = ModelReady(cast(Any, keton)) if isinstance(keton, FakeRuntime) else keton
    roomy = RateLimiter(per_minute=100, per_day=1000)
    return ClassifyContext(
        settings=settings or _settings(),
        engine=db,
        http_client=cast(httpx.AsyncClient, None),
        limiter=roomy if analysis_limiter is None else analysis_limiter,
        install_id=_INSTALL_ID,
        keton=state,
        keton_limiter=roomy if keton_limiter is None else keton_limiter,
        keton_slots=asyncio.Semaphore(slots),
    )


def _dish(dish_id: str, name: str) -> dict[str, object]:
    return {"id": dish_id, "name": name, "price": 50, "options": []}


def _menu_of(source: str, categories: Sequence[tuple[str, Sequence[Any]]]) -> Menu:
    """A menu of ``(heading, [(id, name), ...])``. A heading of one space is
    a valid ``Menu`` but no valid Keton input (#544: a category must hold a
    non-whitespace character), which is how these tests make a dish whose
    input does not validate."""
    return Menu.model_validate(
        {
            "venueRef": {"source": source, "platformId": "venue-1"},
            "currency": "ILS",
            "fetchedAt": "2026-12-01T12:00:00.000Z",
            "categories": [
                {
                    "id": f"c{i}",
                    "name": heading,
                    "dishes": [_dish(*dish) for dish in dishes],
                }
                for i, (heading, dishes) in enumerate(categories)
            ],
        }
    )


def _menu(
    source: str = "wolt",
    *,
    dishes: Sequence[tuple[str, str]] = (
        ("d1", "Steak with fries"),
        ("d2", "Pasta carbonara"),
    ),
) -> Menu:
    return _menu_of(source, [("Mains", dishes)])


def _run(
    menu: Menu,
    context: ClassifyContext,
    *,
    options: AnalysisOptionsSnapshot = _OPTIONS,
    when_rate_limited: classify.WhenRateLimited = "refuse",
    now: datetime = _NOW,
) -> Classified:
    result = asyncio.run(
        classify.classify(
            menu, options, context, when_rate_limited=when_rate_limited, now=now
        )
    )
    assert result is not None
    return result


def _rows(db: Engine) -> int:
    with Session(db) as session:
        return session.scalar(select(func.count()).select_from(AnalysisCache)) or 0


def _verdicts(analysis: MenuAnalysed) -> dict[str, str]:
    return {dish.dish_id: dish.verdict for dish in analysis.dishes}


_KETON_04 = ModelEngine(model="keton", version="0.4")


# --- the setting ------------------------------------------------------------


def test_the_setting_accepts_off_and_keton_and_defaults_to_off() -> None:
    assert Settings().CLASSIFIER_ENGINE == "off"
    assert Settings(CLASSIFIER_ENGINE="keton").keton_selected is True
    assert Settings(CLASSIFIER_ENGINE="off").keton_selected is False


@pytest.mark.parametrize("value", ["on", "gemini", "KETON", ""])
def test_any_other_value_fails_at_startup(
    value: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setenv("CLASSIFIER_ENGINE", value)
    with pytest.raises(ValidationError):
        Settings()


def test_at_least_one_inference_slot_is_required() -> None:
    with pytest.raises(ValidationError):
        Settings(MODEL_MAX_CONCURRENT_INFERENCES=0)


def test_off_takes_the_gemini_path_even_with_a_bundle_loaded(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime()
    context = _context(db, keton=runtime, settings=_settings(CLASSIFIER_ENGINE="off"))

    result = _run(_menu(), context)

    assert gemini_calls.calls == 1
    assert runtime.calls == []
    assert result.analysis.engine == RulesEngine(reason="offline")


def test_keton_with_no_bundle_answers_with_rules_and_never_gemini(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    result = _run(_menu(), _context(db, keton=NO_BUNDLE))

    assert gemini_calls.calls == 0
    assert result.analysis.engine == RulesEngine(reason="notConfigured")


# --- the Keton analysis -----------------------------------------------------


def test_a_keton_analysis_carries_the_stamp_options_and_schema(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime("0.4")
    options = AnalysisOptionsSnapshot(net_carb_limit_grams=12, dietary_constraints=[])

    result = _run(_menu(), _context(db, keton=runtime), options=options)

    analysis = result.analysis
    assert result.cache == "miss"
    assert analysis.engine == _KETON_04
    assert analysis.options == options
    assert analysis.schema_version == SCHEMA_VERSION
    assert analysis.analysed_at == "2026-12-01T12:00:00.000Z"
    assert _verdicts(analysis) == {"d1": "modifiable", "d2": "nonKeto"}
    assert [dish.rule_code for dish in analysis.dishes] == ["Y1", "R1"]
    assert gemini_calls.calls == 0
    assert len(runtime.calls) == 1
    assert MenuAnalysed.model_validate(to_json(analysis)) == analysis


def test_the_options_change_no_keton_verdict(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime()
    strict = AnalysisOptionsSnapshot(net_carb_limit_grams=1, dietary_constraints=[])

    plain = _run(_menu(), _context(db, keton=runtime))
    tight = _run(_menu(), _context(db, keton=runtime), options=strict)

    assert to_json(plain.analysis)["dishes"] == to_json(tight.analysis)["dishes"]
    assert tight.analysis.options == strict
    assert tight.cache == "miss"  # other options are another cache row
    assert _rows(db) == 2


def test_a_not_a_dish_is_left_out_of_the_verdicts(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    menu = _menu(dishes=(("d1", "Steak"), ("d3", "Napkin service")))

    result = _run(menu, _context(db, keton=FakeRuntime()))

    assert [dish.dish_id for dish in result.analysis.dishes] == ["d1"]
    assert result.analysis.engine == _KETON_04


def test_one_invalid_dish_takes_the_rule_engines_verdict(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime()
    menu = _menu_of(
        "wolt",
        [
            ("Mains", [("d1", "Steak with fries"), ("d2", "Pasta carbonara")]),
            (" ", [("d9", "Pasta bolognese")]),
        ],
    )

    result = _run(menu, _context(db, keton=runtime))

    analysis = result.analysis
    assert analysis.engine == _KETON_04
    assert [dish.dish_id for dish in analysis.dishes] == ["d1", "d2", "d9"]
    rules = classify_heuristic(menu, _OPTIONS, analysed_at=analysis.analysed_at)
    assert to_json(analysis.dishes[2]) == to_json(rules.dishes[2])
    assert analysis.dishes[2].rule_code is None
    assert len(runtime.calls[0]) == 2  # only the valid dishes went to Keton
    assert result.cache == "miss"


def test_the_invalid_dish_keeps_its_place_in_menu_order(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    menu = _menu_of(
        "wolt",
        [
            (" ", [("d0", "Bread")]),
            ("Mains", [("d1", "Steak"), ("d2", "Napkin"), ("d3", "Pasta")]),
        ],
    )

    result = _run(menu, _context(db, keton=FakeRuntime()))

    assert [dish.dish_id for dish in result.analysis.dishes] == ["d0", "d1", "d3"]
    assert [dish.rule_code for dish in result.analysis.dishes] == [None, "Y1", "R1"]


# --- the cache --------------------------------------------------------------


def test_a_hit_spends_no_bucket_and_runs_no_inference(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime()
    first = _run(_menu(), _context(db, keton=runtime))
    spent = RateLimiter(per_minute=0, per_day=0)

    second = _run(_menu(), _context(db, keton=runtime, keton_limiter=spent))

    assert first.cache == "miss"
    assert second.cache == "hit"
    assert second.analysis == first.analysis
    assert len(runtime.calls) == 1
    assert gemini_calls.calls == 0


def test_the_key_names_keton_and_the_bundle_version(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    menu = _menu()
    _run(menu, _context(db, keton=FakeRuntime("0.4")))

    def key(model: str) -> str:
        return analysis_cache.cache_key(
            menu, model=model, schema_version=SCHEMA_VERSION, options=_OPTIONS
        )

    model = f"keton-0.4+{copy_fingerprint.copy_fingerprint()}"
    stored = analysis_cache.read_cached(db, key(model), 604800, _NOW)
    assert keton_classify.cache_model("0.4") == model
    assert stored is not None
    assert stored.engine == _KETON_04
    gemini_model = _settings().GEMINI_MODEL
    assert analysis_cache.read_cached(db, key(gemini_model), 604800, _NOW) is None
    # The key before #551, with no copy fingerprint, holds nothing either.
    assert analysis_cache.read_cached(db, key("keton-0.4"), 604800, _NOW) is None


def test_a_new_bundle_version_misses_the_old_rows(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    _run(_menu(), _context(db, keton=FakeRuntime("0.4")))
    newer = FakeRuntime("0.5")

    result = _run(_menu(), _context(db, keton=newer))

    assert result.cache == "miss"
    assert result.analysis.engine == ModelEngine(model="keton", version="0.5")
    assert len(newer.calls) == 1
    assert _rows(db) == 2


_COPY_A = "aaaaaaaaaaaa"
_COPY_B = "bbbbbbbbbbbb"


def test_two_copy_fingerprints_give_the_same_menu_two_keys(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    menu = _menu()

    def key_under(fingerprint: str) -> str:
        monkeypatch.setattr(copy_fingerprint, "COPY_FINGERPRINT", fingerprint)
        return analysis_cache.cache_key(
            menu,
            model=keton_classify.cache_model("0.4"),
            schema_version=SCHEMA_VERSION,
            options=_OPTIONS,
        )

    assert key_under(_COPY_A) != key_under(_COPY_B)
    assert key_under(_COPY_A) == key_under(_COPY_A)
    assert keton_classify.cache_model("0.4") == f"keton-0.4+{_COPY_A}"


def test_a_row_written_under_one_copy_is_a_miss_under_another(
    db: Engine, gemini_calls: GeminiRecorder, monkeypatch: pytest.MonkeyPatch
) -> None:
    runtime = FakeRuntime()
    monkeypatch.setattr(copy_fingerprint, "COPY_FINGERPRINT", _COPY_A)
    written = _run(_menu(), _context(db, keton=runtime))
    again = _run(_menu(), _context(db, keton=runtime))

    monkeypatch.setattr(copy_fingerprint, "COPY_FINGERPRINT", _COPY_B)
    new_copy = _run(_menu(), _context(db, keton=runtime))

    assert (written.cache, again.cache, new_copy.cache) == ("miss", "hit", "miss")
    assert len(runtime.calls) == 2
    assert _rows(db) == 2
    # The engine stamp names the bundle version only, whatever the copy.
    assert new_copy.analysis.engine == _KETON_04
    assert gemini_calls.calls == 0


def test_the_copy_fingerprint_is_the_same_across_two_calls() -> None:
    first = copy_fingerprint.copy_fingerprint()

    assert copy_fingerprint.copy_fingerprint() == first
    assert keton_classify.cache_model("0.4") == keton_classify.cache_model("0.4")
    assert len(first) == 12
    assert set(first) <= set("0123456789abcdef")


def test_the_fingerprint_is_the_packaged_vocabulary_then_the_word_bank() -> None:
    vocabulary = VOCABULARY_PATH.read_bytes()
    bank = BANK_PATH.read_bytes()
    expected = hashlib.sha256(vocabulary + bank).hexdigest()[:12]

    assert copy_fingerprint.copy_fingerprint() == expected
    assert copy_fingerprint.fingerprint_of(vocabulary, bank) == expected


def test_the_fingerprint_changes_with_either_file_and_with_nothing_else() -> None:
    vocabulary = VOCABULARY_PATH.read_bytes()
    bank = BANK_PATH.read_bytes()
    packaged = copy_fingerprint.fingerprint_of(vocabulary, bank)

    assert copy_fingerprint.fingerprint_of(vocabulary, bank) == packaged
    assert copy_fingerprint.fingerprint_of(vocabulary + b"\n", bank) != packaged
    assert copy_fingerprint.fingerprint_of(vocabulary, bank + b"\n") != packaged


def test_a_row_of_another_engine_is_never_served_on_the_keton_path(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    menu = _menu()
    key = analysis_cache.cache_key(
        menu,
        model=keton_classify.cache_model("0.4"),
        schema_version=SCHEMA_VERSION,
        options=_OPTIONS,
    )
    planted = classify.rules_analysis(menu, _OPTIONS, "offline", now=_NOW).model_copy(
        update={"engine": LlmEngine(model="keton-0.4")}
    )
    analysis_cache.write_cached(db, key, planted, _NOW)

    result = _run(menu, _context(db, keton=FakeRuntime("0.4")))

    assert result.cache == "miss"
    assert result.analysis.engine == _KETON_04


def test_an_expired_row_is_a_miss(db: Engine, gemini_calls: GeminiRecorder) -> None:
    runtime = FakeRuntime()
    _run(_menu(), _context(db, keton=runtime))

    later = _NOW + timedelta(seconds=_settings().ANALYSIS_CACHE_TTL_SECONDS + 1)
    result = _run(_menu(), _context(db, keton=runtime), now=later)

    assert result.cache == "miss"
    assert len(runtime.calls) == 2


# --- the buckets ------------------------------------------------------------


def test_keton_never_spends_the_analysis_bucket(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    empty = RateLimiter(per_minute=0, per_day=0)

    result = _run(_menu(), _context(db, keton=FakeRuntime(), analysis_limiter=empty))

    assert result.analysis.engine == _KETON_04


def test_keton_spends_its_own_bucket_once_per_inference(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    bucket = RateLimiter(per_minute=1, per_day=10)
    analysis_bucket = RateLimiter(per_minute=100, per_day=1000)
    runtime = FakeRuntime()

    _run(
        _menu(),
        _context(
            db, keton=runtime, keton_limiter=bucket, analysis_limiter=analysis_bucket
        ),
    )
    other = _menu(dishes=(("d5", "Grilled fish"),))
    with pytest.raises(BackendError) as raised:
        _run(other, _context(db, keton=runtime, keton_limiter=bucket))

    assert raised.value.status_code == 429
    assert raised.value.reason == "rateLimited"
    assert len(runtime.calls) == 1
    # The analysis bucket still holds every request it had.
    assert all(analysis_bucket.allow(_INSTALL_ID) for _ in range(100))


def test_an_empty_keton_bucket_is_the_rules_rate_limited_when_asked(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime()
    empty = RateLimiter(per_minute=0, per_day=0)

    result = _run(
        _menu(),
        _context(db, keton=runtime, keton_limiter=empty),
        when_rate_limited="rules",
    )

    assert result.analysis.engine == RulesEngine(reason="rateLimited")
    assert result.cache == "bypass"
    assert runtime.calls == []
    assert gemini_calls.calls == 0
    assert _rows(db) == 0


# --- the rules reasons ------------------------------------------------------


@pytest.mark.parametrize("source", ["tenbis", "scan", "website"])
def test_a_source_not_on_the_default_list_is_the_rules_not_configured(
    source: str, db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime()

    result = _run(_menu(source), _context(db, keton=runtime))

    assert result.analysis.engine == RulesEngine(reason="notConfigured")
    assert result.cache == "bypass"
    assert runtime.calls == []
    assert gemini_calls.calls == 0
    assert _rows(db) == 0


def test_a_listed_source_with_no_converter_is_the_rules_not_configured(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    settings = _settings(KETON_SOURCES="wolt,tabit")

    result = _run(_menu("tabit"), _context(db, keton=FakeRuntime(), settings=settings))

    assert result.analysis.engine == RulesEngine(reason="notConfigured")
    assert gemini_calls.calls == 0


def test_the_default_allow_list_admits_wolt_only() -> None:
    settings = _settings()
    assert keton_classify.keton_reads("wolt", settings) is True
    for source in ("tenbis", "tabit", "ontopo", "scan", "website"):
        assert keton_classify.keton_reads(source, settings) is False


def test_the_allow_list_is_the_setting() -> None:
    settings = _settings(KETON_SOURCES="tenbis, scan")
    assert keton_classify.keton_reads("tenbis", settings) is True
    assert keton_classify.keton_reads("scan", settings) is True
    assert keton_classify.keton_reads("wolt", settings) is False


def test_a_direct_call_for_an_unlisted_source_is_the_rules_not_configured(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime()
    result = asyncio.run(
        keton_classify.classify_with_keton(
            _menu("tenbis"),
            _OPTIONS,
            _context(db, keton=runtime),
            when_rate_limited="refuse",
            now=_NOW,
        )
    )

    assert result.analysis.engine == RulesEngine(reason="notConfigured")
    assert runtime.calls == []
    assert gemini_calls.calls == 0


def test_a_direct_call_without_a_bundle_is_the_rules_not_configured(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    result = asyncio.run(
        keton_classify.classify_with_keton(
            _menu(),
            _OPTIONS,
            _context(db, keton=NO_BUNDLE),
            when_rate_limited="refuse",
            now=_NOW,
        )
    )

    assert result.analysis.engine == RulesEngine(reason="notConfigured")
    assert gemini_calls.calls == 0


def test_a_failing_keton_with_a_gemini_key_never_calls_gemini(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime(error=RuntimeError("onnxruntime fell over"))
    context = _context(db, keton=runtime)

    result = _run(_menu(), context)

    assert context.settings.llm_configured is True
    assert result.analysis.engine == RulesEngine(reason="badResponse")
    assert result.cache == "bypass"
    assert gemini_calls.calls == 0
    assert _rows(db) == 0


def test_a_menu_with_no_valid_dish_is_the_rules_bad_response(
    db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime()
    menu = _menu_of("wolt", [(" ", [("d0", "Bread")])])

    result = _run(menu, _context(db, keton=runtime))

    assert result.analysis.engine == RulesEngine(reason="badResponse")
    assert runtime.calls == []
    assert gemini_calls.calls == 0


def test_a_converter_that_loses_a_dish_is_the_rules_bad_response(
    db: Engine, gemini_calls: GeminiRecorder, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(
        keton_classify,
        "converter_for",
        lambda source: lambda menu: wolt.dish_inputs(menu)[1:],
    )

    result = _run(_menu(), _context(db, keton=FakeRuntime()))

    assert result.analysis.engine == RulesEngine(reason="badResponse")


def test_an_analysis_that_does_not_validate_is_the_rules_bad_response(
    db: Engine, gemini_calls: GeminiRecorder, monkeypatch: pytest.MonkeyPatch
) -> None:
    real = keton_classify.compose_menu

    def broken(*args: Any, **kwargs: Any) -> MenuAnalysed:
        composed = real(*args, **kwargs)
        # A modifiable dish with no modification breaks AnalysedDish.
        bad = composed.dishes[0].model_copy(update={"modification": None})
        return composed.model_copy(update={"dishes": [bad, *composed.dishes[1:]]})

    monkeypatch.setattr(keton_classify, "compose_menu", broken)

    result = _run(_menu(), _context(db, keton=FakeRuntime()))

    assert result.analysis.engine == RulesEngine(reason="badResponse")
    assert _rows(db) == 0


# --- concurrency ------------------------------------------------------------


def _all_at_once(context: ClassifyContext, count: int) -> list[Classified | None]:
    menus = [_menu(dishes=((f"d{i}", f"Dish number {i}"),)) for i in range(count)]

    async def run() -> list[Classified | None]:
        return await asyncio.gather(
            *(
                classify.classify(
                    menu, _OPTIONS, context, when_rate_limited="refuse", now=_NOW
                )
                for menu in menus
            )
        )

    return asyncio.run(run())


def test_inferences_never_run_more_than_the_slots_allow(
    file_db: Engine, gemini_calls: GeminiRecorder
) -> None:
    runtime = FakeRuntime(delay=0.05)

    results = _all_at_once(_context(file_db, keton=runtime, slots=1), 4)

    assert all(r is not None and r.cache == "miss" for r in results)
    assert len(runtime.calls) == 4
    assert runtime.most_at_once == 1


def test_two_slots_let_two_inferences_overlap(
    file_db: Engine, gemini_calls: GeminiRecorder
) -> None:
    # Each inference waits until the other one is running too: with one
    # slot the barrier would time out and both would be the rules.
    runtime = FakeRuntime(barrier=threading.Barrier(2, timeout=10))

    results = _all_at_once(_context(file_db, keton=runtime, slots=2), 2)

    assert all(r is not None and r.analysis.engine == _KETON_04 for r in results)
    assert runtime.most_at_once == 2


# --- privacy ----------------------------------------------------------------


def test_the_install_id_is_in_no_row_and_no_log_line(
    db: Engine, gemini_calls: GeminiRecorder, caplog: pytest.LogCaptureFixture
) -> None:
    with caplog.at_level(logging.DEBUG):
        _run(_menu(), _context(db, keton=FakeRuntime()))
        _run(_menu(), _context(db, keton=FakeRuntime()))
        _run(_menu("tenbis"), _context(db, keton=FakeRuntime()))
        _run(
            _menu(dishes=(("d7", "Fish"),)),
            _context(db, keton=FakeRuntime(error=RuntimeError("boom Fish"))),
        )

    assert _INSTALL_ID not in caplog.text
    assert _INSTALL_ID not in database_text(db)
    assert "Steak with fries" not in caplog.text
    assert "boom" not in caplog.text
    lines = [r.getMessage() for r in caplog.records if r.name == "ketoclub.classify"]
    assert "classify engine=keton dishes=2 unclassified=0 rules_dishes=0" in lines
    assert any(line.startswith("classify engine=keton cache=hit") for line in lines)
    assert "classify engine=rules reason=notConfigured" in lines
    assert "classify engine=keton inference failed: RuntimeError" in lines
