"""The website reader prefers the page's own language (#716).

A Hebrew restaurant page whose one menu link goes to the site's English
copy was read in English, and an English menu is not classified yet. The
pages here are the golden corpus's synthetic fixtures (``website.json``),
built from the patterns of five Tel Aviv sites, and inline HTML; the Dart
twin is ``website_menu_locator_test.dart`` and ``website_adapter_test.dart``.
"""

import json
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from app.website.adapter import Located, NeedsFetch, PdfLink, read_page
from app.website.html import DartUri, links
from app.website.locator import (
    MenuLinkFound,
    NoMenuLink,
    link_languages,
    locate,
    page_language,
)

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "website.json"
_ENTRIES: dict[str, dict[str, Any]] = {
    entry["name"]: entry for entry in json.loads(_GOLDEN.read_text(encoding="utf-8"))
}
_NOW = datetime(2026, 1, 1, tzinfo=UTC)
_HOME = DartUri.parse("https://cafe-noir.example/")


def _page(name: str) -> tuple[str, str]:
    entry = _ENTRIES[name]
    return entry["html"], entry["baseUrl"]


def _link(name: str) -> MenuLinkFound:
    html, url = _page(name)
    location = locate(html, DartUri.parse(url))
    assert isinstance(location, MenuLinkFound)
    return location


def _names(reading: Located) -> list[str]:
    return [dish.name for category in reading.categories for dish in category.dishes]


# --- locate ---------------------------------------------------------------------


def test_a_hebrew_menu_pages_en_switcher_is_kept_behind_its_own_text() -> None:
    link = _link("language_switcher_menu_page.html")
    assert link.uri.to_string() == "https://grill.example/en/menu-2/"
    assert link.own_text_first is True


def test_a_hebrew_menu_tab_beats_an_earlier_en_switcher() -> None:
    link = _link("language_switcher_before_hebrew_tab.html")
    assert link.uri.to_string() == "https://grill.example/menu/lunch/"
    # A menu page's own text goes first (#726); this one holds none.
    assert link.own_text_first is True


def test_a_menu_link_beside_a_hebrew_one_is_the_english_copy() -> None:
    link = _link("english_menu_label.html")
    assert link.uri.to_string() == "https://fish.example/menu-2/"
    assert link.own_text_first is True


def test_an_english_menu_beats_a_picture_and_an_accessibility_statement() -> None:
    link = _link("english_menu_in_path.html")
    assert link.uri.to_string() == "https://bistro.example/english-menu/"
    assert link.own_text_first is True


def test_an_en_links_hebrew_twin_is_taken_when_the_page_links_it() -> None:
    link = _link("english_menu_twin.html")
    assert link.uri.to_string() == "https://bistro.example/food/"
    assert link.own_text_first is False


def test_a_lang_query_twin_and_an_en_subdomain_pdfs_hebrew_one() -> None:
    query = locate(
        '<p>ברוכים הבאים</p><a href="/food?lang=en">Menu</a><a href="/food">אוכל</a>',
        _HOME,
    )
    pdf = locate(
        "<p>ברוכים הבאים</p>"
        '<a href="https://en.files.example/menu.pdf">Menu</a>'
        '<a href="https://files.example/menu.pdf">תפריט</a>',
        _HOME,
    )
    assert isinstance(query, MenuLinkFound)
    assert query.uri.to_string() == "https://cafe-noir.example/food"
    assert isinstance(pdf, MenuLinkFound)
    assert pdf.uri.to_string() == "https://files.example/menu.pdf"


def test_an_english_page_ranks_its_links_as_before_in_page_order() -> None:
    link = _link("english_page_language_links.html")
    assert link.uri.to_string() == "https://bistro.example/he/menu/"
    assert link.own_text_first is False


def test_an_english_only_site_with_an_en_menu_link_is_unchanged() -> None:
    location = locate(
        '<h1>Welcome</h1><p>A bistro by the sea.</p><a href="/en/menu/">Menu</a>',
        _HOME,
    )
    assert location == MenuLinkFound(
        DartUri.parse("https://cafe-noir.example/en/menu/")
    )


def test_a_link_to_a_picture_is_never_a_menu_page() -> None:
    html = '<a href="/files/menu.jpg">תפריט</a><a href="/files/Menu.PNG">Menu</a>'
    assert locate(html, _HOME) == NoMenuLink()


# --- link_languages and page_language ------------------------------------------


def _languages(html: str) -> list[str | None]:
    return link_languages(links(html, _HOME))


def test_link_languages_read_hreflang_then_the_address_then_the_text() -> None:
    html = (
        '<a hreflang="en-US" href="/he/menu/">x</a>'
        '<a hreflang="IW" href="/x">x</a>'
        '<a href="/menu?lang=en_GB">x</a>'
        '<a href="/menu?Locale=ru">x</a>'
        '<a href="https://en.cafe-noir.example/menu">x</a>'
        '<a href="/EN-us/menu">x</a>'
        '<a href="/menu-english/dinner/">x</a>'
        '<a href="/%D7%90%D7%A0%D7%92%D7%9C%D7%99%D7%AA/">x</a>'
        '<a href="/x"> EN </a>'
        '<a href="/x">גרסה באנגלית</a>'
        '<a href="/x">עברית</a>'
        '<a href="/x">Menu</a>'
        '<a href="/menu-2/">x</a>'
        '<a href="/x?lang=xx">x</a>'
        '<a href="/it-menu/">x</a>'
    )
    assert _languages(html) == [
        "en",
        "he",
        "en",
        "ru",
        "en",
        "en",
        "en",
        "en",
        "en",
        "en",
        "he",
        None,
        None,
        None,
        None,
    ]


def test_link_languages_mark_by_script_only_when_the_menu_is_labelled_both_ways() -> (
    None
):
    assert _languages(
        '<a href="/x">תפריט</a><a href="/y">MENU</a>'
        '<a href="/z"><img src="logo.png"></a>'
    ) == ["he", "en", None]
    assert _languages('<a href="/x">אודות</a><a href="/y">MENU</a>') == [None, None]


def test_page_language_is_the_script_most_lines_use_and_a_tie_is_hebrew() -> None:
    assert (
        page_language('<html lang="en-US"><p>סלט 38</p><p>Salad 38</p><p>מרק 30</p>')
        == "he"
    )
    assert page_language("<p>Soup</p><p>Salad</p><p>מרק</p>") == "en"
    assert page_language("<p>סלט</p><p>Salad</p>") == "he"
    assert page_language("<p>38</p><p>₪</p>") is None


# --- read_page --------------------------------------------------------------------


def test_read_page_takes_a_hebrew_menu_page_over_its_english_copy() -> None:
    html, url = _page("language_switcher_menu_page.html")
    reading = read_page(html, url, now=_NOW)
    assert isinstance(reading, Located)
    assert _names(reading) == [
        "סלט עגבניות",
        "חציל על האש",
        "סטייק אנטריקוט",
        "דג מוסר על הגריל",
    ]


def test_read_page_takes_the_hebrew_page_beside_a_menu_label_too() -> None:
    html, url = _page("english_menu_label.html")
    reading = read_page(html, url, now=_NOW)
    assert isinstance(reading, Located)
    assert len(_names(reading)) == 4


def test_read_page_still_follows_the_english_menu_when_the_page_has_none() -> None:
    html, url = _page("english_menu_in_path.html")
    reading = read_page(html, url, now=_NOW)
    assert isinstance(reading, NeedsFetch)
    assert reading.url.to_string() == "https://bistro.example/english-menu/"
    assert reading.fallback is None


def test_read_page_fetches_the_hebrew_twin() -> None:
    html, url = _page("english_menu_twin.html")
    reading = read_page(html, url, now=_NOW)
    assert isinstance(reading, NeedsFetch)
    assert reading.url.to_string() == "https://bistro.example/food/"


def test_read_page_follows_an_english_pdf_when_the_page_has_no_menu() -> None:
    reading = read_page(
        '<p>ברוכים הבאים</p><a href="/files/menu-en.pdf">English menu</a>',
        _HOME,
        now=_NOW,
    )
    assert isinstance(reading, PdfLink)
    assert reading.url.to_string() == "https://cafe-noir.example/files/menu-en.pdf"
