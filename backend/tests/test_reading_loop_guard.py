"""Tests for the loop guard (#566): a reader's repetition loops cut out, an
honest menu page left alone. Every line here is invented."""

from app.reading.loop_guard import (
    MAX_COPIES,
    GuardResult,
    guard,
    guard_page,
    squeeze,
)
from app.reading.surya_blocks import SuryaBlock, SuryaPage

MENU_PAGE = (
    "Starters",
    "Green salad with lemon",
    "42",
    "Tomato salad with olive oil",
    "38",
    "Grilled salmon salad",
    "64",
    "Mains",
    "Grilled chicken, green salad on the side",
    "72",
    "Grilled steak, green salad on the side",
    "98",
    "סלט ירוק עם לימון",
    "42",
    "סלט עגבניות עם שמן זית",
    "38",
    "₪ 38",
    "₪ 38",
    "₪ 38",
    "₪ 38",
)
"""An invented page: the same words (salad, grilled, green, "on the side")
on many dishes, and the same price many times."""


def test_a_run_inside_a_line_is_kept_once() -> None:
    assert squeeze("Omelette omelette omelette omelette") == "Omelette omelette"
    assert squeeze("Steak ha ha ha ha ha frites") == "Steak ha frites"
    assert squeeze("סלטסלטסלטסלט ירוק") == "סלט ירוק"
    assert guard(["Chips, chips, chips, chips, chips"]) == GuardResult(
        ("Chips, chips",), removed=0, shortened=1
    )


def test_a_run_of_two_copies_is_left_alone() -> None:
    assert squeeze("Bora Bora salad") == "Bora Bora salad"
    assert squeeze("Mahi mahi") == "Mahi mahi"


def test_a_line_repeated_ten_times_is_kept_three_times() -> None:
    lines = ["Green salad with lemon"] * 10

    result = guard(lines)

    assert result.lines == ("Green salad with lemon",) * MAX_COPIES
    assert result.removed == 7
    assert result.shortened == 0


def test_a_page_of_one_line_200_times_comes_out_as_at_most_three() -> None:
    result = guard(["Grilled halloumi with za'atar"] * 200)

    assert len(result.lines) <= 3
    assert result.removed == 197


def test_copies_count_once_squeezed_and_trimmed() -> None:
    lines = ["Fish soup", "  Fish soup ", "Fish soup soup soup", "Fish soup"]

    result = guard(lines)

    assert result.lines == ("Fish soup", "  Fish soup ", "Fish soup")
    assert result.removed == 1
    assert result.shortened == 1


def test_a_normal_menu_page_passes_through_unchanged() -> None:
    result = guard(MENU_PAGE)

    assert result == GuardResult(MENU_PAGE, removed=0, shortened=0)


def test_short_lines_are_never_removed() -> None:
    lines = ["42", "Tea", "-", "1/2", "₪ 38"] * 6

    assert guard(lines).lines == tuple(lines)


def test_an_empty_page() -> None:
    assert guard([]) == GuardResult(())
    assert guard_page(SuryaPage(1, 10.0, 10.0, ())) == (
        SuryaPage(1, 10.0, 10.0, ()),
        GuardResult(()),
    )


def test_a_page_keeps_its_blocks_and_counts_copies_across_them() -> None:
    loop = "Chocolate cake with cream"
    first = SuryaBlock(("Desserts", loop), 1.0, 2.0, 3.0, 4.0, "text")
    second = SuryaBlock((loop, loop, "36"), 5.0, 6.0, 7.0, 8.0, "table")
    third = SuryaBlock((loop, loop), from_tesseract=True)
    untouched = SuryaBlock(("Espresso", "12"), 9.0, 9.0, 9.5, 9.5, "text")
    page = SuryaPage(2, 800.0, 600.0, (first, second, third, untouched), True)

    guarded, result = guard_page(page)

    assert guarded.page == 2
    assert (guarded.width, guarded.height, guarded.partly_read) == (800, 600, True)
    assert guarded.blocks == (
        first,
        SuryaBlock((loop, loop, "36"), 5.0, 6.0, 7.0, 8.0, "table"),
        untouched,
    )
    assert guarded.blocks[0] is first
    assert result.removed == 2
    assert result.lines == tuple(guarded.lines())


def test_a_squeezed_line_keeps_its_block_box_and_label() -> None:
    block = SuryaBlock(("Pita pita pita pita",), 1.0, 2.0, 3.0, 4.0, "text", True)

    guarded, result = guard_page(SuryaPage(1, 5.0, 5.0, (block,)))

    assert guarded.blocks == (
        SuryaBlock(("Pita pita",), 1.0, 2.0, 3.0, 4.0, "text", True),
    )
    assert (result.removed, result.shortened) == (0, 1)
