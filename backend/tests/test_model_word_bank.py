"""Keton's word bank (#548): :mod:`app.model.word_bank`.

The dishes here are made up for the tests; no labelled dish text is used.
"""

import importlib.util
import io
import json
from collections.abc import Sequence
from pathlib import Path
from types import ModuleType
from typing import Any

import pytest

from app.keto.dart_text import utf16_len
from app.keto.models import Dish, DishOption
from app.keto.normaliser import normalise
from app.model import templates
from app.model.word_bank import (
    ASKING,
    ASSERTING,
    BANK,
    EXPLAINABLE,
    MAX_WHY_UNITS,
    QUESTION_OF,
    RED_RULE_KEYS,
    YELLOW_KEYS,
    NamedWord,
    WordBankError,
    allowed_keys,
    named_why,
    named_words,
    parse_bank,
)

_TOOLS = Path(__file__).resolve().parents[1] / "tools"


def _tool(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, _TOOLS / f"{name}.py")
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _dish(
    name: str, description: str = "", options: Sequence[tuple[str, list[str]]] = ()
) -> Dish:
    return Dish(
        id="d",
        name=name,
        description=description,
        price=40,
        options=[DishOption(name=group, values=values) for group, values in options],
    )


def _labels(
    dish: Dish,
    *,
    colour: str = "modifiable",
    rule_code: str = "Y1",
    facts: Sequence[str] = (),
    flags: Sequence[str] = (),
    unsure: bool = False,
) -> list[str]:
    return [
        word.label
        for word in named_words(
            dish,
            colour=colour,
            rule_code=rule_code,
            facts=facts,
            flags=flags,
            unsure=unsure,
        )
    ]


def _entry(word: str, lang: str) -> Any:
    found = [e for e in BANK if e.normalised == normalise(word) and e.lang == lang]
    assert found, word
    return found[0]


# --- The bank file ------------------------------------------------------------


def test_every_vocabulary_seed_word_is_in_the_bank() -> None:
    seed = _tool("word_bank_seed")
    assert seed.missing_words() == []
    out = io.StringIO()
    assert seed.main(out) == 0
    assert out.getvalue() == ""


def test_the_seed_tool_prints_a_missing_word(monkeypatch: pytest.MonkeyPatch) -> None:
    seed = _tool("word_bank_seed")
    monkeypatch.setattr(seed, "BANK", tuple(e for e in BANK if e.word != "פסטה"))
    out = io.StringIO()
    assert seed.main(out) == 1
    assert out.getvalue() == "he\tפסטה\n"


def test_every_entry_explains_at_least_one_known_name() -> None:
    assert len(BANK) > 700
    for entry in BANK:
        assert entry.explains
        assert entry.explains <= set(EXPLAINABLE)


def test_the_explainable_names_are_template_names() -> None:
    assert set(ASSERTING) <= set(templates.FACTS)
    assert set(ASKING) <= set(templates.FLAGS)
    assert set(EXPLAINABLE) == set(templates.DRAFT_COPY.named_why)


def test_the_words_of_issue_525_are_in_the_bank() -> None:
    expected = {
        ("he", "הום פרייז"): "fixed_carb_side",
        ("he", "פוטטוס"): "fixed_carb_side",
        ("he", "בגט"): "in_bread",
        ("he", "עמבה"): "sweet_sauce_separable",
        ("en", "barbecue"): "sweet_sauce_separable",
        ("he", "קרמל"): "sweet_sauce_separable",
        ("he", "שעועית לבנה"): "fixed_carb_side",
        ("he", "פירות"): "carb_body",
        ("he", "שתייה קלה"): "carb_body",
        ("he", "טבעות בצל"): "fixed_carb_side",
    }
    for (lang, word), key in expected.items():
        assert key in _entry(word, lang).explains, word


def test_the_issue_examples_explain_what_the_issue_says() -> None:
    assert {"in_bread", "carb_choice"} <= _entry("פיתה", "he").explains
    assert {"fixed_carb_side", "carb_choice"} <= _entry("צ'יפס", "he").explains
    assert {"sweet_sauce_separable", "sweet_or_starch_cooked_in"} <= _entry(
        "טריאקי", "he"
    ).explains
    assert {"carb_body", "carb_choice"} <= _entry("פסטה", "he").explains
    assert "carb_base_or_topping" in _entry("קרוטונים", "he").explains
    assert "check_binder" in _entry("קציצות", "he").explains
    assert "check_binder" in _entry("kebab", "en").explains
    assert "check_coating" in _entry("מטוגן", "he").explains
    assert "check_coating" in _entry("fried", "en").explains
    assert "check_sugar_or_starch" in _entry("קארי", "he").explains
    assert "check_sugar_or_starch" in _entry("glaze", "en").explains


def test_no_entry_both_asserts_a_fact_and_asks_about_it() -> None:
    for entry in BANK:
        for flag, fact in QUESTION_OF.items():
            assert not {flag, fact} <= entry.explains, entry.word


def test_a_schnitzel_asserts_its_coating_and_never_asks() -> None:
    schnitzel = _entry("שניצל", "he").explains
    assert "coated" in schnitzel
    assert "check_coating" not in schnitzel


@pytest.mark.parametrize(
    ("raw", "message"),
    [
        ({}, "must be a list"),
        (["x"], "not an object"),
        ([{"word": " ", "lang": "en", "explains": ["carb_body"]}], "blank"),
        ([{"lang": "en", "explains": ["carb_body"]}], "blank or missing"),
        ([{"word": "pasta", "lang": "fr", "explains": ["carb_body"]}], "lang"),
        ([{"word": "פסטה", "lang": "en", "explains": ["carb_body"]}], "not in en"),
        ([{"word": "pasta", "lang": "he", "explains": ["carb_body"]}], "not in he"),
        ([{"word": "pasta", "lang": "en", "explains": []}], "non-empty"),
        ([{"word": "pasta", "lang": "en", "explains": "carb_body"}], "non-empty"),
        ([{"word": "pasta", "lang": "en", "explains": ["keto_core"]}], "unknown names"),
        ([{"word": "pasta", "lang": "en", "explains": ["carb_body"] * 2}], "twice"),
        (
            [{"word": "pasta", "lang": "en", "explains": ["carb_body"], "x": 1}],
            "unknown fields",
        ),
        (
            [{"word": "pasta", "lang": "en", "explains": ["carb_body"], "label": ""}],
            "blank label",
        ),
        (
            [{"word": "fried", "lang": "en", "explains": ["coated", "check_coating"]}],
            "asserts",
        ),
        (
            [
                {"word": "Pasta", "lang": "en", "explains": ["carb_body"]},
                {"word": "pasta", "lang": "en", "explains": ["carb_choice"]},
            ],
            "duplicate",
        ),
    ],
)
def test_a_malformed_bank_is_a_clear_error(raw: Any, message: str) -> None:
    with pytest.raises(WordBankError, match=message):
        parse_bank(raw)


def test_the_packaged_bank_file_parses_to_the_loaded_bank() -> None:
    from app.model.word_bank import BANK_PATH

    raw = json.loads(BANK_PATH.read_text(encoding="utf-8"))
    assert parse_bank(raw) == BANK


# --- Matching -----------------------------------------------------------------


def test_hebrew_matches_take_prefix_letters() -> None:
    pita = _entry("פיתה", "he").pattern
    assert pita.search(normalise("שווארמה בפיתה"))
    mash = _entry("פירה", "he").pattern
    assert mash.search(normalise("שניצל ופירה"))


def test_a_hebrew_word_does_not_match_inside_a_longer_word() -> None:
    pasta = _entry("פסטה", "he").pattern
    assert pasta.search(normalise("פסטה ברוטב"))
    assert not pasta.search(normalise("פסטהלה"))
    assert not pasta.search(normalise("אנטיפסטה"))


def test_a_no_prefix_word_does_not_match_with_a_prefix_letter() -> None:
    challah = _entry("חלה", "he").pattern
    assert challah.search(normalise("חלה מתוקה"))
    assert not challah.search(normalise("החלה"))


def test_latin_matches_any_case_on_word_boundaries() -> None:
    teriyaki = _entry("teriyaki", "en").pattern
    assert teriyaki.search(normalise("Salmon TERIYAKI"))
    assert teriyaki.search(normalise("salmon Teriyaki"))
    rice = _entry("rice", "en").pattern
    assert not rice.search(normalise("market price"))
    assert rice.search(normalise("with rice"))


def test_a_guarded_word_is_not_named() -> None:
    assert _labels(_dish("אורז כרובית ועוף"), facts=["fixed_carb_side"]) == []
    assert (
        _labels(
            _dish("Zero cola"), colour="nonKeto", rule_code="R1", facts=["carb_body"]
        )
        == []
    )
    assert _labels(
        _dish("Cola"), colour="nonKeto", rule_code="R1", facts=["carb_body"]
    ) == ["cola"]


def test_a_removed_word_is_not_named() -> None:
    assert _labels(_dish("שווארמה בלי פיתה"), rule_code="Y2", facts=["in_bread"]) == []
    assert _labels(_dish("Burger, no bun"), rule_code="Y2", facts=["in_bread"]) == [
        "a burger bun"
    ]
    assert _labels(_dish("Patty, no bun"), rule_code="Y2", facts=["in_bread"]) == []


def test_a_word_only_in_a_removal_option_value_is_not_named() -> None:
    dish = _dish("Steak", options=[("Sides", ["No fries", "Salad"])])
    assert _labels(dish, facts=["carb_choice"]) == []
    chosen = _dish("Steak", options=[("Sides", ["Fries", "Salad"])])
    assert _labels(chosen, facts=["carb_choice"]) == ["fries"]


def test_the_options_are_read_only_for_a_choice_or_a_separable_sauce() -> None:
    dish = _dish("Steak", options=[("Sides", ["Fries"]), ("Sauce", ["Teriyaki"])])
    assert _labels(dish, facts=["fixed_carb_side"]) == []
    assert _labels(dish, facts=["carb_choice"]) == ["fries"]
    assert _labels(dish, rule_code="Y3", facts=["sweet_sauce_separable"]) == [
        "teriyaki"
    ]


def test_the_longer_overlapping_match_wins() -> None:
    assert _labels(_dish("Steak with mashed potatoes"), facts=["fixed_carb_side"]) == [
        "mashed potatoes"
    ]
    salad = _dish("סלט ירוק", "עם פירורי לחם")
    # "פירורי לחם" (breadcrumbs) is a topping; its "לחם" is not bread.
    assert _labels(salad, rule_code="Y2", facts=["in_bread"]) == []
    assert _labels(salad, rule_code="Y3", facts=["carb_base_or_topping"]) == [
        "פירורי לחם"
    ]


def test_words_come_in_text_order_two_at_most_and_once_each() -> None:
    dish = _dish("Steak", "with rice, fries, mashed potatoes and more rice")
    assert _labels(dish, facts=["fixed_carb_side"]) == ["rice", "fries"]
    hebrew = _dish("סטייק", "עם צ'יפס, אורז וצ'יפס")
    assert _labels(hebrew, facts=["fixed_carb_side"]) == ["צ'יפס", "אורז"]


def test_two_spellings_with_one_label_are_named_once() -> None:
    dish = _dish("פיתות", "פיתה טרייה")
    assert _labels(dish, rule_code="Y2", facts=["in_bread"]) == ["פיתה"]


def test_a_dish_is_based_on_one_word() -> None:
    dish = _dish("פיצה קריבית", "פיצה עם אננס")
    assert _labels(dish, colour="nonKeto", rule_code="R1", facts=["carb_body"]) == [
        "פיצה"
    ]


def test_the_dishs_own_language_is_preferred() -> None:
    dish = _dish("פיצה מרגריטה", "Margherita pizza, פיצה עם עגבניות")
    assert _labels(dish, colour="nonKeto", rule_code="R1", facts=["carb_body"]) == [
        "פיצה"
    ]
    english_only = _dish("ג'וג'ו", "burrito עם טונה")
    assert _labels(
        english_only, colour="nonKeto", rule_code="R1", facts=["carb_body"]
    ) == ["burrito"]


def test_a_question_word_is_not_named_where_the_text_asserts_the_answer() -> None:
    # A schnitzel is breaded: "check the coating: fried" would be silly.
    schnitzel = _dish("Fried schnitzel")
    assert _labels(schnitzel, rule_code="Y6", flags=["check_coating"]) == []
    wings = _dish("Fried wings")
    assert _labels(wings, rule_code="Y6", flags=["check_coating"]) == ["fried", "wings"]


def test_mixed_hebrew_and_english_dish() -> None:
    dish = _dish("Burger המבורגר", "עם צ'יפס and fries")
    found = named_words(
        dish,
        colour="modifiable",
        rule_code="Y2",
        facts=["in_bread", "fixed_carb_side"],
        flags=[],
        unsure=False,
    )
    assert [(w.label, w.key) for w in found] == [
        ("לחמניית המבורגר", "in_bread"),
        ("צ'יפס", "fixed_carb_side"),
    ]


# --- Agreement with Keton -----------------------------------------------------

_EVERYTHING = _dish(
    "Schnitzel burger with fries, teriyaki, croutons, pasta, latte",
    "kebab, fried, curry",
    options=[("Choice", ["Rice", "Honey"])],
)


def test_a_green_dish_never_gets_a_word() -> None:
    for code in ("G1", "G2", "G3"):
        assert (
            _labels(
                _EVERYTHING,
                colour="orderAsIs",
                rule_code=code,
                facts=list(ASSERTING),
                flags=list(ASKING),
            )
            == []
        )


def test_an_unsure_dish_never_gets_a_word() -> None:
    for colour in ("modifiable", "nonKeto"):
        assert (
            _labels(
                _EVERYTHING,
                colour=colour,
                rule_code="Y1",
                facts=list(ASSERTING),
                flags=list(ASKING),
                unsure=True,
            )
            == []
        )


def test_not_a_dish_never_gets_a_word() -> None:
    assert (
        allowed_keys(
            colour="notADish",
            rule_code="N1",
            facts=ASSERTING,
            flags=ASKING,
            unsure=False,
        )
        == frozenset()
    )


@pytest.mark.parametrize(
    ("rule_code", "key", "text", "label"),
    [
        ("R1", "carb_body", "Pasta with tomato", "pasta"),
        ("R5", "carb_body", "Hummus plate", "hummus"),
        ("R2", "coated", "Schnitzel", "schnitzel"),
        ("R3", "sweet_or_starch_cooked_in", "Chicken in teriyaki", "teriyaki"),
        ("R4", "in_bread", "Chicken in a baguette", "a baguette"),
    ],
)
def test_each_red_rule_names_only_its_own_fact(
    rule_code: str, key: str, text: str, label: str
) -> None:
    assert RED_RULE_KEYS[rule_code] == {key}
    dish = _dish(text)
    every = list(ASSERTING)
    assert _labels(dish, colour="nonKeto", rule_code=rule_code, facts=every) == [label]
    # The fact must be Keton's own: the rule code alone names nothing.
    others = [fact for fact in ASSERTING if fact != key]
    assert _labels(dish, colour="nonKeto", rule_code=rule_code, facts=others) == []


def test_red_r6_names_nothing() -> None:
    dish = _dish("Pasta deal")
    assert _labels(dish, colour="nonKeto", rule_code="R6", facts=list(ASSERTING)) == []


@pytest.mark.parametrize(
    ("key", "text", "label"),
    [
        ("in_bread", "Chicken in pita", "pita"),
        ("fixed_carb_side", "Steak with fries", "fries"),
        ("carb_choice", "Steak, rice or salad", "rice"),
        ("carb_base_or_topping", "Salad with croutons", "croutons"),
        ("sweet_sauce_separable", "Wings, honey on the side", "honey"),
        ("adjustable_drink", "Latte", "latte"),
        ("check_binder", "Kebab plate", "kebab"),
        ("check_coating", "Fried cauliflower", "fried"),
        ("check_sugar_or_starch", "Chicken curry", "curry"),
    ],
)
def test_each_yellow_fact_and_flag_names_its_own_word(
    key: str, text: str, label: str
) -> None:
    assert key in YELLOW_KEYS
    dish = _dish(text)
    facts = [key] if key in ASSERTING else []
    flags = [key] if key in ASKING else []
    assert _labels(dish, facts=facts, flags=flags) == [label]
    # Without that fact or flag, the same text names nothing.
    assert _labels(dish, facts=["missing_info"]) == []


def test_a_yellow_with_only_missing_info_names_nothing() -> None:
    assert _labels(_EVERYTHING, rule_code="Y5", facts=["missing_info"]) == []


def test_a_yellow_in_bread_is_not_given_its_sauce_word() -> None:
    dish = _dish("Chicken in pita", "with teriyaki sauce")
    assert _labels(dish, rule_code="Y2", facts=["in_bread"]) == ["pita"]


def test_a_yellow_never_names_a_red_only_fact() -> None:
    dish = _dish("Pasta with schnitzel")
    assert _labels(dish, facts=["carb_body", "coated"]) == []


# --- The sentence -------------------------------------------------------------


def _why(code: str, *, hebrew: bool = False) -> str:
    return templates.DRAFT_COPY.why[code].pick(hebrew=hebrew)


def _named(key: str, *, hebrew: bool = False) -> str:
    return templates.DRAFT_COPY.named_why[key].pick(hebrew=hebrew)


def test_a_word_for_the_templates_own_fact_replaces_the_template() -> None:
    words = [NamedWord(label="mashed potato", key="fixed_carb_side", start=0)]
    assert named_why(_why("Y1"), words, rule_code="Y1", hebrew=False) == (
        "Comes with mashed potato"
    )
    assert _named("fixed_carb_side") == "Comes with {words}"


def test_a_word_for_another_fact_follows_the_template() -> None:
    words = [NamedWord(label="curry", key="check_sugar_or_starch", start=0)]
    assert named_why(_why("Y1"), words, rule_code="Y1", hebrew=False) == (
        f"{_why('Y1')}. May have sugar or starch: curry"
    )


def test_two_words_of_one_kind_share_a_sentence_and_kinds_are_kept_in_order() -> None:
    words = [
        NamedWord(label="פיתה", key="in_bread", start=0),
        NamedWord(label="צ'יפס", key="fixed_carb_side", start=5),
    ]
    assert named_why(_why("Y2", hebrew=True), words, rule_code="Y2", hebrew=True) == (
        "מוגשת בתוך פיתה. מגיעה עם צ'יפס"
    )
    same = [
        NamedWord(label="fries", key="fixed_carb_side", start=0),
        NamedWord(label="rice", key="fixed_carb_side", start=9),
    ]
    assert named_why(_why("Y1"), same, rule_code="Y1", hebrew=False) == (
        "Comes with fries, rice"
    )


def test_with_no_word_the_why_is_the_template() -> None:
    assert named_why(_why("R1"), [], rule_code="R1", hebrew=False) == _why("R1")


def test_a_why_over_300_units_falls_back_to_the_template() -> None:
    long_label = "פ" * MAX_WHY_UNITS
    words = [NamedWord(label=long_label, key="carb_body", start=0)]
    why = named_why(_why("R1", hebrew=True), words, rule_code="R1", hebrew=True)
    assert why == _why("R1", hebrew=True)
    # An astral character is two UTF-16 units: the cap counts units.
    # "Based on " is 9 units: 145 pizzas make 299, 146 make 301.
    fits = [NamedWord(label="🍕" * 145, key="carb_body", start=0)]
    kept = named_why(_why("R1"), fits, rule_code="R1", hebrew=False)
    assert kept.startswith("Based on ")
    assert utf16_len(kept) == MAX_WHY_UNITS - 1
    over = [NamedWord(label="🍕" * 146, key="carb_body", start=0)]
    assert len("Based on " + "🍕" * 146) < MAX_WHY_UNITS
    assert named_why(_why("R1"), over, rule_code="R1", hebrew=False) == _why("R1")


# --- The mining tool (synthetic rows only) --------------------------------------


def test_the_mining_tool_ranks_words_of_dishes_with_a_fact(tmp_path: Path) -> None:
    mine = _tool("word_bank_mine")
    items = tmp_path / "items.jsonl"
    labels = tmp_path / "labels.jsonl"
    split = tmp_path / "split.json"
    rows = []
    finals = []
    keys = {}
    for index in range(12):
        has_side = index < 6
        uid = f"u{index}"
        rows.append(
            {
                "uid": uid,
                "key": f"k{index}",
                "name": "סטייק עם זוזו" if has_side else "סלט ירוק",
                "description": "",
                "options_flat": "בחרו: גוגו" if has_side else "",
            }
        )
        finals.append(
            {
                "uid": uid,
                "final": {"facts": ["carb_choice"] if has_side else [], "flags": []},
            }
        )
        keys[f"k{index}"] = "train" if index % 2 == 0 or index < 10 else "dev"
    finals.append({"uid": "orphan", "final": None})
    items.write_text("\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8")
    labels.write_text(
        "\n".join(json.dumps(r) for r in finals) + "\n\n", encoding="utf-8"
    )
    split.write_text(json.dumps({"dish": keys}), encoding="utf-8")

    loaded = mine.load_rows(items, labels, split, "train")
    assert len(loaded) == 11
    found = {gram for gram, *_ in mine.candidates(loaded, "carb_choice", set(), 10)}
    assert {"זוזו", "גוגו", "סטייק"} <= found
    assert "סלט" not in found
    assert mine.candidates(loaded, "check_binder", set(), 10) == []

    out = tmp_path / "out.txt"
    assert (
        mine.main(
            [
                "--items",
                str(items),
                "--labels",
                str(labels),
                "--out",
                str(out),
                "--top",
                "5",
            ]
        )
        == 0
    )
    assert "== carb_choice (6 dishes)" in out.read_text(encoding="utf-8")
