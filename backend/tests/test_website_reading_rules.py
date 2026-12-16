"""The website reader's rules added after the Tel Aviv seed re-read (#716).

Each section is one issue, mirrored in ``website_menu_locator_test.dart``;
the golden ``website.json`` pins the port to Dart on top.
"""

from app.website.locator import menu_text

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
