"""Keton's decisions as the app's analysis (#524): :mod:`app.model.compose`."""

import itertools
from typing import Any

import pytest

from app.keto.dart_text import utf16_len
from app.keto.dish_kind import DishKind, dish_kinds_of
from app.keto.models import (
    ANALYSIS_SCHEMA_VERSION,
    AnalysedDish,
    AnalysisOptionsSnapshot,
    Dish,
    Menu,
    MenuAnalysed,
    MenuCategory,
    ModelEngine,
    VenueRef,
    to_json,
)
from app.keto.vocabulary import vocabulary
from app.model import decision, templates, word_bank
from app.model.compose import (
    DEFAULT_WHY_CODE,
    compose_dish,
    compose_menu,
    keton_engine,
)
from app.model.decision import CardError, Decision, derive

_EN = Dish(id="e", name="Grilled chicken", price=58, options=[])
_HE = Dish(id="h", name="חזה עוף בגריל", price=58, options=[])

_FALLBACK_EN = templates.FALLBACK_QUESTION.en
_FALLBACK_HE = templates.FALLBACK_QUESTION.he


def _decision(
    colour: str,
    rule_code: str,
    *,
    facts: tuple[str, ...] = (),
    flags: tuple[str, ...] = (),
    item_type: str = "dish",
    unsure: bool = False,
    confidence: float = 0.8,
) -> Decision:
    head = "orderAsIs" if unsure else colour
    others = (1 - confidence) / 3
    return Decision(
        colour_probabilities={
            label: confidence if label == head else others for label in decision.LABELS
        },
        facts=facts,
        flags=flags,
        item_type=item_type,
        rule_code=rule_code,
        head_colour=head,
        colour="modifiable" if unsure else colour,
        confidence=confidence,
        unsure=unsure,
    )


def _why(code: str) -> str:
    return templates.DRAFT_COPY.why[code].en


def _line(fact: str) -> str:
    return templates.WAITER_LINES[fact].en


def _question(flag: str) -> str:
    return templates.HIDDEN_CARB_QUESTIONS[flag].en


# --- The name lists ---------------------------------------------------------------


def test_the_template_names_are_the_decision_names() -> None:
    assert templates.FACTS == decision.FACTS
    assert templates.FLAGS == decision.FLAGS
    assert set(templates.CHECK_FLAG_ORDER) == decision.CHECKS
    assert (*templates.RULE_CODES, "N1") == decision.RULES_RESTAURANT


def test_every_default_why_code_has_a_sentence_of_its_colour() -> None:
    letters = {"orderAsIs": "G", "modifiable": "Y", "nonKeto": "R"}
    for verdict, code in DEFAULT_WHY_CODE.items():
        assert code in templates.RULE_CODES
        assert code.startswith(letters[verdict])


# --- One case per restaurant-mode rule code ---------------------------------------

# (rule code, item type, facts, flags, modification, hidden-carb flags)
_RULE_CASES: list[
    tuple[str, str, tuple[str, ...], tuple[str, ...], str | None, tuple[str, ...]]
] = [
    ("G1", "dish", ("keto_core",), (), None, ()),
    ("G2", "dip", (), (), None, ()),
    ("G3", "drink", (), ("small_portion",), None, ()),
    (
        "Y1",
        "dish",
        ("keto_core", "fixed_carb_side"),
        (),
        _line("fixed_carb_side"),
        (),
    ),
    ("Y2", "dish", ("keto_core", "in_bread"), (), _line("in_bread"), ()),
    (
        "Y3",
        "dish",
        ("keto_core", "carb_base_or_topping", "sweet_sauce_separable"),
        ("gray_keto",),
        _line("carb_base_or_topping") + "\n" + _line("sweet_sauce_separable"),
        (),
    ),
    ("Y4", "drink", ("adjustable_drink",), (), _line("adjustable_drink"), ()),
    (
        "Y5",
        "dish",
        ("missing_info",),
        ("check_binder",),
        _line("missing_info"),
        ("check_binder",),
    ),
    (
        "Y6",
        "dish",
        ("keto_core",),
        ("check_sugar_or_starch", "check_binder"),
        _question("check_binder"),
        ("check_binder", "check_sugar_or_starch"),
    ),
    ("R1", "dish", ("carb_body",), ("check_binder",), None, ()),
    ("R2", "dish", ("coated", "keto_core"), (), None, ()),
    (
        "R3",
        "dish",
        ("sweet_or_starch_cooked_in",),
        ("check_sugar_or_starch",),
        None,
        (),
    ),
    ("R4", "dish", ("in_bread",), (), None, ()),
    ("R5", "dip", ("carb_body",), (), None, ()),
    ("R6", "deal", (), (), None, ()),
]


@pytest.mark.parametrize(
    ("code", "item_type", "facts", "flags", "modification", "carbs"),
    _RULE_CASES,
    ids=[case[0] for case in _RULE_CASES],
)
def test_each_rule_code_composes_its_dish(
    code: str,
    item_type: str,
    facts: tuple[str, ...],
    flags: tuple[str, ...],
    modification: str | None,
    carbs: tuple[str, ...],
) -> None:
    colour, derived = derive(item_type, facts, flags, False)
    assert derived == code  # the case is one the owner's tree gives
    dish = compose_dish(_EN, _decision(colour, code, facts=facts, flags=flags))

    assert dish is not None
    assert dish.verdict == colour
    assert dish.why == _why(code)
    assert dish.modification == modification
    assert "netCarbsEstimate" not in to_json(dish)
    assert [c.waiter_question for c in dish.hidden_carbs] == [
        _question(flag) for flag in carbs
    ]
    assert all(c.certainty == "suspected" for c in dish.hidden_carbs)
    assert dish.rule_code == code
    assert dish.facts == list(facts)
    assert dish.flags == list(flags)
    assert dish.confidence == 0.8
    assert dish.unsure is False


def test_n1_not_a_dish_composes_no_dish() -> None:
    assert derive("not_a_dish", (), (), False) == ("notADish", "N1")
    found = _decision("notADish", "N1", item_type="not_a_dish")
    assert compose_dish(_EN, found) is None


def test_a_not_a_dish_colour_wins_over_another_rule_code() -> None:
    assert compose_dish(_EN, _decision("notADish", "G1")) is None


# --- The parser's three rules, restated -------------------------------------------


def test_a_green_with_a_hidden_carb_is_modifiable_with_the_first_question() -> None:
    found = compose_dish(
        _EN,
        _decision(
            "orderAsIs",
            "G1",
            facts=("keto_core",),
            flags=("check_sugar_or_starch", "check_coating"),
        ),
    )

    assert found is not None
    assert found.verdict == "modifiable"
    assert found.modification == _question("check_coating")
    assert [c.waiter_question for c in found.hidden_carbs] == [
        _question("check_coating"),
        _question("check_sugar_or_starch"),
    ]
    # A yellow's sentence (the tree's Y6), not "Keto as served".
    assert found.why == _why("Y6")
    assert found.rule_code == "G1"


def test_a_green_with_a_hidden_carb_and_a_fact_line_takes_the_line() -> None:
    found = compose_dish(
        _EN,
        _decision(
            "orderAsIs", "G1", facts=("keto_core", "in_bread"), flags=("check_binder",)
        ),
    )

    assert found is not None
    assert found.verdict == "modifiable"
    assert found.modification == _line("in_bread")
    assert found.why == _why("Y2")


def test_a_green_flagged_only_small_portion_or_gray_keto_stays_green() -> None:
    found = compose_dish(
        _EN,
        _decision("orderAsIs", "G1", flags=("small_portion", "gray_keto")),
    )

    assert found is not None
    assert found.verdict == "orderAsIs"
    assert found.modification is None
    assert found.hidden_carbs == []
    assert found.flags == ["small_portion", "gray_keto"]


def test_a_yellow_with_no_line_and_no_flag_takes_the_fallback_question() -> None:
    found = compose_dish(_EN, _decision("modifiable", "Y6", facts=("keto_core",)))

    assert found is not None
    assert found.verdict == "modifiable"
    assert found.modification == _FALLBACK_EN
    assert found.hidden_carbs == []
    assert found.unsure is False


def test_a_non_keto_dish_carries_no_hidden_carb() -> None:
    found = compose_dish(
        _EN,
        _decision("nonKeto", "R1", facts=("carb_body",), flags=tuple(decision.CHECKS)),
    )

    assert found is not None
    assert found.hidden_carbs == []
    assert found.modification is None
    assert sorted(found.flags or []) == sorted(decision.CHECKS)


# --- The why when the heads disagree ----------------------------------------------


def test_a_rule_code_of_another_colour_takes_the_trees_sentence() -> None:
    found = compose_dish(
        _EN, _decision("modifiable", "R1", facts=("keto_core", "in_bread"))
    )

    assert found is not None
    assert found.why == _why("Y2")
    assert found.modification == _line("in_bread")
    assert found.rule_code == "R1"


def test_with_no_code_of_its_colour_a_verdict_takes_its_default_sentence() -> None:
    yellow = compose_dish(_EN, _decision("modifiable", "R1"))
    red = compose_dish(_EN, _decision("nonKeto", "G1", facts=("keto_core",)))
    green = compose_dish(_EN, _decision("orderAsIs", "R2", facts=("coated",)))

    assert yellow is not None and red is not None and green is not None
    assert yellow.why == _why(DEFAULT_WHY_CODE["modifiable"])
    assert yellow.modification == _FALLBACK_EN
    assert red.why == _why(DEFAULT_WHY_CODE["nonKeto"])
    assert green.why == _why(DEFAULT_WHY_CODE["orderAsIs"])


def test_a_delivery_r7_and_an_n1_on_a_dish_lose_no_dish() -> None:
    r7 = compose_dish(_EN, _decision("nonKeto", "R7", facts=("fixed_carb_side",)))
    n1 = compose_dish(_EN, _decision("modifiable", "N1"))

    assert r7 is not None and n1 is not None
    assert r7.rule_code == "R7"
    assert r7.why == _why(DEFAULT_WHY_CODE["nonKeto"])
    assert n1.rule_code == "N1"
    assert n1.modification == _FALLBACK_EN


def test_an_unknown_fact_or_flag_is_kept_on_the_wire_and_out_of_the_texts() -> None:
    found = compose_dish(
        _EN,
        _decision(
            "modifiable",
            "Y2",
            facts=("in_bread", "spicy"),
            flags=("check_binder", "check_glaze"),
        ),
    )

    assert found is not None
    assert found.modification == _line("in_bread")
    assert len(found.hidden_carbs) == 1
    assert found.facts == ["in_bread", "spicy"]
    assert found.flags == ["check_binder", "check_glaze"]


# --- The unsure dish --------------------------------------------------------------


def test_an_unsure_dish_is_a_plain_yellow_with_the_fallback_question() -> None:
    found = compose_dish(
        _EN, _decision("orderAsIs", "G1", facts=("keto_core",), unsure=True)
    )

    assert found is not None
    assert found.verdict == "modifiable"
    assert found.modification == _FALLBACK_EN
    assert found.why == templates.DRAFT_COPY.why[templates.UNSURE].en
    assert found.unsure is True
    assert found.hidden_carbs == []
    assert "netCarbsEstimate" not in to_json(found)
    assert found.rule_code == "G1"


def test_an_unsure_dish_with_a_flag_lists_it_and_keeps_the_fallback() -> None:
    found = compose_dish(
        _EN,
        _decision("orderAsIs", "Y6", flags=("check_coating", "gray_keto"), unsure=True),
    )

    assert found is not None
    assert found.verdict == "modifiable"
    assert found.modification == _FALLBACK_EN
    assert found.why == templates.DRAFT_COPY.why[templates.UNSURE].en
    assert [c.waiter_question for c in found.hidden_carbs] == [
        _question("check_coating")
    ]
    assert found.unsure is True


def test_unsure_is_the_only_mark_on_the_wire() -> None:
    sure = compose_dish(_EN, _decision("modifiable", "Y6", facts=("keto_core",)))
    unsure = compose_dish(
        _EN, _decision("orderAsIs", "G1", facts=("keto_core",), unsure=True)
    )

    assert sure is not None and unsure is not None
    sure_json, unsure_json = to_json(sure), to_json(unsure)
    assert set(sure_json) == set(unsure_json)
    assert sure_json["unsure"] is False
    assert unsure_json["unsure"] is True


# --- Language -----------------------------------------------------------------------


def test_a_hebrew_dish_is_composed_in_hebrew() -> None:
    found = compose_dish(
        _HE,
        _decision(
            "modifiable", "Y2", facts=("keto_core", "in_bread"), flags=("check_binder",)
        ),
    )
    unsure = compose_dish(_HE, _decision("orderAsIs", "G1", unsure=True))

    assert found is not None and unsure is not None
    assert found.why == templates.DRAFT_COPY.why["Y2"].he
    assert found.modification == templates.WAITER_LINES["in_bread"].he
    assert found.hidden_carbs[0].waiter_question == (
        templates.HIDDEN_CARB_QUESTIONS["check_binder"].he
    )
    assert found.hidden_carbs[0].source == (
        templates.DRAFT_COPY.hidden_carb_source["check_binder"].he
    )
    assert unsure.modification == _FALLBACK_HE


def test_an_english_dish_is_composed_in_english() -> None:
    found = compose_dish(
        _EN,
        _decision(
            "modifiable", "Y2", facts=("keto_core", "in_bread"), flags=("check_binder",)
        ),
    )

    assert found is not None
    assert found.why == _why("Y2")
    assert found.modification == _line("in_bread")
    assert found.hidden_carbs[0].source == (
        templates.DRAFT_COPY.hidden_carb_source["check_binder"].en
    )


# --- The reason in the app's language (#601) ----------------------------------------


@pytest.mark.parametrize("dish", [_HE, _EN], ids=["hebrew dish", "english dish"])
def test_the_reason_is_written_in_both_languages_and_the_script_in_one(
    dish: Dish,
) -> None:
    found = compose_dish(
        dish,
        _decision(
            "modifiable", "Y2", facts=("keto_core", "in_bread"), flags=("check_binder",)
        ),
    )
    hebrew = dish is _HE

    assert found is not None
    assert found.why_by_language == {
        "en": templates.DRAFT_COPY.why["Y2"].en,
        "he": templates.DRAFT_COPY.why["Y2"].he,
    }
    assert list(found.why_by_language) == list(vocabulary().reason_languages)
    assert found.why == found.why_by_language["he" if hebrew else "en"]
    # The waiter lines stay in the dish's language, whatever the app's.
    assert found.modification == templates.WAITER_LINES["in_bread"].pick(hebrew=hebrew)
    assert found.hidden_carbs[0].waiter_question == (
        templates.HIDDEN_CARB_QUESTIONS["check_binder"].pick(hebrew=hebrew)
    )


def test_a_named_word_is_named_as_the_menu_wrote_it_in_both_languages() -> None:
    hebrew = Dish(
        id="s", name="סטייק אנטריקוט", description="מוגש עם פירה", price=90, options=[]
    )
    english = Dish(id="p", name="Penne arrabbiata", price=60, options=[])

    side = compose_dish(
        hebrew, _decision("modifiable", "Y1", facts=("keto_core", "fixed_carb_side"))
    )
    pasta = compose_dish(english, _decision("nonKeto", "R1", facts=("carb_body",)))

    assert side is not None and pasta is not None
    assert side.why_by_language == {"en": "Comes with פירה", "he": "מגיעה עם פירה"}
    assert side.why == "מגיעה עם פירה"
    assert pasta.why_by_language == {"en": "Based on penne", "he": "מבוססת על penne"}
    assert pasta.why == "Based on penne"


def test_an_unsure_dish_has_the_unsure_sentence_in_both_languages() -> None:
    unsure = compose_dish(_HE, _decision("orderAsIs", "G1", unsure=True))

    assert unsure is not None
    assert unsure.why_by_language == dict(
        templates.DRAFT_COPY.why[templates.UNSURE].by_language()
    )
    assert unsure.modification == _FALLBACK_HE


def test_the_reason_per_language_is_on_the_wire_after_why() -> None:
    found = compose_dish(_HE, _decision("nonKeto", "R1", facts=("carb_body",)))

    assert found is not None
    keys = list(to_json(found))
    assert keys[keys.index("why") + 1] == "whyByLanguage"
    assert AnalysedDish.model_validate(to_json(found)) == found


# --- The word that explains it (#548) -----------------------------------------------


def test_a_yellow_names_its_side_and_keeps_the_script() -> None:
    dish = Dish(
        id="s", name="סטייק אנטריקוט", description="מוגש עם פירה", price=90, options=[]
    )
    found = compose_dish(
        dish, _decision("modifiable", "Y1", facts=("keto_core", "fixed_carb_side"))
    )
    plain = compose_dish(
        _HE, _decision("modifiable", "Y1", facts=("keto_core", "fixed_carb_side"))
    )

    assert found is not None and plain is not None
    assert found.why == "מגיעה עם פירה"
    assert found.modification == plain.modification
    assert found.hidden_carbs == plain.hidden_carbs


def test_a_red_names_its_carb_body_in_english() -> None:
    dish = Dish(id="p", name="Penne arrabbiata", price=60, options=[])
    found = compose_dish(dish, _decision("nonKeto", "R1", facts=("carb_body",)))

    assert found is not None
    assert found.why == "Based on penne"
    assert found.modification is None


def test_a_flag_word_follows_the_template_and_the_hidden_carb_is_unchanged() -> None:
    dish = Dish(id="k", name="Lamb kebab", price=70, options=[])
    found = compose_dish(dish, _decision("modifiable", "Y6", flags=("check_binder",)))

    assert found is not None
    assert found.why == "May have breadcrumbs or starch: kebab"
    assert found.hidden_carbs[0].source == (
        templates.DRAFT_COPY.hidden_carb_source["check_binder"].en
    )
    assert found.modification == _question("check_binder")


def test_with_no_bank_word_the_why_is_the_template() -> None:
    found = compose_dish(_EN, _decision("nonKeto", "R1", facts=("carb_body",)))

    assert found is not None
    assert found.why == _why("R1")


def test_a_green_and_an_unsure_dish_name_no_word() -> None:
    dish = Dish(id="f", name="Steak with fries", price=80, options=[])
    green = compose_dish(dish, _decision("orderAsIs", "G1", facts=("fixed_carb_side",)))
    demoted = compose_dish(
        dish,
        _decision(
            "orderAsIs", "G1", facts=("fixed_carb_side",), flags=("check_coating",)
        ),
    )
    unsure = compose_dish(
        dish, _decision("orderAsIs", "G1", facts=("fixed_carb_side",), unsure=True)
    )

    assert green is not None and demoted is not None and unsure is not None
    assert green.why == _why("G1")
    assert demoted.why == _why("Y1")  # the tree's code, with no word
    assert unsure.why == templates.DRAFT_COPY.why[templates.UNSURE].en


# --- Every combination ------------------------------------------------------------

_STATES: list[tuple[str, bool]] = [
    ("orderAsIs", False),
    ("modifiable", False),
    ("nonKeto", False),
    ("notADish", False),
    ("orderAsIs", True),  # a green the guard demoted
]


def _subsets(names: tuple[str, ...]) -> list[tuple[str, ...]]:
    return [
        tuple(name for name, on in zip(names, bits, strict=True) if on)
        for bits in itertools.product((False, True), repeat=len(names))
    ]


def test_every_colour_fact_and_flag_combination_is_a_valid_dish() -> None:
    """Every colour (and the unsure green) x every fact set x every set of
    kitchen-check flags.

    ``small_portion`` and ``gray_keto`` change no text and no verdict, so
    their four on/off states are cycled across the rows rather than
    multiplied in (32 flag sets would take the run from ~12 s to ~50 s);
    the rule code is cycled across every delivery-mode code the same way,
    so the heads' disagreements are covered too.
    """
    caps = vocabulary().caps
    fact_sets = _subsets(decision.FACTS)
    check_sets = _subsets(tuple(f for f in decision.FLAGS if f in decision.CHECKS))
    quiet_sets = _subsets(("small_portion", "gray_keto"))
    codes = decision.RULES_DELIVERY
    composed = 0
    for row, ((colour, unsure), facts, checks) in enumerate(
        itertools.product(_STATES, fact_sets, check_sets)
    ):
        dish = _HE if row % 2 else _EN
        flags = checks + quiet_sets[row % len(quiet_sets)]
        found = compose_dish(
            dish,
            _decision(
                colour,
                codes[row % len(codes)],
                facts=facts,
                flags=flags,
                unsure=unsure,
            ),
        )
        if colour == "notADish":
            assert found is None
            continue
        assert found is not None
        composed += 1
        # What the wire reads back is what was composed.
        assert AnalysedDish.model_validate(to_json(found)) == found
        if found.verdict == "modifiable":
            assert found.modification
            assert utf16_len(found.modification) <= caps.max_modification_length
        else:
            assert found.modification is None
        assert utf16_len(found.why) <= word_bank.MAX_WHY_UNITS
        assert len(found.hidden_carbs) <= len(templates.CHECK_FLAG_ORDER)
        if found.verdict == "nonKeto":
            assert found.hidden_carbs == []
        if unsure:
            assert found.verdict == "modifiable"
            assert found.modification in (_FALLBACK_EN, _FALLBACK_HE)
    assert composed == 4 * len(fact_sets) * len(check_sets)


# --- The menu -----------------------------------------------------------------------


def _menu() -> Menu:
    return Menu(
        venue_ref=VenueRef(source="wolt", platform_id="v"),
        currency="ILS",
        fetched_at="2026-12-01T10:00:00.000",
        categories=[
            MenuCategory(
                id="c1",
                name="Mains",
                dishes=[
                    Dish(id="d1", name="Steak and fries", price=90, options=[]),
                    Dish(id="d2", name="Gift card", price=100, options=[]),
                    Dish(id="d3", name="Caesar salad", price=55, options=[]),
                ],
            ),
            MenuCategory(
                id="c2",
                name="Drinks",
                dishes=[
                    Dish(id="d4", name="Cola", price=12, options=[]),
                    Dish(id="d5", name="Lemonade", price=14, options=[]),
                ],
            ),
        ],
    )


_OPTIONS = AnalysisOptionsSnapshot(
    net_carb_limit_grams=7, dietary_constraints=["dairyFree"]
)


def _menu_decisions() -> list[Decision | None]:
    return [
        _decision("modifiable", "Y1", facts=("keto_core", "fixed_carb_side")),
        _decision("notADish", "N1", item_type="not_a_dish"),
        _decision("orderAsIs", "G1", facts=("keto_core",)),
        _decision("notADish", "N1", item_type="not_a_dish"),
        None,
    ]


def test_the_menu_keeps_order_options_schema_version_and_the_stamp() -> None:
    menu = _menu()
    engine = keton_engine({"name": "keton", "version": "0.5"})
    found = compose_menu(
        menu,
        _menu_decisions(),
        engine=engine,
        options=_OPTIONS,
        analysed_at="2026-12-01T10:00:01.000",
    )

    assert [d.dish_id for d in found.dishes] == ["d1", "d3"]
    assert found.options == _OPTIONS
    assert found.analysed_at == "2026-12-01T10:00:01.000"
    assert found.schema_version == ANALYSIS_SCHEMA_VERSION
    assert found.engine == ModelEngine(model="keton", version="0.5")
    assert to_json(found)["engine"] == {
        "kind": "model",
        "model": "keton",
        "version": "0.5",
    }
    assert MenuAnalysed.model_validate(to_json(found)) == found


def test_a_not_a_dish_is_named_in_unclassified_only_when_it_is_food() -> None:
    menu = _menu()
    kinds = dish_kinds_of(menu)
    assert kinds["d2"] is DishKind.FOOD
    assert kinds["d4"] is DishKind.DRINK

    found = compose_menu(
        menu,
        _menu_decisions(),
        engine=keton_engine({"version": "0.4"}),
        options=_OPTIONS,
        analysed_at="2026-12-01T10:00:01.000",
    )

    assert found.unclassified == ["Gift card"]
    listed = {d.name for d in found.dishes} | set(found.unclassified)
    assert "Cola" not in listed
    # A dish Keton did not decide is left for the caller (#527).
    assert "Lemonade" not in listed


def test_decisions_must_match_the_menu_dish_for_dish() -> None:
    with pytest.raises(ValueError, match="4 decisions for a menu of 5 dishes"):
        compose_menu(
            _menu(),
            _menu_decisions()[:4],
            engine=keton_engine({"version": "0.4"}),
            options=None,
            analysed_at="2026-12-01T10:00:01.000",
        )


def test_an_empty_menu_composes_an_empty_analysis() -> None:
    menu = _menu().model_copy(update={"categories": []})
    found = compose_menu(
        menu,
        [],
        engine=keton_engine({"version": "0.4"}),
        options=None,
        analysed_at="2026-12-01T10:00:01.000",
    )

    assert found.dishes == [] and found.unclassified == []
    assert found.options is None


@pytest.mark.parametrize("card", [{}, {"version": 0.4}, {"version": "  "}])
def test_a_card_without_a_version_string_is_refused(card: dict[str, Any]) -> None:
    with pytest.raises(CardError, match="version"):
        keton_engine(card)
