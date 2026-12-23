"""A page's priced lines must be evidence of a menu before it reads as one (#577).

The golden corpus pins the Python port to Dart's ``WebsiteMenuLocator`` on
the four synthetic pages shaped like the sites QA round 1 reported (an events
calendar, a magazine's headlines, a review widget, a table of contents) and
on one case per rule; these tests pin what the website reader answers for
them, and the rules' edges, which the corpus does not.
"""

import json
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import pytest

from app.website.adapter import (
    MENU_NOT_FOUND,
    Failed,
    Located,
    NeedsFetch,
    finish_after_link,
    read_linked_page,
    read_page,
)
from app.website.locator import menu_text

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "website.json"
_ENTRIES: dict[str, dict[str, Any]] = {
    entry["name"]: entry for entry in json.loads(_GOLDEN.read_text(encoding="utf-8"))
}
_NOW = datetime(2026, 1, 1, tzinfo=UTC)
_HOME = "https://cafe-noir.example/"


@pytest.mark.parametrize(
    "name",
    [
        "not_a_menu_events_calendar.html",
        "not_a_menu_reviews.html",
        "not_a_menu_table_of_contents.html",
    ],
)
def test_priced_lines_that_are_not_a_menu_are_menu_not_found(name: str) -> None:
    html = _ENTRIES[name]["html"]
    assert menu_text(html) is None
    assert read_page(html, _HOME, now=_NOW) == Failed(MENU_NOT_FOUND)


def test_a_news_page_with_a_menu_link_to_an_article_is_menu_not_found() -> None:
    html = _ENTRIES["not_a_menu_news_headlines.html"]["html"]
    pending = read_page(html, _HOME, now=_NOW)
    assert isinstance(pending, NeedsFetch)
    assert pending.url.to_string() == f"{_HOME}articles/olive-oil-festival"
    # The headlines are no fallback: nothing of the page itself is read.
    assert pending.fallback is None
    article = (
        "<h1>Olive oil festival</h1><p>Six dishes from 46 NIS a dish, every "
        "weekend this month.</p>"
    )
    linked = read_linked_page(article, pending.url, now=_NOW)
    assert finish_after_link(pending, linked) == Failed(MENU_NOT_FOUND)


@pytest.mark.parametrize(
    "name",
    [
        "menu_page_inline_prices.html",
        "menu_page_separate_prices.html",
        "name_price_description_menu.html",
        "price_label_menu.html",
        "menu_page_double_slash_prices.html",
    ],
)
def test_every_real_menu_fixture_still_reads(name: str) -> None:
    reading = read_page(_ENTRIES[name]["html"], _HOME, now=_NOW)
    # Two of them also link to a /menu page: their own text is the fallback.
    if isinstance(reading, NeedsFetch):
        reading = reading.fallback
    assert isinstance(reading, Located)


def _with_two_dishes(extra: str) -> str | None:
    """Two priced dishes that are evidence of a menu, then ``extra``."""
    return menu_text(f"<p>Steak 90</p><p>Salmon 80</p>{extra}")


def test_a_third_dish_makes_a_menu_of_two() -> None:
    assert _with_two_dishes("<p>Burger 60</p>") is not None
    assert _with_two_dishes("") is None


@pytest.mark.parametrize(
    ("line", "counts"),
    [
        ("Opening night 2026", False),
        ("Opening night 1900", False),
        ("Rated 4.8", False),
        ("Extra egg 5", False),
        ("Burger 81", False),  # 80 then 81: a count
        ("Cellar 2100", True),
        ("Cellar 1899", True),
        ("Extra egg 5.5", True),
        ("Burger 80.5", True),
        ("Burger 82", True),
        ("Espresso ₪4", True),
        ("Port 1977 NIS", True),
        ("Burger price: 81", True),
    ],
)
def test_a_year_a_rating_or_a_count_is_not_a_price_unless_marked(
    line: str, counts: bool
) -> None:
    assert (_with_two_dishes(f"<p>{line}</p>") is not None) is counts


def test_a_count_runs_through_prices_on_their_own_lines_too() -> None:
    days = (
        "<p>Yoga</p><p>14</p><p>Pilates</p><p>15</p><p>Running</p><p>16</p>"
        "<p>Swimming</p><p>17</p>"
    )
    assert menu_text(days) is None
    assert menu_text(days.replace("15", "25", 1)) is not None


@pytest.mark.parametrize(
    ("line", "counts"),
    [
        ("ו 60", False),
        ("Book now! 60", False),
        ("Hungry? 60", False),
        ("Ox 60", True),
        (" ".join(["word"] * 12) + " 60", True),
        (" ".join(["word"] * 13) + " 60", False),
    ],
)
def test_a_dish_name_is_short_with_a_two_letter_word_and_no_question(
    line: str, counts: bool
) -> None:
    assert (_with_two_dishes(f"<p>{line}</p>") is not None) is counts


def test_a_description_over_300_characters_is_not_a_dish() -> None:
    fits = "abcd " * 59 + "abcde"
    assert len(fits) == 300

    def burger_about(about: str) -> str | None:
        return menu_text(
            f"<p>Steak 90</p><p>Burger 60</p><p>{about}</p><p>Fries 20</p>"
        )

    text = burger_about(fits)
    assert text is not None
    assert "Burger\n- abcd" in text
    assert burger_about(fits + "f") is None


def test_a_name_counts_once() -> None:
    assert _with_two_dishes("<p>Salmon 60</p>") is None
    assert _with_two_dishes("<p>Salmon 60</p><p>Tuna 70</p>") is not None
