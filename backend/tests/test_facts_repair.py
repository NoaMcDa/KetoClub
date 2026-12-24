"""What the server mends in a model's record, and what it still refuses
(``docs/DIET_PROFILES.md``, section 3.6). Every dish is invented."""

import copy
import re
from random import Random
from typing import Any

import pytest

from app.facts.names import SEVERITY, Profile, Verdict
from app.facts.profiles import verdict
from app.facts.record import DishFacts, _build, _shape_errors, parse, validate
from app.facts.repair import answer_errors, repair
from tests.fact_bakeoff_support import facts
from tests.test_diet_profiles_table import TABLE
from tests.test_diet_rules_fixture import _random_record

_MENDED = re.compile(
    r"carb tags: coated with check_coating"
    r"|carb tags: carb_body with keto_core"
    r"|(dairy|sugar)_kind: missing on a dish with \w+"
    r"|\w+ is stronger than \w+"
)
"""The refusals that :func:`repair` always removes."""


def _coated(**changes: Any) -> dict[str, Any]:
    """A crispy chicken whose coating is written."""
    return facts(
        **{
            "meat": "core",
            "gluten": "core",
            "grains": "core",
            "refined_grain": "core",
            "carb_load": "moderate",
            "carb_facts": ["keto_core", "coated"],
            **changes,
        }
    )


@pytest.mark.parametrize(
    ("broken", "mended"),
    [
        (
            _coated(carb_flags=["check_coating", "check_binder"]),
            _coated(carb_flags=["check_binder"]),
        ),
        (
            facts(carb_facts=["keto_core", "carb_body"], carb_load="high"),
            facts(carb_facts=["carb_body"], carb_load="high"),
        ),
        (
            facts(dairy="possible"),
            facts(dairy="possible", dairy_kind="other"),
        ),
        (
            facts(added_sugar="possible", sugar_kind="none"),
            facts(added_sugar="possible", sugar_kind="other"),
        ),
        (
            facts(processed_meat="core", meat="possible"),
            facts(processed_meat="core", meat="core"),
        ),
        (
            facts(meat="core", egg="possible", option_exists=["meat", "egg"]),
            facts(meat="core", egg="possible", option_exists=[]),
        ),
    ],
)
def test_a_contradiction_with_one_careful_reading_is_mended(
    broken: dict[str, Any], mended: dict[str, Any]
) -> None:
    given = copy.deepcopy(broken)
    assert validate(broken) != []
    assert repair(broken) == mended
    assert answer_errors(mended) == []
    assert broken == given, "the model's own answer is left as it is"


@pytest.mark.parametrize(
    "broken",
    [
        # The words may prove that the group is there.
        facts(evidence={"egg": "ביצה"}),
        facts(option_exists=["egg"]),
        facts(dairy_kind="butter"),
        # A guess would be needed: how much starch, or where the sugar is.
        facts(carb_facts=["carb_body"], carb_load="trace"),
        facts(carb_load="high"),
        facts(carb_load="unknown"),
        facts(honey="core"),
        facts(honey="removable"),
        facts(carb_facts=["sweet_sauce_separable"]),
        # Mending would drop a caution.
        facts(carb_facts=["missing_info", "coated"], carb_load="moderate"),
        facts(carb_facts=["adjustable_drink"]),
        facts(item_type="drink", carb_facts=["in_bread"]),
        # With no ``keto_core`` it says that the bread cannot go.
        facts(item_type="dip", carb_facts=["in_bread"]),
        facts(item_type="not_a_dish", carb_load="unknown"),
    ],
)
def test_what_needs_a_guess_stays_refused(broken: dict[str, Any]) -> None:
    assert repair(broken) == broken
    assert answer_errors(broken) != []


def test_the_bread_of_a_dip_lies_beside_it() -> None:
    given = facts(
        item_type="dip",
        gluten="removable",
        grains="removable",
        carb_facts=["keto_core", "in_bread"],
    )
    fixed = repair(given)
    assert fixed["carb_facts"] == ["keto_core", "fixed_carb_side"]
    assert fixed["groups"] == given["groups"]
    assert answer_errors(fixed) == []
    both = {**given, "carb_facts": ["keto_core", "in_bread", "fixed_carb_side"]}
    assert repair(both)["carb_facts"] == ["keto_core", "fixed_carb_side"]


def test_missing_words_are_copied_from_the_wider_or_paired_group() -> None:
    given = _coated(
        processed_meat="core",
        fish_seafood="removable",
        shellfish="removable",
        evidence={"gluten": "ציפוי", "meat": "נקניק", "fish_seafood": "שרימפס"},
    )
    assert repair(given)["evidence"] == {
        "gluten": "ציפוי",
        "grains": "ציפוי",
        "refined_grain": "ציפוי",
        "meat": "נקניק",
        "processed_meat": "נקניק",
        "fish_seafood": "שרימפס",
        "shellfish": "שרימפס",
    }


@pytest.mark.parametrize(
    "given",
    [
        # Nothing to say about a group that is not there.
        facts(gluten="core", evidence={"gluten": "רוטב סויה"}),
        # The words the model gave stay.
        facts(
            gluten="removable",
            grains="removable",
            evidence={"gluten": "פיתה", "grains": "קרוטונים"},
        ),
        # Another role is another part of the dish: the soy sauce is not the
        # rice, and nobody should ask for the burger without the burger.
        facts(gluten="core", grains="removable", evidence={"gluten": "רוטב סויה"}),
        facts(meat="core", processed_meat="removable", evidence={"meat": "קציצה"}),
    ],
)
def test_words_that_may_name_another_food_are_not_copied(
    given: dict[str, Any],
) -> None:
    assert repair(given) == given


def _severities(dish: DishFacts) -> list[int]:
    return [
        SEVERITY[verdict(dish, profile, delivery).verdict]
        for profile in Profile
        for delivery in (False, True)
    ]


def test_repair_never_makes_a_verdict_more_permissive() -> None:
    rng = Random(20261223)
    repaired = valid = 0
    for _ in range(12_000):
        given = _random_record(rng)
        if _shape_errors(given):
            continue
        errors = validate(given)
        mended = repair(given)
        after = validate(mended)
        assert not any(_MENDED.fullmatch(error) for error in after)
        if not errors:
            assert after == []
            valid += 1
        elif not after:
            repaired += 1
        # Also for a record that is refused: against what it says itself.
        assert all(
            now >= before
            for before, now in zip(
                _severities(_build(given)), _severities(_build(mended)), strict=True
            )
        ), given
        assert repair(mended) == mended
    assert valid > 200
    assert repaired > 200


def test_a_table_dish_is_left_as_it_is_and_accepted() -> None:
    for row in TABLE:
        assert answer_errors(row.record()) == [], row.name
        assert _severities(parse(repair(row.record()))) == _severities(
            parse(row.record())
        )


# --- A grain that no carb fact places -----------------------------------------


def _stuffed_cabbage(**changes: Any) -> dict[str, Any]:
    """Cabbage rolls stuffed with rice, the rice said only as a group."""
    return facts(
        **{
            "grains": "core",
            "refined_grain": "core",
            "carb_facts": ["keto_core"],
            **changes,
        }
    )


@pytest.mark.parametrize(
    "changes",
    [
        {},
        {"carb_load": "moderate"},
        # Keto asks, but low carb would still say it fits.
        {"carb_flags": ["check_sugar_or_starch"]},
    ],
)
def test_a_core_grain_nobody_placed_is_refused(changes: dict[str, Any]) -> None:
    given = _stuffed_cabbage(**changes)
    assert validate(given) == []
    assert repair(given) == given
    assert answer_errors(given) == [
        "grains: core on a dish with no carb fact that says where"
    ]


@pytest.mark.parametrize(
    "changes",
    [
        {"grains": "possible", "refined_grain": "possible"},
        {"carb_facts": ["sweet_or_starch_cooked_in"], "carb_load": "high"},
        {"carb_facts": ["keto_core", "coated"], "carb_load": "moderate"},
        {"carb_facts": ["keto_core", "in_bread"]},
        # Both already answer "with a change", never "fits".
        {"carb_facts": ["keto_core", "fixed_carb_side"]},
        {"carb_facts": ["missing_info"], "carb_load": "unknown"},
        {"item_type": "drink", "carb_facts": []},
    ],
)
def test_a_grain_that_is_placed_or_never_fits_is_accepted(
    changes: dict[str, Any],
) -> None:
    assert answer_errors(_stuffed_cabbage(**changes)) == []


def test_no_accepted_dish_with_an_unplaced_core_grain_fits() -> None:
    rng = Random(7)
    seen = 0
    for _ in range(12_000):
        given = _random_record(rng)
        given["groups"]["grains"] = "core"
        if answer_errors(given):
            continue
        dish = parse(given)
        if dish.item_type != "dish" or dish.carb_facts & {
            "carb_body",
            "coated",
            "sweet_or_starch_cooked_in",
            "in_bread",
        }:
            continue
        seen += 1
        for profile in ("keto", "low_carb"):
            assert verdict(dish, profile).verdict is not Verdict.SUITABLE, given
    assert seen > 20


def test_a_broken_record_keeps_its_own_reasons() -> None:
    assert answer_errors(["dish"]) == ["not an object"]
