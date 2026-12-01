"""Name the keto option of a mandatory choice (#525): :mod:`app.model.keto_choice`."""

import json
from pathlib import Path
from typing import Any

import pytest

from app.keto.dart_text import utf16_len
from app.keto.models import Dish, DishOption, Menu, VenueRef
from app.keto.vocabulary import vocabulary
from app.model import decision, templates
from app.model.compose import compose_dish
from app.model.decision import Decision
from app.model.keto_choice import (
    CARB_CHOICE,
    MAX_NAMED,
    SWEET_SAUCE_SEPARABLE,
    KetoChoice,
    keto_choice,
)
from app.platforms.wolt_menu import map_wolt_menu

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "wolt_menu.json"
_MAX = vocabulary().caps.max_modification_length


def _hamosad() -> Menu:
    entries: list[dict[str, Any]] = json.loads(_GOLDEN.read_text(encoding="utf-8"))
    (entry,) = [e for e in entries if e.get("name") == "wolt_hamosad_menu.json"]
    menu = map_wolt_menu(
        entry["raw"],
        ref=VenueRef.model_validate(entry["ref"]),
        fetched_at=entry["fetchedAt"],
    )
    assert menu is not None
    return menu


def _en(text: str) -> str:
    return templates.DRAFT_COPY.choose_options.en.replace(
        templates.CHOOSE_OPTIONS_PLACEHOLDER, text
    )


def _he(text: str) -> str:
    return templates.DRAFT_COPY.choose_options.he.replace(
        templates.CHOOSE_OPTIONS_PLACEHOLDER, text
    )


def _dish(*options: DishOption, name: str = "Grilled chicken breast") -> Dish:
    return Dish(id="d", name=name, price=60, options=list(options))


def _side(*values: str, required: bool | None = True, name: str = "Side") -> DishOption:
    return DishOption(name=name, values=list(values), required=required)


def _decision(facts: tuple[str, ...]) -> Decision:
    return Decision(
        colour_probabilities={
            label: 0.7 if label == "modifiable" else 0.1 for label in decision.LABELS
        },
        facts=facts,
        flags=(),
        item_type="dish",
        rule_code="Y1",
        head_colour="modifiable",
        colour="modifiable",
        confidence=0.7,
        unsure=False,
    )


# --- The template


def test_the_draft_template_comes_from_the_vocabulary() -> None:
    draft = vocabulary().keton.draft
    assert templates.CHOOSE_OPTIONS_PLACEHOLDER == "{options}"
    assert templates.DRAFT_COPY.choose_options.en == draft.choose_options_en
    assert templates.DRAFT_COPY.choose_options.he == draft.choose_options_he
    for line in templates.DRAFT_COPY.choose_options:
        assert line.count(templates.CHOOSE_OPTIONS_PLACEHOLDER) == 1


# --- What is named


def test_one_keto_side_is_named() -> None:
    found = keto_choice(_dish(_side("Fries", "Green salad")), [CARB_CHOICE])

    assert found == KetoChoice(
        fact=CARB_CHOICE,
        line=_en("Green salad"),
        group="Side",
        values=("Green salad",),
    )


def test_several_keto_values_are_named_in_menu_order() -> None:
    dish = _dish(_side("Grilled vegetables", "Fries", "Green salad", "Rice"))

    found = keto_choice(dish, [CARB_CHOICE])

    assert found is not None
    assert found.values == ("Grilled vegetables", "Green salad")
    assert found.line == _en("Grilled vegetables, Green salad")


def test_at_most_three_values_are_named() -> None:
    dish = _dish(_side("Salad", "Fries", "Broccoli", "Spinach", "Cauliflower", "Egg"))

    found = keto_choice(dish, [CARB_CHOICE])

    assert found is not None
    assert len(found.values) == MAX_NAMED
    assert found.values == ("Salad", "Broccoli", "Spinach")


def test_no_keto_value_keeps_the_generic_line() -> None:
    assert (
        keto_choice(_dish(_side("Fries", "Rice", "Mashed potatoes")), [CARB_CHOICE])
        is None
    )


def test_removal_values_are_never_named() -> None:
    dish = _dish(_side("No side", "Without sauce", "Fries", "Salad"))

    found = keto_choice(dish, [CARB_CHOICE])

    assert found is not None
    assert found.values == ("Salad",)


def test_red_and_yellow_values_are_never_named() -> None:
    dish = _dish(_side("Pasta", "Fries", "Pita", "Teriyaki glaze", "Salad"))

    found = keto_choice(dish, [CARB_CHOICE])

    assert found is not None
    assert found.values == ("Salad",)


def test_values_are_quoted_as_printed_without_bidi_controls() -> None:
    dish = _dish(_side("\u202bGreen salad  ", "Fries", "Green salad"))

    found = keto_choice(dish, [CARB_CHOICE])

    assert found is not None
    assert found.values == ("Green salad",)


# --- Which groups are read


@pytest.mark.parametrize("required", [None, False])
def test_a_group_not_known_to_be_mandatory_is_not_read(required: bool | None) -> None:
    dish = _dish(_side("Fries", "Salad", required=required))

    assert keto_choice(dish, [CARB_CHOICE]) is None


def test_a_size_choice_with_no_carb_value_is_not_read() -> None:
    size = _side("200 g", "300 g", name="Size")
    side = _side("Fries", "Salad")

    found = keto_choice(_dish(size, side), [CARB_CHOICE])

    assert found is not None
    assert found.group == "Side"
    assert keto_choice(_dish(size), [CARB_CHOICE]) is None


def test_a_drink_choice_is_not_read() -> None:
    drinks = _side("Cola", "Diet cola", "Water", name="Choose a drink")

    assert keto_choice(_dish(drinks), [CARB_CHOICE]) is None


@pytest.mark.parametrize("title", ["Choice of bread", "בחרו לחם"])
def test_a_group_whose_title_names_a_carb_is_not_read(title: str) -> None:
    breads = _side("Pita", "Sourdough", "Baguette", name=title)

    assert keto_choice(_dish(breads), [CARB_CHOICE]) is None


def test_two_groups_with_keto_values_keep_the_generic_line() -> None:
    dish = _dish(
        _side("Fries", "Salad", name="Side"),
        _side("Rice", "Broccoli", name="Second side"),
    )

    assert keto_choice(dish, [CARB_CHOICE]) is None


def test_a_carb_only_group_beside_a_mixed_one_does_not_block_it() -> None:
    dish = _dish(
        _side("White bun", "Brioche bun", name="Bun"),
        _side("Fries", "Salad", name="Side"),
    )

    found = keto_choice(dish, [CARB_CHOICE])

    assert found is not None
    assert found.group == "Side"


def test_no_choice_fact_gives_no_line() -> None:
    dish = _dish(_side("Fries", "Salad"))

    assert keto_choice(dish, []) is None
    assert keto_choice(dish, ["fixed_carb_side", "keto_core"]) is None


# --- A sauce group


def test_a_sauce_choice_replaces_the_sweet_sauce_line() -> None:
    sauces = _side("Teriyaki", "Chimichurri", "Garlic aioli", name="Choose a sauce")

    found = keto_choice(_dish(sauces), [SWEET_SAUCE_SEPARABLE])

    assert found is not None
    assert found.fact == SWEET_SAUCE_SEPARABLE
    assert found.values == ("Chimichurri", "Garlic aioli")


def test_a_hebrew_sauce_word_with_a_particle_is_a_sauce_group() -> None:
    sauces = _side("טריאקי", "צ'ימיצ'ורי", name="בחירת הרוטב")

    found = keto_choice(_dish(sauces, name="חזה עוף"), [SWEET_SAUCE_SEPARABLE])

    assert found is not None
    assert found.fact == SWEET_SAUCE_SEPARABLE


def test_carb_choice_wins_over_the_sweet_sauce_line() -> None:
    sauces = _side("Teriyaki", "Chimichurri", name="Sauce")

    found = keto_choice(_dish(sauces), [CARB_CHOICE, SWEET_SAUCE_SEPARABLE])

    assert found is not None
    assert found.fact == CARB_CHOICE


def test_a_side_group_does_not_replace_the_sweet_sauce_line() -> None:
    dish = _dish(_side("Fries", "Salad"))

    assert keto_choice(dish, [SWEET_SAUCE_SEPARABLE]) is None


# --- Length and language


def test_a_line_that_would_overflow_the_script_keeps_the_generic_line() -> None:
    long_value = "Salad " + "x" * 290
    dish = _dish(_side("Fries", long_value))

    assert keto_choice(dish, [CARB_CHOICE]) is None
    short = keto_choice(_dish(_side("Fries", "Salad " + "x" * 200)), [CARB_CHOICE])
    assert short is not None


def test_the_whole_script_is_measured_not_just_the_line() -> None:
    facts = list(templates.SCRIPT_FACT_ORDER)
    others = sum(
        utf16_len(templates.WAITER_LINES[f].en) + 1 for f in facts if f != CARB_CHOICE
    )
    fits = _MAX - others - utf16_len(_en(""))
    value = "Salad " + "y" * (fits - len("Salad "))
    assert keto_choice(_dish(_side("Fries", value)), facts) is not None
    assert keto_choice(_dish(_side("Fries", value + "y")), facts) is None


def test_a_hebrew_dish_gets_the_hebrew_line() -> None:
    dish = _dish(
        _side("צ'יפס", "סלט ירקות", "אורז", "ללא תוספת", name="תוספת לבחירה"),
        name="חזה עוף בגריל",
    )

    found = keto_choice(dish, [CARB_CHOICE])

    assert found is not None
    assert found.line == _he("סלט ירקות")


def test_an_english_dish_gets_the_english_line() -> None:
    found = keto_choice(_dish(_side("Fries", "Salad")), [CARB_CHOICE])

    assert found is not None
    assert found.line == _en("Salad")


# --- A real Wolt menu


def test_a_real_wolt_combo_keeps_the_generic_line() -> None:
    """Every mandatory carb group of the Hamosad combos is all carbs, except
    the drink choice, whose "grapes" (a juice) the rule vocabulary calls
    green. The drink group is skipped, so nothing is named."""
    menu = _hamosad()
    combos = [d for d in menu.all_dishes() if any(o.required for o in d.options)]
    assert combos
    for dish in combos:
        assert keto_choice(dish, [CARB_CHOICE]) is None, dish.name


def test_a_real_wolt_dish_with_a_keto_side_added_is_named() -> None:
    menu = _hamosad()
    (dish,) = [d for d in menu.all_dishes() if d.id == "61f01dab8a5a7858e6150890"]
    side = _side("צ'יפס", "סלט ירקות", name="תוספת לבחירה")
    dish = dish.model_copy(
        update={
            "options": [side if o.name == "תוספת לבחירה" else o for o in dish.options]
        }
    )

    found = keto_choice(dish, [CARB_CHOICE])

    assert found is not None
    assert found.line == _he("סלט ירקות")


# --- In the composed dish


def test_the_named_line_takes_the_place_of_the_generic_line_only() -> None:
    dish = _dish(_side("Fries", "Salad"))
    facts = ("keto_core", "in_bread", "carb_choice", "sweet_sauce_separable")

    found = compose_dish(dish, _decision(facts))

    assert found is not None
    assert found.modification == "\n".join(
        [
            templates.WAITER_LINES["in_bread"].en,
            _en("Salad"),
            templates.WAITER_LINES["sweet_sauce_separable"].en,
        ]
    )


def test_the_generic_line_stays_when_nothing_is_named() -> None:
    dish = _dish(_side("Fries", "Salad", required=None))

    found = compose_dish(dish, _decision(("keto_core", "carb_choice")))

    assert found is not None
    assert found.modification == templates.WAITER_LINES["carb_choice"].en


def test_a_sauce_choice_replaces_the_sweet_sauce_line_in_the_script() -> None:
    sauces = _side("Teriyaki", "Chimichurri", name="Sauce")
    facts = ("keto_core", "fixed_carb_side", "sweet_sauce_separable")

    found = compose_dish(_dish(sauces), _decision(facts))

    assert found is not None
    assert found.modification == "\n".join(
        [templates.WAITER_LINES["fixed_carb_side"].en, _en("Chimichurri")]
    )
    assert found.modification is not None
    assert utf16_len(found.modification) <= _MAX
