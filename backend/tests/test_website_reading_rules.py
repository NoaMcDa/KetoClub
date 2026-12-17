"""The website reader's rules added after the Tel Aviv seed re-read (#716).

Each section is one issue, mirrored in ``website_menu_locator_test.dart``;
the golden ``website.json`` pins the port to Dart on top.
"""

import json
import time
from pathlib import Path
from typing import Any

import pytest

from app.website.adapter import Located, NeedsFetch, read_page
from app.website.html import DartUri
from app.website.locator import MenuLinkFound, NoMenuLink, locate, menu_text

_GOLDEN = Path(__file__).parent / "fixtures" / "golden" / "website.json"
_ENTRIES: dict[str, dict[str, Any]] = {
    entry["name"]: entry for entry in json.loads(_GOLDEN.read_text(encoding="utf-8"))
}
_HOME = DartUri.parse("https://cafe-noir.example/")
_NOW = "2026-01-01T00:00:00.000Z"

# --- #718: a price after a // separator ---------------------------------------


def test_a_price_after_a_double_slash_is_read() -> None:
    text = menu_text(
        "<p>פוקצ'ת הבית // 28 ₪</p><p>קבב טלה // 62 ₪</p><p>סלט אנדיב // 68 ₪</p>"
    )
    one_slash = menu_text("<p>Salad / 42</p><p>Soup/30</p><p>Steak ///98 NIS</p>")

    assert text == "פוקצ'ת הבית\nקבב טלה\nסלט אנדיב"
    assert one_slash == "Salad\nSoup\nSteak"


def test_two_prices_with_a_slash_are_still_not_a_name_and_a_price() -> None:
    text = menu_text(
        '<p>35/30</p><p>28/20 ש"ח</p><p>Coffee 12/15</p><p>Tea 9/12 ₪</p>'
        "<p>Open 24/7</p>"
    )

    assert text is None


# --- #735: a wrapped description; a price for a weight -------------------------


def test_a_wrapped_description_is_one_and_the_heading_after_it_still_one() -> None:
    text = menu_text(_ENTRIES["menu_page_wrapped_descriptions.html"]["html"])

    assert text == (
        "ראשונות:\n"
        "לחם הבית\n- בציפוי שמן זית ומלח ים.\n"
        "קרפצ'יו בקר\n"
        "- פרוסות בקר דקות עם לימון, שמן זית ופלפל שחור מוגש עם רוקט ושבבי פרמזן\n"
        "סלט עלים\n- חסות, עשבי תיבול, אגוזים קלויים, ובצל סגול\n"
        "טרטר דג\n- דג ים טרי עם צ'ילי ירוק ושמן זית ובצל ירוק.\n"
        "ריזוטו פטריות\n- פטריות יער, ירקות שורש, יין לבן ופרמזן.\n"
        "עיקריות:\n"
        "אנטריקוט על העצם\n- נתח מיושן על הגריל\n"
        "פילה בקר 250 גרם\n"
        "שיפודי פרגית"
    )


def test_the_last_line_between_dishes_is_a_heading_only_when_shaped_as_one() -> None:
    text = menu_text(
        "<p>Steak 90</p><p>Aged thirty days on the bone</p>"
        "<p>served with chimichurri and fries</p>"
        "<p>Salad 40</p><p>Lettuce, radish, walnuts,</p><p>and feta</p>"
        "<p>Burger 60</p><p>House sauce.</p>"
        "<p>Soup 30</p><p>Roasted tomato and basil</p><p>with cream.</p>"
        "<p>Fish 80</p><p>Sea bass, lemon,</p><p>capers and herbs</p>"
        "<p>Desserts</p><p>Tiramisu 40</p>"
    )

    assert text == (
        "Steak\n- Aged thirty days on the bone served with chimichurri and fries\n"
        "Salad\n- Lettuce, radish, walnuts, and feta\n"
        "Burger\n- House sauce.\n"
        "Soup\n- Roasted tomato and basil with cream.\n"
        "Fish\n- Sea bass, lemon, capers and herbs\n"
        "Desserts:\nTiramisu"
    )


def test_a_price_for_a_weight_ends_a_dish_line() -> None:
    text = menu_text(
        "<p>פריים ריב // 65 ₪ ל100 ג'</p><p>אסאדו 58 ₪ ל-100 גרם</p>"
        '<p>נקניקיות 120 לק"ג</p><p>Prime rib 65 NIS per 100g</p>'
        "<p>Brisket 60 / 100 g.</p><p>Sausages 110 per kg</p>"
    )
    # A weight with no price before it, or a price for anything but a weight,
    # is still no priced line.
    not_weights = menu_text(
        "<p>Steak 300 גרם</p><p>Wine 35 per glass</p>"
        "<p>Platter 90 ל2</p><p>Salad 42</p><p>Soup 30</p>"
    )

    assert text == "פריים ריב\nאסאדו\nנקניקיות\nPrime rib\nBrisket\nSausages"
    assert not_weights is None


# --- #717: never another document; a column of names, then their prices ------


def test_an_accessibility_statement_pdf_is_no_menu_even_the_only_one() -> None:
    html = _ENTRIES["dish_column_with_accessibility_pdf.html"]["html"]

    assert locate(html, DartUri.parse("https://grill-house.example/")) == NoMenuLink()


@pytest.mark.parametrize(
    "link",
    [
        '<a href="/files/doc-12.pdf">הצהרת נגישות</a>',
        '<a href="/files/%D7%A0%D7%92%D7%99%D7%A9%D7%95%D7%AA.pdf">PDF</a>',
        '<a href="/files/Accessibility-Statement.pdf">Read</a>',
        '<a href="/files/site.pdf">תקנון האתר</a>',
        '<a href="/files/terms-of-use.pdf">Download</a>',
        '<a href="/files/policy.pdf">מדיניות פרטיות</a>',
        '<a href="/files/privacy.pdf">Privacy</a>',
        # An accessibility toolbar's "menu" is no menu page either.
        '<a href="/accessibility/">תפריט נגישות</a>',
    ],
)
def test_a_link_naming_another_document_is_never_the_menu(link: str) -> None:
    assert locate(link, _HOME) == NoMenuLink()


def test_a_menu_pdf_beside_them_is_still_the_menu() -> None:
    location = locate(
        '<a href="/files/accessibility.pdf">הצהרת נגישות</a>'
        '<a href="/files/today.pdf">Today</a>',
        _HOME,
    )

    assert isinstance(location, MenuLinkFound)
    assert location.uri.path == "/files/today.pdf"


def test_a_column_of_names_then_a_column_of_their_prices_reads_as_pairs() -> None:
    text = menu_text(_ENTRIES["dish_column_with_accessibility_pdf.html"]["html"])

    assert text == (
        "The restaurant menu:\nחומוס עם גרגרים\nחציל קלוי עם טחינה\n"
        "סלט ירקות קצוץ\nכבד עוף על הפלנצ'ה\nשיפוד פרגית"
    )


def test_two_columns_each_under_its_own_header() -> None:
    text = menu_text(
        "<p>סלטים</p><p>סלט ירוק</p><p>סלט טאבולה</p><p>סלט חצילים</p>"
        "<p>28 ₪</p><p>32 ₪</p><p>30 ₪</p>"
        "<p>עיקריות</p><p>שניצל</p><p>אנטריקוט</p><p>קבב</p><p>פרגיות</p>"
        "<p>62 ₪</p><p>118 ₪</p><p>64 ₪</p><p>72 ₪</p>"
    )

    assert text == (
        "סלטים:\nסלט ירוק\nסלט טאבולה\nסלט חצילים\n"
        "עיקריות:\nשניצל\nאנטריקוט\nקבב\nפרגיות"
    )


def test_sizes_on_their_own_lines_are_no_column() -> None:
    text = menu_text(
        "<p>Pizza</p><p>Tomato, mozzarella</p><p>45</p><p>60</p>"
        "<p>Focaccia</p><p>Rosemary, sea salt</p><p>30</p><p>38</p>"
        "<p>Calzone</p><p>Ricotta, ham</p><p>48</p><p>58</p><p>66</p>"
    )

    assert text == (
        "Pizza\n- Tomato, mozzarella\nFocaccia\n- Rosemary, sea salt\n"
        "Calzone\n- Ricotta, ham"
    )


def test_a_typographic_shekel_and_sizes_with_a_currency_are_price_lines() -> None:
    text = menu_text(
        "<p>Salad</p><p>42 ש”ח</p><p>Soup</p><p>30/24 ש”ח</p>"
        "<p>Steak</p><p>₪ 98/120</p>"
    )
    dates = menu_text(
        "<p>Jazz night</p><p>16/12</p><p>Wine tasting</p><p>20/12</p>"
        "<p>Brunch</p><p>27/12</p>"
    )

    assert text == "Salad\nSoup\nSteak"
    assert dates is None


def test_a_long_run_of_prices_after_one_name_is_read_in_linear_time() -> None:
    html = "<p>Steak</p>" + "<p>45 ₪</p>" * 40000

    started = time.perf_counter()
    menu_text(html)

    assert time.perf_counter() - started < 2.0


# --- #726: a menu page reads its own text before following a link ---------------

_DINNER = DartUri.parse("https://grill.example/menu/")
_TABS = '<nav><a href="https://grill.example/menu/lunch/">תפריט צהריים</a></nav>'


@pytest.mark.parametrize(
    "page",
    [
        "https://grill.example/menu/",
        "https://grill.example/our-menus",
        "https://grill.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98-%D7%A2%D7%A8%D7%91/",
    ],
)
def test_a_page_whose_address_names_the_menu_reads_its_own_text_first(
    page: str,
) -> None:
    location = locate(
        '<a href="https://grill.example/menu/lunch/">עסקיות</a>'
        '<a href="https://grill.example/files/wine.pdf">תפריט יין</a>',
        DartUri.parse(page),
    )

    assert isinstance(location, MenuLinkFound)
    assert location.uri.path == "/files/wine.pdf"
    assert location.own_text_first


def test_so_does_a_json_ld_has_menu_link_and_a_hebrew_twin() -> None:
    json_ld = locate(
        '<script type="application/ld+json">{"@type": "Restaurant", '
        '"hasMenu": "/our-food"}</script>',
        _DINNER,
    )
    twin = locate(
        '<p>ברוכים הבאים</p><a href="/en/food/">Menu</a><a href="/food/">אוכל</a>',
        _DINNER,
    )

    assert isinstance(json_ld, MenuLinkFound)
    assert json_ld.own_text_first
    assert isinstance(twin, MenuLinkFound)
    assert twin.uri.path == "/food/"
    assert twin.own_text_first


def test_a_menu_page_whose_text_is_one_is_read_without_following_links() -> None:
    html = (
        f"{_TABS}<main><p>אנטריקוט 128</p><p>פילה דניס 112</p>"
        "<p>סלט עגבניות 42</p></main>"
    )

    reading = read_page(html, _DINNER, now=_NOW)

    assert isinstance(reading, Located)
    assert [d.name for c in reading.categories for d in c.dishes] == [
        "אנטריקוט",
        "פילה דניס",
        "סלט עגבניות",
    ]


def test_a_menu_page_whose_text_is_no_menu_still_follows_its_best_link() -> None:
    reading = read_page(f"{_TABS}<main><p>בתיאבון!</p></main>", _DINNER, now=_NOW)

    assert isinstance(reading, NeedsFetch)
    assert reading.url.path == "/menu/lunch/"
    assert reading.fallback is None


def test_a_page_whose_address_does_not_name_the_menu_follows_its_link_first() -> None:
    html = f"{_TABS}<main><p>ארוחת שף 240</p><p>טעימות 180</p><p>ערב יין 160</p></main>"

    reading = read_page(html, DartUri.parse("https://grill.example/"), now=_NOW)

    assert isinstance(reading, NeedsFetch)
    assert isinstance(reading.fallback, Located)
