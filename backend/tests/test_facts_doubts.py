"""A fact the reader was not sure of becomes a question (D90). Every dish is
invented."""

import copy
from typing import Any

import pytest

from app.facts.doubts import ASKED, DOUBTS, with_doubts
from app.facts.menu_words import MenuLine
from app.facts.names import Profile, Verdict
from app.facts.profiles import verdict
from app.facts.reading import as_kept
from app.facts.record import parse
from app.facts.repair import answer_errors
from tests.fact_bakeoff_support import facts

PLAIN = MenuLine(name="ירקות של הבית")
ORDER = [Verdict.SUITABLE, Verdict.MODIFIABLE, Verdict.NOT_SUITABLE]


def _answers(record: dict[str, Any]) -> dict[Profile, Verdict]:
    read = parse(record)
    return {profile: verdict(read, profile).verdict for profile in Profile}


def _asked(record: dict[str, Any], *doubts: str) -> dict[str, Any]:
    before = copy.deepcopy(record)
    fixed = with_doubts(record, PLAIN, doubts, record)
    assert record == before, "the record that was given is left as it is"
    assert answer_errors(fixed) == []
    return fixed


def _changed(record: dict[str, Any], *doubts: str) -> set[str]:
    before, after = _answers(record), _answers(_asked(record, *doubts))
    for profile in Profile:
        if after[profile] != before[profile]:
            assert (before[profile], after[profile]) == tuple(ORDER[:2])
    return {p.value for p in Profile if after[p] != before[p]}


@pytest.mark.parametrize(
    ("doubt", "asks"),
    [
        ("gluten", {"gluten_free"}),
        ("dairy", {"dairy_free", "lactose_free", "vegan", "paleo"}),
        ("meat", {"vegetarian", "pescatarian", "vegan"}),
        ("fish_seafood", {"vegetarian", "vegan"}),
        ("shellfish", {"no_shellfish", "vegetarian", "vegan"}),
        ("egg", {"vegan"}),
    ],
)
def test_a_doubt_asks_on_the_preferences_that_its_fact_decides(
    doubt: str, asks: set[str]
) -> None:
    assert _changed(facts(), doubt) == asks


@pytest.mark.parametrize("doubt", ["food", "carbs", "protein", "added_sugar"])
def test_the_other_doubts_change_nothing(doubt: str) -> None:
    assert _asked(facts(), doubt) == facts()
    assert set(DOUBTS) - set(ASKED) == {"food", "carbs", "protein", "added_sugar"}


def test_what_does_not_fit_still_does_not() -> None:
    meat = facts(meat="core", protein_level="high")
    beside = facts(egg="removable")

    assert _asked(meat, "meat") == meat
    assert _asked(beside, "egg") == beside
    assert _changed(meat, "dairy", "fish_seafood", "egg") == {
        "dairy_free",
        "lactose_free",
        "paleo",
    }


@pytest.mark.parametrize("role", ["core", "removable", "possible"])
def test_a_light_dairy_may_have_a_heavier_one_beside_it(role: str) -> None:
    cheese = facts(dairy=role, dairy_kind="low_lactose")

    assert "lactose_free" in _changed(cheese, "dairy")
    assert (
        _answers(_asked(cheese, "dairy"))[Profile.DAIRY_FREE]
        == (_answers(cheese)[Profile.DAIRY_FREE])
    )


def test_an_item_that_is_no_dish_or_a_refused_record_is_left_alone() -> None:
    fee = facts(item_type="not_a_dish", protein_level="unknown", carb_load="unknown")
    broken = facts(dairy="core")

    assert _asked(fee, "gluten") == fee
    assert with_doubts(broken, PLAIN, ("egg",), broken) == broken


@pytest.mark.parametrize(
    ("line", "doubts"),
    [
        (MenuLine(name="תבשיל טבעוני"), ("meat", "fish_seafood", "dairy", "egg")),
        (MenuLine(name="Vegan stew"), ("shellfish", "dairy", "egg")),
        (MenuLine(name="תבשיל", description="ללא גלוטן"), ("gluten",)),
    ],
)
def test_the_menus_own_word_wins_over_a_doubt(
    line: MenuLine, doubts: tuple[str, ...]
) -> None:
    assert as_kept(facts(), line, doubts) == as_kept(facts(), line)


def test_a_group_that_the_words_took_away_does_not_come_back() -> None:
    line = MenuLine(name="ירקות", description="בחלב קוקוס")
    read = facts(dairy="core", dairy_kind="other", evidence={"dairy": "חלב קוקוס"})

    assert as_kept(read, line)["groups"]["dairy"] == "none"
    assert as_kept(read, line, ("dairy",)) == as_kept(read, line)


def test_what_the_table_already_asks_is_asked_once() -> None:
    line = MenuLine(name="מוסקה")

    assert as_kept(facts(), line)["groups"]["dairy"] == "possible"
    assert as_kept(facts(), line, ("dairy",)) == as_kept(facts(), line)
