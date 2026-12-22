"""Keton's reasons and waiter lines (#523): :mod:`app.model.templates`."""

import pytest

from app.keto.dart_text import dart_trim, utf16_len
from app.keto.models import Dish, DishOption, HiddenCarb
from app.model.templates import (
    CHECK_FLAG_ORDER,
    DRAFT_COPY,
    FACTS,
    FALLBACK_QUESTION,
    FLAGS,
    HIDDEN_CARB_QUESTIONS,
    RULE_CODES,
    SCRIPT_FACT_ORDER,
    UNSURE,
    WAITER_LINES,
    Bilingual,
    HiddenCarbText,
    keton_texts,
)

_MAX_UNITS = 300
"""``caps.maxWhyLength`` and ``caps.maxModificationLength``."""

_HEBREW_DISH = Dish(id="h", name="שניצל בפיתה", price=48, options=[])
_ENGLISH_DISH = Dish(id="e", name="Schnitzel in pita", price=48, options=[])

_ALL_COPY: list[Bilingual] = [
    *WAITER_LINES.values(),
    *HIDDEN_CARB_QUESTIONS.values(),
    FALLBACK_QUESTION,
    *DRAFT_COPY.why.values(),
    *DRAFT_COPY.hidden_carb_source.values(),
]


def _texts(
    dish: Dish,
    *,
    rule_code: str = "G1",
    facts: tuple[str, ...] = (),
    flags: tuple[str, ...] = (),
    unsure: bool = False,
) -> tuple[bool, str, tuple[str, ...], tuple[HiddenCarbText, ...], str]:
    found = keton_texts(
        dish, rule_code=rule_code, facts=facts, flags=flags, unsure=unsure
    )
    return (
        found.is_hebrew,
        found.why,
        found.script_lines,
        found.hidden_carbs,
        found.fallback_question,
    )


# --- The tables ----------------------------------------------------------------


def test_the_keys_are_the_training_codes_names() -> None:
    assert set(SCRIPT_FACT_ORDER) <= set(FACTS)
    assert SCRIPT_FACT_ORDER == (
        "in_bread",
        "fixed_carb_side",
        "carb_choice",
        "carb_base_or_topping",
        "sweet_sauce_separable",
        "adjustable_drink",
        "missing_info",
    )
    assert CHECK_FLAG_ORDER == (
        "check_binder",
        "check_coating",
        "check_sugar_or_starch",
    )
    assert set(CHECK_FLAG_ORDER) <= set(FLAGS)
    assert set(DRAFT_COPY.hidden_carb_source) == set(CHECK_FLAG_ORDER)
    assert set(DRAFT_COPY.why) == {*RULE_CODES, UNSURE}


def test_every_template_has_both_languages_and_none_is_blank() -> None:
    for copy in _ALL_COPY:
        assert dart_trim(copy.he) and dart_trim(copy.en), copy
        assert any("֐" <= char <= "׿" for char in copy.he), copy
        assert not any("֐" <= char <= "׿" for char in copy.en), copy


def test_every_single_template_fits_300_units() -> None:
    for copy in _ALL_COPY:
        assert utf16_len(copy.he) <= _MAX_UNITS
        assert utf16_len(copy.en) <= _MAX_UNITS


@pytest.mark.parametrize("dish", [_HEBREW_DISH, _ENGLISH_DISH])
def test_the_longest_script_fits_300_units(dish: Dish) -> None:
    found = keton_texts(dish, rule_code="Y2", facts=FACTS, flags=FLAGS, unsure=False)
    assert len(found.script_lines) == len(SCRIPT_FACT_ORDER)
    assert utf16_len("\n".join(found.script_lines)) <= _MAX_UNITS


# --- Every key in both languages -------------------------------------------------


@pytest.mark.parametrize("fact", SCRIPT_FACT_ORDER)
def test_each_fact_gives_its_line_in_the_dishs_language(fact: str) -> None:
    _, _, he_lines, _, _ = _texts(_HEBREW_DISH, rule_code="Y1", facts=(fact,))
    _, _, en_lines, _, _ = _texts(_ENGLISH_DISH, rule_code="Y1", facts=(fact,))
    assert he_lines == (WAITER_LINES[fact].he,)
    assert en_lines == (WAITER_LINES[fact].en,)


@pytest.mark.parametrize("flag", CHECK_FLAG_ORDER)
def test_each_check_flag_gives_its_hidden_carb(flag: str) -> None:
    _, _, _, he_carbs, _ = _texts(_HEBREW_DISH, rule_code="Y6", flags=(flag,))
    _, _, _, en_carbs, _ = _texts(_ENGLISH_DISH, rule_code="Y6", flags=(flag,))
    assert he_carbs == (
        HiddenCarbText(
            source=DRAFT_COPY.hidden_carb_source[flag].he,
            waiter_question=HIDDEN_CARB_QUESTIONS[flag].he,
        ),
    )
    assert en_carbs == (
        HiddenCarbText(
            source=DRAFT_COPY.hidden_carb_source[flag].en,
            waiter_question=HIDDEN_CARB_QUESTIONS[flag].en,
        ),
    )


@pytest.mark.parametrize("code", RULE_CODES)
def test_each_rule_code_gives_its_why(code: str) -> None:
    assert _texts(_HEBREW_DISH, rule_code=code)[1] == DRAFT_COPY.why[code].he
    assert _texts(_ENGLISH_DISH, rule_code=code)[1] == DRAFT_COPY.why[code].en


def test_the_hidden_carb_texts_make_a_valid_hidden_carb() -> None:
    _, _, _, carbs, _ = _texts(_HEBREW_DISH, rule_code="Y6", flags=CHECK_FLAG_ORDER)
    for carb in carbs:
        HiddenCarb(
            source=carb.source,
            certainty="suspected",
            waiter_question=carb.waiter_question,
        )


# --- Approved wording, spot-checked against the issue ---------------------------


def test_a_hebrew_dish_reads_in_hebrew() -> None:
    hebrew, why, lines, _, fallback = _texts(
        _HEBREW_DISH, rule_code="Y2", facts=("keto_core", "in_bread")
    )
    assert hebrew
    assert why == "מוגשת בתוך לחם"
    assert lines == ("בלי הלחם, בצלחת",)
    assert fallback == "לשאול את המטבח אם יש במנה פחמימות נסתרות"


def test_an_english_dish_reads_in_english() -> None:
    hebrew, why, lines, _, fallback = _texts(
        _ENGLISH_DISH, rule_code="Y2", facts=("keto_core", "in_bread")
    )
    assert not hebrew
    assert why == "Served in bread"
    assert lines == ("Without the bread, on a plate",)
    assert fallback == "Ask the kitchen whether the dish has hidden carbs"


def test_a_hebrew_name_with_english_words_reads_in_hebrew() -> None:
    dish = Dish(
        id="m",
        name="המבורגר BBQ",
        description="beef patty, brioche bun",
        price=62,
        options=[],
    )
    assert _texts(dish, rule_code="Y2", facts=("in_bread",))[2] == ("בלי הלחם, בצלחת",)


def test_an_english_dish_with_hebrew_options_reads_in_english() -> None:
    # The dish's own name and description decide, as in the rule engine
    # (issue #279); a Hebrew option value does not turn the script Hebrew.
    dish = Dish(
        id="m",
        name="Steak",
        price=120,
        options=[DishOption(name="Sides", values=["צ'יפס"])],
    )
    assert _texts(dish, rule_code="Y1", facts=("fixed_carb_side",))[2] == (
        "Swap the side for a ketogenic option",
    )


def test_a_dish_named_only_by_its_options_follows_them() -> None:
    dish = Dish(
        id="m",
        name="—",
        price=10,
        options=[DishOption(name="תוספת", values=["אורז"])],
    )
    assert _texts(dish, rule_code="Y1")[0]


# --- Order, duplicates and the facts with no line -------------------------------


def test_several_facts_come_in_the_fixed_order_once_each() -> None:
    _, _, lines, _, _ = _texts(
        _ENGLISH_DISH,
        rule_code="Y5",
        facts=(
            "missing_info",
            "sweet_sauce_separable",
            "in_bread",
            "keto_core",
            "carb_choice",
            "in_bread",
        ),
    )
    assert lines == (
        "Without the bread, on a plate",
        "Choose the option without carbs",
        "Without the sweet sauce, or sauce on the side",
        "Ask what the dish contains",
    )


def test_facts_with_no_line_add_nothing() -> None:
    _, _, lines, _, _ = _texts(
        _HEBREW_DISH,
        rule_code="R1",
        facts=(
            "keto_core",
            "carb_body",
            "coated",
            "sweet_or_starch_cooked_in",
            "keto_option_exists",
        ),
    )
    assert lines == ()


def test_the_three_flags_come_in_the_fixed_order() -> None:
    _, _, _, carbs, _ = _texts(
        _ENGLISH_DISH,
        rule_code="Y6",
        flags=("check_sugar_or_starch", "gray_keto", "check_binder", "check_coating"),
    )
    assert [carb.waiter_question for carb in carbs] == [
        "Ask whether the meat has breadcrumbs or starch",
        "Check that it is fried without flour or batter",
        "Ask whether it has sugar, starch or potato",
    ]
    assert [carb.source for carb in carbs] == [
        "Binder in the meat",
        "Flour or batter coating",
        "Sugar, starch or potato",
    ]


def test_small_portion_and_gray_keto_add_nothing() -> None:
    _, _, lines, carbs, _ = _texts(_HEBREW_DISH, flags=("small_portion", "gray_keto"))
    assert lines == ()
    assert carbs == ()


def test_facts_and_flags_may_be_any_iterable() -> None:
    found = keton_texts(
        _ENGLISH_DISH,
        rule_code="Y1",
        facts=iter(["carb_choice"]),
        flags={"check_binder"},
        unsure=False,
    )
    assert found.script_lines == ("Choose the option without carbs",)
    assert len(found.hidden_carbs) == 1


# --- Unsure and the fallback question -------------------------------------------


def test_an_unsure_dish_gets_the_unsure_sentence() -> None:
    assert _texts(_HEBREW_DISH, rule_code="G1", unsure=True)[1] == (
        "לא בטוח שהמנה מתאימה לקיטו"
    )
    assert _texts(_ENGLISH_DISH, rule_code="Y1", unsure=True)[1] == (
        "Not sure this dish is keto"
    )


def test_an_unsure_dish_needs_no_known_rule_code() -> None:
    assert _texts(_ENGLISH_DISH, rule_code="N1", unsure=True)[1] == (
        "Not sure this dish is keto"
    )


def test_an_unsure_dish_keeps_its_lines_and_flags() -> None:
    _, _, lines, carbs, fallback = _texts(
        _ENGLISH_DISH,
        rule_code="Y1",
        facts=("carb_choice",),
        flags=("check_coating",),
        unsure=True,
    )
    assert lines == ("Choose the option without carbs",)
    assert len(carbs) == 1
    assert fallback == FALLBACK_QUESTION.en


def test_a_yellow_with_no_fact_and_no_flag_still_has_the_fallback() -> None:
    found = keton_texts(_HEBREW_DISH, rule_code="Y6", facts=(), flags=(), unsure=False)
    assert found.script_lines == ()
    assert found.hidden_carbs == ()
    assert found.fallback_question == FALLBACK_QUESTION.he


# --- Unknown names ---------------------------------------------------------------


def test_an_unknown_fact_is_refused() -> None:
    with pytest.raises(ValueError, match="unknown fact"):
        _texts(_ENGLISH_DISH, facts=("in_a_bun",))


def test_an_unknown_flag_is_refused() -> None:
    with pytest.raises(ValueError, match="unknown flag"):
        _texts(_ENGLISH_DISH, flags=("check_flour",))


@pytest.mark.parametrize("code", ["N1", "R7", "", "g1"])
def test_a_rule_code_with_no_why_is_refused(code: str) -> None:
    with pytest.raises(ValueError, match="no why"):
        _texts(_ENGLISH_DISH, rule_code=code)
