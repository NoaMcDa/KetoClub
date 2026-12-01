"""The text Keton reads for one dish, byte for byte as training built it (#521)."""

import importlib.util
import json
from pathlib import Path
from types import ModuleType
from typing import Any

import pytest

from app.keto.models import VenueRef
from app.model.dish_input import KetonDishInput, validate
from app.model.dish_text import (
    MANDATORY_MARK,
    PAID_MARK,
    TEXT_FORMAT_VERSION,
    dish_text,
    options_text,
)
from app.model.sources.wolt import dish_inputs as wolt_dish_inputs
from app.platforms.wolt_menu import map_wolt_menu

_BACKEND = Path(__file__).resolve().parents[1]
_ROWS_PATH = _BACKEND / "tests" / "fixtures" / "model" / "dish_text_rows.json"
_GOLDEN = _BACKEND / "tests" / "fixtures" / "golden" / "wolt_menu.json"
_TOOL = _BACKEND / "tools" / "build_dish_text_fixture.py"

_DOCUMENT: dict[str, Any] = json.loads(_ROWS_PATH.read_text(encoding="utf-8"))
_ROWS: list[dict[str, Any]] = _DOCUMENT["rows"]

MUST = MANDATORY_MARK + " "
PAID = PAID_MARK + " "


def _tool() -> ModuleType:
    spec = importlib.util.spec_from_file_location("build_dish_text_fixture", _TOOL)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _dish(**fields: Any) -> KetonDishInput:
    raw: dict[str, Any] = {
        "category": "עיקריות",
        "name": "סטייק",
        "description": "על הגריל",
        "options": [],
        **fields,
    }
    result = validate(raw)
    assert isinstance(result, KetonDishInput), result
    return result


def _group(
    label: str, required: bool | None, *values: tuple[str, bool | None]
) -> dict[str, Any]:
    return {
        "label": label,
        "required": required,
        "values": [{"name": name, "paid": paid} for name, paid in values],
    }


def _options_line(dish: KetonDishInput) -> str:
    return dish_text(dish).split("\n")[3]


# The fixture rows: the training code's own output.


@pytest.mark.parametrize(
    "row", _ROWS, ids=[f"{row['source']}/{row['id']}" for row in _ROWS]
)
def test_every_fixture_row_matches_the_training_text_byte_for_byte(
    row: dict[str, Any],
) -> None:
    dish = validate(row["input"])

    assert isinstance(dish, KetonDishInput), dish
    assert dish_text(dish).encode("utf-8") == row["text"].encode("utf-8")


def test_the_fixture_records_the_command_that_built_it() -> None:
    assert "tools/build_dish_text_fixture.py" in _DOCUMENT["note"]


_SKIPPED: list[dict[str, str]] = _DOCUMENT["skipped"]

# The dishes the training code cannot read, and why. The golden payload
# ``synthetic_required_and_paid`` (#516) holds malformed option data on
# purpose; the training code in ml/tags was never written for it and is not
# changed. Listed here by hand so a new skip fails this test until someone
# looks at it.
_EXPECTED_SKIPS = [
    (
        "synthetic_required_and_paid",
        "i4",
        "TypeError: '>=' not supported between instances of 'str' and 'int'",
    ),
    (
        "synthetic_required_and_paid",
        "i5",
        "AttributeError: 'str' object has no attribute 'get'",
    ),
]


def test_the_fixture_covers_every_dish_of_every_golden_wolt_menu() -> None:
    """Every dish the mapper keeps is either a row or a named skip: none is
    lost silently, and only the skips listed above are allowed."""
    entries = json.loads(_GOLDEN.read_text(encoding="utf-8"))
    with_menu = [entry for entry in entries if entry["menu"]]

    for entry in with_menu:
        expected = [
            dish["id"]
            for category in entry["menu"]["categories"]
            for dish in category["dishes"]
        ]
        skipped = {s["id"] for s in _SKIPPED if s["source"] == entry["name"]}
        got = [row["id"] for row in _ROWS if row["source"] == entry["name"]]
        assert got == [i for i in expected if i not in skipped], entry["name"]
        assert skipped <= set(expected), entry["name"]
    assert [(s["source"], s["id"], s["reason"]) for s in _SKIPPED] == (_EXPECTED_SKIPS)
    for source, item_id, reason in _EXPECTED_SKIPS:
        assert f"{source}/{item_id} ({reason})" in _DOCUMENT["note"]
    hamosad = [r for r in _ROWS if r["source"] == "wolt_hamosad_menu.json"]
    assert len(hamosad) == 56
    synthetic = [r for r in _ROWS if r["source"] == "synthetic_required_and_paid"]
    assert [r["id"] for r in synthetic] == ["i1", "i2", "i3", "i6", "i7"]


def test_the_fixture_is_what_the_tool_writes_from_the_training_code() -> None:
    assert _tool().build() == _DOCUMENT


def test_the_rows_exercise_both_marks_and_unmarked_groups() -> None:
    texts = "".join(row["text"] for row in _ROWS)

    assert MANDATORY_MARK in texts
    assert PAID_MARK in texts
    assert any(row["input"]["options"] == [] for row in _ROWS)


# Hand-written cases.


def test_the_format_version_is_a_string() -> None:
    assert TEXT_FORMAT_VERSION == "1"


def test_four_lines_with_hebrew_labels() -> None:
    assert dish_text(_dish()) == (
        "קטגוריה: עיקריות\nמנה: סטייק\nתיאור: על הגריל\nאפשרויות: "
    )


def test_an_empty_description_keeps_its_label_and_one_space() -> None:
    assert dish_text(_dish(description="")).split("\n")[2] == "תיאור: "


def test_a_blank_description_collapses_to_nothing() -> None:
    assert dish_text(_dish(description=" \t\n ")).split("\n")[2] == "תיאור: "


def test_no_options_keeps_the_label_and_one_space() -> None:
    assert _options_line(_dish(options=[])) == "אפשרויות: "


def test_every_mark_null_writes_unmarked_groups() -> None:
    dish = _dish(
        options=[
            _group("תוספת", None, ("פירה", None), ("סלט", None)),
            _group("רוטב", None, ("פטריות", None)),
        ]
    )

    assert _options_line(dish) == "אפשרויות: תוספת: פירה, סלט; רוטב: פטריות"


def test_a_required_group_is_mandatory() -> None:
    dish = _dish(options=[_group("תוספת", True, ("פירה", False), ("סלט", False))])

    assert _options_line(dish) == f"אפשרויות: {MUST}תוספת: פירה, סלט"


def test_an_optional_group_whose_every_value_is_paid_is_a_paid_extra() -> None:
    dish = _dish(options=[_group("תוספות", False, ("ביצה", True), ("אבוקדו", True))])

    assert _options_line(dish) == f"אפשרויות: {PAID}תוספות: ביצה, אבוקדו"


def test_mandatory_wins_over_paid() -> None:
    dish = _dish(options=[_group("גודל", True, ("200 גרם", True), ("300", True))])

    assert _options_line(dish) == f"אפשרויות: {MUST}גודל: 200 גרם, 300"


def test_required_null_with_every_value_paid_is_a_paid_extra() -> None:
    dish = _dish(options=[_group("תוספות", None, ("ביצה", True), ("בייקון", True))])

    assert _options_line(dish) == f"אפשרויות: {PAID}תוספות: ביצה, בייקון"


def test_required_false_with_one_value_paid_null_is_unmarked() -> None:
    dish = _dish(options=[_group("תוספות", False, ("ביצה", True), ("בייקון", None))])

    assert _options_line(dish) == "אפשרויות: תוספות: ביצה, בייקון"


def test_one_free_value_leaves_the_group_unmarked() -> None:
    dish = _dish(options=[_group("רטבים", False, ("איולי", True), ("צ'ילי", False))])

    assert _options_line(dish) == "אפשרויות: רטבים: איולי, צ'ילי"


def test_a_blank_value_is_dropped_before_the_mark_is_judged() -> None:
    dish = _dish(
        options=[
            _group("תוספות", False, ("ביצה", True), (" \t", False), ("", None)),
        ]
    )

    assert _options_line(dish) == f"אפשרויות: {PAID}תוספות: ביצה"


def test_a_group_left_empty_is_dropped_even_when_required() -> None:
    dish = _dish(
        options=[
            _group("הערות", True, ("", None), (" ", True)),
            _group("ריק", None),
            _group("תוספת", None, ("סלט", False)),
        ]
    )

    assert _options_line(dish) == "אפשרויות: תוספת: סלט"


def test_every_group_dropped_leaves_an_empty_options_line() -> None:
    dish = _dish(options=[_group("הערות", True, ("  ", True))])

    assert options_text(dish) == ""
    assert _options_line(dish) == "אפשרויות: "


def test_a_blank_label_is_kept() -> None:
    dish = _dish(options=[_group("", None, ("סלט", False))])

    assert _options_line(dish) == "אפשרויות: : סלט"


def test_a_direction_mark_in_the_name_is_kept() -> None:
    name = "‫פרגית‬ ‏על האש‎ ⁨חריף⁩"
    dish = _dish(name=name, category="‏גריל", description="‪טרי‬")

    lines = dish_text(dish).split("\n")
    assert lines[0] == "קטגוריה: ‏גריל"
    assert lines[1] == f"מנה: {name}"
    assert lines[2] == "תיאור: ‪טרי‬"


def test_a_direction_mark_in_an_option_is_removed() -> None:
    marks = "‪‫‬‭‮⁦⁧⁨⁩‎‏"
    dish = _dish(options=[_group(f"‫מידת{marks} עשייה‬", None, (f"‏מדיום{marks}", None))])

    assert _options_line(dish) == "אפשרויות: מידת עשייה: מדיום"


def test_a_value_of_direction_marks_only_is_kept_then_cleaned_away() -> None:
    # Training judged blankness before cleaning: U+200F is not whitespace.
    dish = _dish(options=[_group("תוספת", None, ("‏", None), ("סלט", None))])

    assert _options_line(dish) == "אפשרויות: תוספת: , סלט"


def test_other_invisible_characters_in_an_option_are_kept() -> None:
    dish = _dish(options=[_group("תוספת", None, ("סל‍ט", None))])

    assert _options_line(dish) == "אפשרויות: תוספת: סל‍ט"


def test_a_tab_a_newline_and_a_no_break_space_collapse_to_one_space() -> None:
    dish = _dish(
        category=" עיקריות\tמהגריל ",
        name="סטייק\nאנטריקוט",
        description="300 גרם \t\n עם  פירה",
        options=[_group("תו\tספת", None, ("פי רה", None), ("סל\nט", None))],
    )

    assert dish_text(dish) == (
        "קטגוריה: עיקריות מהגריל\n"
        "מנה: סטייק אנטריקוט\n"
        "תיאור: 300 גרם עם פירה\n"
        "אפשרויות: תו ספת: פי רה, סל ט"
    )


def test_an_english_dish_keeps_the_hebrew_labels_and_marks() -> None:
    dish = _dish(
        category="Burgers",
        name="Classic Burger",
        description="Beef patty, pickles",
        options=[
            _group("Bun", True, ("Brioche", False), ("Lettuce wrap", False)),
            _group("Cheese", False, ("Cheddar", True)),
        ],
    )

    assert dish_text(dish) == (
        "קטגוריה: Burgers\n"
        "מנה: Classic Burger\n"
        "תיאור: Beef patty, pickles\n"
        f"אפשרויות: {MUST}Bun: Brioche, Lettuce wrap; {PAID}Cheese: Cheddar"
    )


def test_the_hand_written_cases_agree_with_the_training_functions() -> None:
    """Replays a few hand-written dishes through ``ml/tags`` directly."""
    tool = _tool()
    groups_of, text, text_of = tool._training_functions()
    raw = {
        "categories": [{"id": "c", "name": "‏גריל\t", "item_ids": ["i"]}],
        "options": [
            {
                "id": "o1",
                "name": "תוספות",
                "values": [
                    {"name": "ביצה‏", "price": 300},
                    {"name": " ", "price": 0},
                ],
            },
            {"id": "o2", "name": "ריק", "values": [{"name": ""}]},
            {"id": "o3", "name": "גודל", "values": [{"name": "גדול", "price": 900}]},
        ],
        "items": [
            {
                "id": "i",
                "name": "סטייק ‫חריף‬",
                "description": "",
                "options": [
                    {"option_id": "o1"},
                    {"option_id": "o2"},
                    {
                        "option_id": "o3",
                        "multi_choice_config": {"total_range": {"min": 1}},
                    },
                ],
            }
        ],
    }
    expected = text_of(
        {
            "category": "‏גריל\t",
            "name": "סטייק ‫חריף‬",
            "description": "",
            "options": text(groups_of(raw)["i"], True),
        }
    )
    dish = validate(tool.dish_input("‏גריל\t", raw["items"][0], raw))

    assert isinstance(dish, KetonDishInput)
    assert dish_text(dish) == expected


# The whole Wolt chain (#521 task 8, with #516 merged).

_GOLDEN_WITH_MENU: list[dict[str, Any]] = [
    entry
    for entry in json.loads(_GOLDEN.read_text(encoding="utf-8"))
    if entry["menu"] is not None
]


@pytest.mark.parametrize(
    "entry", _GOLDEN_WITH_MENU, ids=[e["name"] for e in _GOLDEN_WITH_MENU]
)
def test_the_wolt_chain_serves_the_training_text_byte_for_byte(
    entry: dict[str, Any],
) -> None:
    """Raw payload -> ``map_wolt_menu`` -> the Wolt converter -> ``dish_text``
    equals the training code's text for every dish training can read.

    The dishes training cannot read (``_EXPECTED_SKIPS``) have no training
    text to compare with; they are served anyway, and must still convert to
    a valid input.
    """
    menu = map_wolt_menu(
        entry["raw"],
        ref=VenueRef.model_validate(entry["ref"]),
        fetched_at=entry["fetchedAt"],
    )
    assert menu is not None
    expected = {row["id"]: row for row in _ROWS if row["source"] == entry["name"]}
    skipped = {s["id"] for s in _SKIPPED if s["source"] == entry["name"]}

    served = wolt_dish_inputs(menu)

    assert [i for i, _ in served if i not in skipped] == list(expected)
    for dish_id, dish in served:
        assert isinstance(dish, KetonDishInput), (dish_id, dish)
        if dish_id in skipped:
            continue
        row = expected[dish_id]
        assert dish_text(dish).encode("utf-8") == row["text"].encode("utf-8")
        assert dish.model_dump(mode="json") == row["input"]


def test_the_wolt_chain_covers_the_real_menu_and_the_new_facts() -> None:
    names = [entry["name"] for entry in _GOLDEN_WITH_MENU]

    assert "wolt_hamosad_menu.json" in names
    assert "synthetic_required_and_paid" in names
