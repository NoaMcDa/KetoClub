"""Tests for what the reader knows about a word's text (#506)."""

import pytest

from app.reading.words import (
    Word,
    has_hebrew,
    is_currency_token,
    is_leader,
    is_price_only,
    is_price_token,
    is_separator_token,
    is_unit_token,
    letter_counts,
    other_letter_count,
    script_of,
    without_bidi_marks,
)


@pytest.mark.parametrize(
    ("text", "script"),
    [
        ("סלט ירוק", "he"),
        ("Caesar salad", "la"),
        ("סלט Caesar", "la"),
        ("סלט ירוק Caesar", "he"),
        ("68 ₪", "none"),
        ("", "none"),
    ],
)
def test_the_script_of_a_text(text: str, script: str) -> None:
    assert script_of(text) == script


def test_letters_are_counted_by_script() -> None:
    assert letter_counts("סלט Caesar 12") == (3, 6)


@pytest.mark.parametrize(
    ("text", "count"),
    [
        ("Борщ 45", 4),
        ("سلطة", 4),
        ("סלט Caesar 12 Борщ", 4),
        ("סלט Caesar × ÷ 12", 0),
        ("", 0),
    ],
)
def test_other_letters_are_neither_hebrew_nor_latin(text: str, count: int) -> None:
    assert other_letter_count(text) == count
    assert has_hebrew("Caesar סלט")
    assert not has_hebrew("Caesar 12")


def test_bidi_marks_are_removed() -> None:
    assert without_bidi_marks("‏סלט‎ ‫ירוק‬⁦") == "סלט ירוק"


@pytest.mark.parametrize(
    "text",
    ["65", "65₪", "₪65", "65 ", "29/48", "(45)", "18.50", "₪4", "48,-", "NIS52", "45."],
)
def test_a_price(text: str) -> None:
    assert is_price_token(text)


@pytest.mark.parametrize(
    "text",
    ["4", "(4.4", "45)", "12345", "salad", "₪", "", "2x"],
)
def test_not_a_price(text: str) -> None:
    assert not is_price_token(text)


@pytest.mark.parametrize("text", ["₪", "NIS", 'ש"ח', "ש״ח", "shekels", "(₪)"])
def test_a_currency(text: str) -> None:
    assert is_currency_token(text)


def test_separators_leaders_and_units() -> None:
    assert (
        is_separator_token("/") and is_separator_token("|") and is_separator_token("—")
    )
    assert not is_separator_token("a/b")
    assert is_leader(".....") and is_leader("___") and not is_leader(".")
    for unit in ("g", "gr", "grams", "ml", "גרם", "יח'", 'ק"ג', "pcs."):
        assert is_unit_token(unit), unit
    assert not is_unit_token("garlic")


def test_a_run_that_is_only_a_price() -> None:
    assert is_price_only(["68"])
    assert is_price_only(["₪", "68"])
    assert is_price_only(["29", "/", "48"])
    assert not is_price_only(["₪"])
    assert not is_price_only(["Salmon", "68"])
    assert not is_price_only([])


def test_a_word_has_a_height_and_a_centre() -> None:
    word = Word("salmon", 10, 20, 50, 30, 10)

    assert word.height == 10
    assert word.center_y == 25
    assert Word("x", 0, 5, 1, 5, 0).height > 0
