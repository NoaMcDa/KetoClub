"""Tests for the D25 analysis cache (``app.services.analysis_cache``, #333)
and the pieces of ``app.services.classify`` no route test reaches."""

import hashlib
from datetime import UTC, datetime, timedelta

import pytest

from app.keto.models import (
    ANALYSIS_SCHEMA_VERSION,
    AnalysisOptionsSnapshot,
    Menu,
    MenuAnalysed,
    ModelEngine,
    RulesEngine,
    counts_as_analysis,
)
from app.schemas import known_dietary_constraints
from app.services import analysis_cache, classify
from app.store.documents import InMemoryDocuments
from tests.analysis_support import steak_and_salad_menu
from tests.store_support import read_analysis, write_analysis

_NOW = datetime(2026, 10, 8, 12, 0, 0, tzinfo=UTC)
_OPTIONS = AnalysisOptionsSnapshot(net_carb_limit_grams=6, dietary_constraints=[])
_MODEL = "keton-0.4+0123456789abcdef"
"""A Keton cache key's ``model`` (``keton_classify.cache_model``)."""
_KETON = ModelEngine(model="keton", version="0.4")


@pytest.fixture
def documents() -> InMemoryDocuments:
    return InMemoryDocuments()


def _menu() -> Menu:
    return Menu.model_validate(steak_and_salad_menu())


def _analysis(menu: Menu) -> MenuAnalysed:
    return classify.rules_analysis(
        menu, _OPTIONS, "notConfigured", now=_NOW
    ).model_copy(update={"engine": _KETON})


def _key(menu: Menu, **overrides: object) -> str:
    fields: dict[str, object] = {
        "model": _MODEL,
        "schema_version": ANALYSIS_SCHEMA_VERSION,
        "options": _OPTIONS,
    }
    fields.update(overrides)
    return analysis_cache.cache_key(menu, **fields)  # type: ignore[arg-type]


def test_the_key_reads_every_text_the_classifier_reads() -> None:
    # #464: the key is a digest of the dish text, not the 32-bit fingerprint.
    menu = _menu()
    base = _key(menu)

    def edited(change: str) -> Menu:
        data = menu.model_dump(by_alias=True)
        category = data["categories"][0]
        dish = category["dishes"][0]
        if change == "description":
            dish["description"] = dish["description"] + " zucchini instead"
        elif change == "option":
            dish["options"] = [{"name": "Side", "values": ["Fries"]}]
        elif change == "category":
            category["name"] = category["name"] + " B"
        elif change == "name":
            dish["name"] = dish["name"] + " B"
        elif change == "id":
            dish["id"] = dish["id"] + "-b"
        elif change == "price":
            dish["price"] = dish["price"] + 1
        return Menu.model_validate(data)

    for change in ("description", "option", "category", "name", "id"):
        assert _key(edited(change)) != base, change
    assert _key(edited("price")) == base


def test_the_key_does_not_rest_on_the_fingerprint(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # Were the key built on the fingerprint, a collision would merge these.
    from app.keto import fingerprint

    monkeypatch.setattr(fingerprint, "fingerprint_hex", lambda _menu: "8175a786")
    monkeypatch.setattr(
        analysis_cache, "fingerprint_hex", lambda _menu: "8175a786", raising=False
    )
    menu = _menu()
    data = menu.model_dump(by_alias=True)
    data["categories"][0]["dishes"][0]["description"] = "crafted text 1ujqac0"

    assert _key(Menu.model_validate(data)) != _key(menu)


def test_the_key_is_a_stable_sha256_of_its_five_parts() -> None:
    menu = _menu()
    key = _key(menu)
    assert key == _key(menu)
    assert len(key) == 64 and all(c in "0123456789abcdef" for c in key)
    fragments = sorted(known_dietary_constraints())
    variants = {
        _key(menu, model="other-model"),
        _key(menu, schema_version=ANALYSIS_SCHEMA_VERSION + 1),
        _key(
            menu,
            options=AnalysisOptionsSnapshot(
                net_carb_limit_grams=7, dietary_constraints=[]
            ),
        ),
        _key(
            menu,
            options=AnalysisOptionsSnapshot(
                net_carb_limit_grams=6, dietary_constraints=fragments[:2]
            ),
        ),
        _key(
            menu,
            options=AnalysisOptionsSnapshot(
                net_carb_limit_grams=6, dietary_constraints=fragments[1::-1]
            ),
        ),
    }
    assert key not in variants
    assert len(variants) == 5


def test_no_options_is_the_three_part_key_and_options_the_five_part_one() -> None:
    # #552: Keton's key leaves the options out; the five-part key is kept.
    menu = _menu()
    digest = analysis_cache.menu_digest(menu)

    def sha(material: str) -> str:
        return hashlib.sha256(material.encode("utf-8")).hexdigest()

    version = ANALYSIS_SCHEMA_VERSION
    assert _key(menu) == sha(f"{digest}|{_MODEL}|{version}|6|[]")
    assert _key(menu, options=None) == sha(f"{digest}|{_MODEL}|{version}")
    other = AnalysisOptionsSnapshot(net_carb_limit_grams=20, dietary_constraints=[])
    assert _key(menu, options=None) not in {_key(menu), _key(menu, options=other)}


def test_the_key_follows_dish_text_not_the_venue() -> None:
    menu = _menu()
    elsewhere = menu.model_copy(
        update={
            "venue_ref": menu.venue_ref.model_copy(update={"platform_id": "other"}),
            "fetched_at": "2030-01-01T00:00:00.000Z",
        }
    )
    assert _key(elsewhere) == _key(menu)
    first = menu.categories[0]
    renamed_dish = first.dishes[0].model_copy(update={"name": "Grilled Tuna"})
    changed = menu.model_copy(
        update={
            "categories": [
                first.model_copy(update={"dishes": [renamed_dish, *first.dishes[1:]]})
            ]
        }
    )
    assert _key(changed) != _key(menu)


def test_a_written_analysis_reads_back_whole(documents: InMemoryDocuments) -> None:
    menu = _menu()
    analysis = _analysis(menu)
    write_analysis(documents, "k", analysis, _NOW)
    assert read_analysis(documents, "k", 60, _NOW) == analysis
    assert read_analysis(documents, "absent", 60, _NOW) is None


def test_a_row_past_its_ttl_is_a_miss_and_is_replaced(
    documents: InMemoryDocuments,
) -> None:
    menu = _menu()
    write_analysis(documents, "k", _analysis(menu), _NOW)
    assert read_analysis(documents, "k", 60, _NOW + timedelta(seconds=60))
    assert read_analysis(documents, "k", 60, _NOW + timedelta(seconds=61)) is None
    later = _NOW + timedelta(days=1)
    replacement = _analysis(menu).model_copy(
        update={"engine": ModelEngine(model="keton", version="0.5")}
    )
    write_analysis(documents, "k", replacement, later)
    assert read_analysis(documents, "k", 60, later) == replacement


def test_a_naive_now_is_taken_as_utc(documents: InMemoryDocuments) -> None:
    write_analysis(documents, "k", _analysis(_menu()), _NOW.replace(tzinfo=None))
    assert read_analysis(documents, "k", 1, _NOW) is not None


def test_a_row_that_no_longer_reads_is_a_miss(documents: InMemoryDocuments) -> None:
    _store_row(documents, "k", '{"dishes": "not a list"}')
    assert read_analysis(documents, "k", 60, _NOW) is None


_ROW_WITHOUT_KETON_FIELDS = (
    '{"dishes":[{"dishId":"d1","name":"Steak","verdict":"modifiable",'
    '"why":"Fries side","modification":"Swap the fries for salad",'
    '"hiddenCarbs":[{"source":"marinade",'
    '"certainty":"suspected","waiterQuestion":"Any sugar?"}]}],'
    '"unclassified":[],"engine":{"kind":"model","model":"keton","version":"0.4"},'
    '"analysedAt":"2026-10-08T12:00:00.000Z","options":{"netCarbLimitGrams":6,'
    '"dietaryConstraints":[]},"schemaVersion":1}'
)
"""An analysis row whose dish has none of the optional Keton fields (#514),
as a dish of a Keton analysis the rule engine decided is written."""


def _store_row(documents: InMemoryDocuments, key: str, analysis_json: str) -> None:
    documents.documents[f"analysis_cache/{key}"] = {
        "analysis_json": analysis_json,
        "created_at": _NOW,
        "expires_at": _NOW + timedelta(days=7),
    }


def test_a_row_without_the_keton_fields_still_validates(
    documents: InMemoryDocuments,
) -> None:
    _store_row(documents, "k", _ROW_WITHOUT_KETON_FIELDS)
    analysis = read_analysis(documents, "k", 60, _NOW)
    assert analysis is not None
    assert analysis.engine == _KETON
    dish = analysis.dishes[0]
    assert (dish.rule_code, dish.facts, dish.flags) == (None, None, None)
    assert (dish.confidence, dish.unsure) == (None, None)
    write_analysis(documents, "again", analysis, _NOW)
    row = documents.documents["analysis_cache/again"]
    assert row["analysis_json"] == _ROW_WITHOUT_KETON_FIELDS


_ROW_BEFORE_557 = (
    '{"dishes":[{"dishId":"d1","name":"Steak","verdict":"modifiable",'
    '"why":"Fries side","modification":"Swap the fries for salad",'
    '"netCarbsEstimate":4.0,"hiddenCarbs":[{"source":"marinade",'
    '"certainty":"suspected","waiterQuestion":"Any sugar?"}]}],'
    '"unclassified":[],"engine":{"kind":"llm","model":"gemini-3.5-flash"},'
    '"analysedAt":"2026-10-08T12:00:00.000Z","options":{"netCarbLimitGrams":6,'
    '"dietaryConstraints":[]},"schemaVersion":1}'
)
"""An analysis row exactly as the cache wrote one before #557: an engine
kind this server no longer has, and a dish carrying ``netCarbsEstimate``."""


@pytest.mark.parametrize(
    "row",
    [
        pytest.param(_ROW_BEFORE_557, id="llm-engine-and-carb-estimate"),
        pytest.param(
            _ROW_BEFORE_557.replace(
                '{"kind":"llm","model":"gemini-3.5-flash"}',
                '{"kind":"model","model":"keton","version":"0.4"}',
            ),
            id="carb-estimate-only",
        ),
        pytest.param(
            _ROW_BEFORE_557.replace('"netCarbsEstimate":4.0,', ""),
            id="llm-engine-only",
        ),
    ],
)
def test_a_row_written_before_557_is_a_miss(
    documents: InMemoryDocuments, row: str
) -> None:
    _store_row(documents, "k", row)
    assert read_analysis(documents, "k", 60, _NOW) is None


def test_rules_analysis_is_restamped_like_the_client_router() -> None:
    menu = _menu()
    analysis = classify.rules_analysis(menu, _OPTIONS, "timeout", now=_NOW)
    assert analysis.engine == RulesEngine(reason="timeout")
    assert analysis.options == _OPTIONS
    assert analysis.schema_version == ANALYSIS_SCHEMA_VERSION == 1
    assert analysis.analysed_at == "2026-10-08T12:00:00.000Z"
    assert [dish.dish_id for dish in analysis.dishes] == [
        dish.id for dish in menu.all_dishes()
    ]


def test_dart_now_writes_milliseconds_in_utc() -> None:
    moment = datetime(2026, 1, 2, 3, 4, 5, 678_901, tzinfo=UTC)
    assert classify.dart_now(moment) == "2026-01-02T03:04:05.678Z"
    assert classify.dart_now().endswith("Z")


def test_a_cached_analysis_fits_only_its_own_menu_and_options() -> None:
    menu = _menu()
    analysis = _analysis(menu)
    assert classify._fits(analysis, menu, _OPTIONS)
    rules = analysis.model_copy(update={"engine": RulesEngine(reason="notConfigured")})
    assert not classify._fits(rules, menu, _OPTIONS)
    older = analysis.model_copy(update={"schema_version": 0})
    assert not classify._fits(older, menu, _OPTIONS)
    other_options = AnalysisOptionsSnapshot(
        net_carb_limit_grams=7, dietary_constraints=[]
    )
    assert not classify._fits(analysis, menu, other_options)


def test_a_cached_keton_analysis_fits_and_a_rules_one_does_not() -> None:
    """#518: a Keton (``model``) analysis counts; a rules one never does."""
    menu = _menu()
    keton = _analysis(menu)
    assert classify._fits(keton, menu, _OPTIONS)
    rules = keton.model_copy(update={"engine": RulesEngine(reason="rateLimited")})
    assert not classify._fits(rules, menu, _OPTIONS)
    older = keton.model_copy(update={"schema_version": 0})
    assert not classify._fits(older, menu, _OPTIONS)


def test_counts_as_analysis_answers_for_every_engine_kind() -> None:
    assert counts_as_analysis(_KETON)
    assert not counts_as_analysis(RulesEngine(reason="notConfigured"))
