"""Replay of ``fixtures/golden/text_menu.json`` through ``text_menu.parse``.

Each golden entry is a pasted text, the name Dart gave the uncategorised
section, and the ``Menu`` ``TextMenuSource.parse`` answered with a fixed
clock (``null`` when the text holds no dish). The Python port must answer the
same, once both sides are written as canonical JSON (#326).
"""

import json
import re
import time
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import pytest

from app.keto.models import to_json
from app.keto.text_menu import (
    DART_PICTOGRAPH_PAIR,
    INLINE_PRICE_SOURCE,
    NOT_WS,
    PRICE_SUFFIX_SOURCE,
    WS,
    dart_iso8601,
    dart_upper_first,
    parse,
    starts_lowercase,
)
from app.keto.vocabulary import vocabulary

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "text_menu.json"
_ENTRIES: list[dict[str, Any]] = json.loads(_GOLDEN.read_text(encoding="utf-8"))
_GOLDEN_NOW = datetime(2026, 1, 1, tzinfo=UTC)


def _canonical(value: object) -> str:
    return json.dumps(value, sort_keys=True, ensure_ascii=False)


def _entry_id(index: int, entry: dict[str, Any]) -> str:
    first = entry["text"].split("\n", 1)[0][:30]
    return f"{index + 1:02d}-{first}-{entry['uncategorisedName']}"


def test_golden_is_not_empty() -> None:
    assert len(_ENTRIES) >= 40
    assert any(entry["menu"] is None for entry in _ENTRIES)
    assert any(entry["menu"] is not None for entry in _ENTRIES)


@pytest.mark.parametrize(
    "entry",
    _ENTRIES,
    ids=[_entry_id(index, entry) for index, entry in enumerate(_ENTRIES)],
)
def test_text_menu_matches_golden(entry: dict[str, Any]) -> None:
    menu = parse(
        entry["text"], now=_GOLDEN_NOW, uncategorised_name=entry["uncategorisedName"]
    )
    actual = None if menu is None else to_json(menu)
    assert _canonical(actual) == _canonical(entry["menu"])


def test_the_clock_may_be_a_ready_made_string() -> None:
    menu = parse("Steak\nSalmon", now="2026-01-01T00:00:00.000Z")
    assert menu is not None
    assert menu.fetched_at == "2026-01-01T00:00:00.000Z"


def test_the_default_section_name_is_pasted_menu() -> None:
    menu = parse("Steak\nSalmon", now=_GOLDEN_NOW)
    assert menu is not None
    assert menu.categories[0].name == "Pasted menu"


def test_one_word_and_nothing_else_is_no_menu() -> None:
    # #580: a lone word or a pasted link is not a menu; a priced word is.
    assert parse("hello", now=_GOLDEN_NOW) is None
    assert parse(" https://example.com \n", now=_GOLDEN_NOW) is None
    assert parse("Steak 89", now=_GOLDEN_NOW) is not None


def test_price_suffix_source_is_the_vocabulary_pattern_spelled_for_python() -> None:
    dart = vocabulary().pasted.pasted_price_suffix.pattern
    spelled = (
        dart.replace(r"\s", WS)
        .replace(r"\d", "[0-9]")
        .replace(DART_PICTOGRAPH_PAIR, r"[\U0001F000-\U0001FBFF]")
        .removesuffix("$")
        + r"\Z"
    )
    assert spelled == PRICE_SUFFIX_SOURCE
    re.compile(PRICE_SUFFIX_SOURCE)


def test_inline_price_source_is_the_vocabulary_pattern_spelled_for_python() -> None:
    # R5: a price in a line's middle, before the dish's description.
    dart = vocabulary().pasted.pasted_inline_price.pattern
    spelled = (
        dart.replace(r"[\d.,/]", "[0-9.,/]")
        .replace(r"\s", WS)
        .replace(r"\S", NOT_WS)
        .replace(r"\d", "[0-9]")
        .replace("|$)", r"|\Z)")
    )
    assert spelled == INLINE_PRICE_SOURCE
    re.compile(INLINE_PRICE_SOURCE)


@pytest.mark.parametrize(
    ("text", "names", "descriptions"),
    [
        # R5 T1: hours and an address are notices, a time is no price.
        (
            "רחוב הרצל 12, תל אביב\nפתוח א'-ה' 12:00-23:00\nשקשוקה 52\n"
            "מוגשת עד השעה 12:00\nסלט 42",
            ["רחוב הרצל 12, תל אביב", "פתוח א'-ה' 12:00-23:00", "שקשוקה", "סלט"],
            ["", "", "מוגשת עד השעה 12:00", ""],
        ),
        # R5 T4: words after a price are the description.
        (
            "סלט יווני 42  ש\"ח\nהמבורגר 68  כולל צ'יפס\nשניצל 60 ₪ - מוגש עם פירה",
            ["סלט יווני", "המבורגר", "שניצל"],
            ["", "כולל צ'יפס", "מוגש עם פירה"],
        ),
        # R5 T6: a dashed serving line describes the dashed dish.
        (
            "- סלמון בגריל 78\n- מוגש עם אורז ולימון\n- סלט ירוק 30",
            ["סלמון בגריל", "סלט ירוק"],
            ["מוגש עם אורז ולימון", ""],
        ),
    ],
)
def test_round_five_lines(text: str, names: list[str], descriptions: list[str]) -> None:
    menu = parse(text, now=_GOLDEN_NOW)
    assert menu is not None
    dishes = [dish for category in menu.categories for dish in category.dishes]
    assert [dish.name for dish in dishes] == names
    assert [dish.description for dish in dishes] == descriptions


@pytest.mark.parametrize(
    ("moment", "text"),
    [
        (datetime(2026, 1, 1, tzinfo=UTC), "2026-01-01T00:00:00.000Z"),
        (datetime(2026, 3, 4, 5, 6, 7, 8000, tzinfo=UTC), "2026-03-04T05:06:07.008Z"),
        (
            datetime(2026, 3, 4, 5, 6, 7, 8009, tzinfo=UTC),
            "2026-03-04T05:06:07.008009Z",
        ),
        (datetime(2026, 3, 4, 5, 6, 7), "2026-03-04T05:06:07.000"),
    ],
)
def test_dart_iso8601(moment: datetime, text: str) -> None:
    assert dart_iso8601(moment) == text


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        ("steak", "Steak"),
        ("éclair", "Éclair"),
        ("борщ", "Борщ"),
        ("ßeta", "ßeta"),
        ("ᾳx", "ᾼx"),
        ("\U00010428x", "\U00010428x"),
        ("ა", "ა"),
        ("שניצל", "שניצל"),
        ("", ""),
    ],
)
def test_dart_upper_first_is_dart_s_one_to_one_code_unit_mapping(
    text: str, expected: str
) -> None:
    assert dart_upper_first(text) == expected


@pytest.mark.parametrize(
    ("text", "expected"),
    [("é", True), ("ζ", True), ("a", True), ("A", False), ("א", False), ("", False),
     ("1", False), ("ʕ", True), ("\U0001df1f", False)],
)  # fmt: skip
def test_starts_lowercase(text: str, expected: bool) -> None:
    assert starts_lowercase(text) is expected


def _dish_names(text: str) -> list[str]:
    menu = parse(text, now=_GOLDEN_NOW)
    assert menu is not None
    return [dish.name for category in menu.categories for dish in category.dishes]


@pytest.mark.parametrize(
    ("text", "names"),
    [
        ("**Bold steak** with <b>fries</b> ₪68", ["Bold steak with fries"]),
        ("<script>alert(1)</script> chicken wings", ["chicken wings"]),
        # Priced: one unpriced word alone is no menu (#580).
        ('<STYLE type="x">p { color: red }</Style > Soup 28', ["Soup"]),
        ('<span class="dish">Salmon</span>  &  <em>rice</em><br/>', ["Salmon & rice"]),
        ("Steak\n<br/>\n<p></p>\nSalmon", ["Steak", "Salmon"]),
        ("Tuna <5g carbs", ["Tuna <5g carbs"]),
    ],
)
def test_markup_leaves_no_stray_characters(text: str, names: list[str]) -> None:
    # #600: the golden replay proves Dart's answer; these name the intent.
    assert _dish_names(text) == names


def test_a_markdown_bold_line_is_a_header() -> None:
    menu = parse("**סלטים**\nסלט יווני 48\n__Mains__\nSteak 98", now=_GOLDEN_NOW)
    assert menu is not None
    assert [category.name for category in menu.categories] == ["סלטים", "Mains"]


@pytest.mark.parametrize("piece", ["<script>", "<script>x</scrip", "<a ", "<a"])
def test_a_long_run_of_tags_reads_in_linear_time(piece: str) -> None:
    line = "Steak 45\nSalad " + piece * (200_000 // len(piece)) + "x"
    started = time.perf_counter()
    parse(line, now=_GOLDEN_NOW)
    assert time.perf_counter() - started < 2.0


@pytest.mark.parametrize("run", ["-", ":", ".", " ", " ."])
def test_a_long_run_of_marks_or_spaces_reads_in_linear_time(run: str) -> None:
    # The price separator takes a run of marks (dot leaders, #282); it may
    # only start where a run starts, or 200 KB of dashes takes minutes.
    line = "Steak 45\nSalad" + run * (200_000 // len(run)) + "x"
    started = time.perf_counter()
    parse(line, now=_GOLDEN_NOW)
    assert time.perf_counter() - started < 2.0
