"""The website reader reads only the menu, with clean names (#634).

A shop's page counts its cart and its search results with a ``0`` above the
menu; read as a price, it started the stretch read at the navigation
(``סניפים`` / ``שירות לקוחות`` became a dish). And a site that prints
``name |`` before each price kept the ``|`` in the name. Synthetic pages; the
Dart twin's tests are ``website_menu_locator_test.dart``.
"""

from app.website.locator import menu_text

_MENU = (
    "<p>מגוון ארוחות</p>"
    "<p>ארוחה ראשונה |</p><p>89</p><p>ביצים לבחירה, סלט טרי ולחם הבית.</p>"
    "<p>| ארוחה שנייה</p><p>75</p><p>שקשוקה חריפה, טחינה, סלט ולחם הבית.</p>"
    "<p>ארוחה קלה ·</p><p>65</p><p>טוסט עם גבינה, סלט קטן וקפה.</p>"
    "<p>ארוחה מתוקה /</p><p>32</p><p>יוגורט כבשים, גרנולה, פירות העונה ודבש.</p>"
)


def test_a_zero_count_above_the_menu_does_not_start_it() -> None:
    html = (
        "<header><p>הסיפור שלנו</p><p>סניפים</p><p>שירות לקוחות</p>"
        "<p>0</p><p>ניקוי</p><p>נמצאו תוצאות</p><p>לכל התוצאות</p>"
        f"<p>₪0.00</p></header><main>{_MENU}</main>"
    )

    text = menu_text(html)

    assert text is not None
    assert "סניפים" not in text
    assert "שירות לקוחות" not in text
    assert text.startswith("מגוון ארוחות:")


def test_a_dish_name_loses_a_separator_at_either_end() -> None:
    assert menu_text(f"<main>{_MENU}</main>") == "\n".join(
        [
            "מגוון ארוחות:",
            "ארוחה ראשונה",
            "- ביצים לבחירה, סלט טרי ולחם הבית.",
            "ארוחה שנייה",
            "- שקשוקה חריפה, טחינה, סלט ולחם הבית.",
            "ארוחה קלה",
            "- טוסט עם גבינה, סלט קטן וקפה.",
            "ארוחה מתוקה",
            "- יוגורט כבשים, גרנולה, פירות העונה ודבש.",
        ]
    )
