"""``app.keto.language`` replays the golden ``menu_language.json`` (D40, #579).

Each entry records ``menuScriptTally`` (the Hebrew, Latin and other-script
dishes counted,
and whether only food was) and ``menuLanguageOf`` for one menu; the document
also records the Dart ``englishShareThreshold``.
"""

import json
from pathlib import Path
from typing import Any

import pytest

from app.keto.language import (
    ENGLISH_SHARE_THRESHOLD,
    MenuScriptTally,
    menu_language,
    menu_script_tally,
)
from app.keto.models import Dish, Menu, MenuCategory, VenueRef

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "menu_language.json"
_RAW: dict[str, Any] = json.loads(_GOLDEN.read_text(encoding="utf-8"))
_MENUS: list[dict[str, Any]] = _RAW["menus"]


def test_the_threshold_is_the_dart_one() -> None:
    assert ENGLISH_SHARE_THRESHOLD == _RAW["englishShareThreshold"]


@pytest.mark.parametrize("entry", _MENUS, ids=[entry["name"] for entry in _MENUS])
def test_every_golden_menu_has_the_dart_language(entry: dict[str, Any]) -> None:
    assert set(entry) == {
        "name",
        "menu",
        "hebrew",
        "latin",
        "otherScript",
        "foodOnly",
        "language",
    }
    menu = Menu.model_validate(entry["menu"])
    assert menu_script_tally(menu) == MenuScriptTally(
        hebrew=entry["hebrew"],
        latin=entry["latin"],
        food_only=entry["foodOnly"],
        other_script=entry["otherScript"],
    )
    assert menu_language(menu) == entry["language"]


def test_every_language_and_both_counts_are_exercised() -> None:
    assert {entry["language"] for entry in _MENUS} == {"he", "en", "unknown", "other"}
    assert {entry["foodOnly"] for entry in _MENUS} == {True, False}
    # The threshold itself: a tie stays Hebrew, one more Latin dish is not.
    by_name = {entry["name"]: entry for entry in _MENUS}
    assert by_name["tie_stays_hebrew"]["language"] == "he"
    assert by_name["one_over_the_tie"]["language"] == "en"
    # #632: any script but Hebrew is unserved; a half-Hebrew menu is served.
    assert by_name["cyrillic"]["language"] == "other"
    assert by_name["arabic"]["language"] == "other"
    assert by_name["cyrillic_with_latin_names"]["language"] == "other"
    assert by_name["hebrew_tie_with_cyrillic"]["language"] == "he"


def _menu(*names: str) -> Menu:
    return Menu(
        venue_ref=VenueRef(source="scan", platform_id="x"),
        currency="ILS",
        fetched_at="2026-01-01T00:00:00.000Z",
        categories=[
            MenuCategory(
                id="c",
                name="סרוק",
                dishes=[
                    Dish(id=f"d{i}", name=name, price=10.0, options=[])
                    for i, name in enumerate(names)
                ],
            )
        ],
    )


def test_a_hebrew_heading_does_not_make_an_english_menu_hebrew() -> None:
    # A pasted menu's first heading is named in the UI's language.
    assert menu_language(_menu("Steak", "Burger", "Salad")) == "en"
