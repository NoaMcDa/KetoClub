"""A menu printed in Hebrew and then in English (#725): ``app.keto.language``.

The Python twin of the Dart ``menu_language_test.dart`` groups "a menu with
a Hebrew part of its own" and "servedPartOf". The golden
``menu_language.json`` pins the two sides together; these pin the rule
itself. Every dish is invented.
"""

from app.keto.language import (
    HEBREW_PART_MIN_DISHES,
    HEBREW_PART_SHARE,
    menu_language,
    menu_script_tally,
    served_part,
)
from app.keto.models import Dish, Menu, MenuCategory, VenueRef


def _dish(dish_id: str, name: str, description: str = "") -> Dish:
    return Dish(id=dish_id, name=name, description=description, price=40.0, options=[])


def _menu(*categories: tuple[str, str, list[Dish]], name: str | None = None) -> Menu:
    return Menu(
        venue_ref=VenueRef(source="website", platform_id="x"),
        currency="ILS",
        fetched_at="2026-01-01T00:00:00.000Z",
        venue_name=name,
        categories=[
            MenuCategory(id=category_id, name=heading, dishes=dishes)
            for category_id, heading, dishes in categories
        ],
    )


def _mix(*, latin: int, hebrew: int) -> Menu:
    return _menu(
        (
            "c",
            "Menu",
            [_dish(f"l{i}", f"Grilled steak {i}") for i in range(latin)]
            + [_dish(f"h{i}", f"סטייק על הגריל {i}") for i in range(hebrew)],
        )
    )


def test_the_part_is_forty_percent_and_at_least_three_dishes() -> None:
    assert HEBREW_PART_SHARE == 0.4
    assert HEBREW_PART_MIN_DISHES == 3


def test_a_menu_printed_in_hebrew_and_then_english_is_hebrew() -> None:
    # Anastasia's tally: 52 Hebrew to 58 Latin food dishes.
    tally = menu_script_tally(_mix(latin=58, hebrew=52))

    assert tally.language == "he"
    assert tally.bilingual


def test_at_the_share_it_is_hebrew_below_it_english_as_before() -> None:
    at_the_share = menu_script_tally(_mix(latin=6, hebrew=4))
    below = menu_script_tally(_mix(latin=5, hebrew=3))

    assert (at_the_share.language, at_the_share.bilingual) == ("he", True)
    assert (below.language, below.bilingual) == ("en", False)


def test_two_hebrew_dishes_are_no_part_of_their_own() -> None:
    tally = menu_script_tally(_mix(latin=3, hebrew=2))

    assert (tally.language, tally.bilingual) == ("en", False)


def test_a_hebrew_part_beside_another_script_is_hebrew_too() -> None:
    names = ["שניצל", "סלט יווני", "מרק עוף", "Шницель", "Борщ", "Пельмени", "Суп"]
    menu = _menu(("c", "Menu", [_dish(f"d{i}", n) for i, n in enumerate(names)]))

    tally = menu_script_tally(menu)

    assert (tally.language, tally.bilingual) == ("he", True)


def test_a_hebrew_menu_a_tie_and_a_purely_english_one_are_not_bilingual() -> None:
    assert not menu_script_tally(_mix(latin=4, hebrew=6)).bilingual
    assert not menu_script_tally(_mix(latin=3, hebrew=3)).bilingual
    assert not menu_script_tally(_mix(latin=9, hebrew=0)).bilingual
    assert not menu_script_tally(_menu()).bilingual


def test_a_bilingual_menu_withholds_every_dish_with_no_hebrew_letter() -> None:
    menu = _menu(
        (
            "he",
            "עיקריות",
            [
                _dish("h1", "סטייק"),
                _dish("h2", "Caesar", "חסה ופרמזן"),
                _dish("h3", "שניצל"),
            ],
        ),
        (
            "en",
            "Mains",
            [
                _dish("l1", "Steak"),
                _dish("l2", "Caesar salad"),
                _dish("l3", "Schnitzel"),
                _dish("n1", "½"),
            ],
        ),
        ("drinks", "Drinks", [_dish("d1", "Lemonade")]),
        ("more", "Specials", [_dish("l4", "Fish of the day")]),
        name="Bistro",
    )

    part = served_part(menu)

    # Names in menu order; a category left empty is gone, and a dish with no
    # letter stays with the engines.
    assert part.withheld == (
        "Steak",
        "Caesar salad",
        "Schnitzel",
        "Lemonade",
        "Fish of the day",
    )
    assert [c.id for c in part.menu.categories] == ["he", "en"]
    assert [d.id for d in part.menu.all_dishes()] == ["h1", "h2", "h3", "n1"]
    assert part.menu.venue_ref == menu.venue_ref
    assert part.menu.venue_name == "Bistro"
    assert menu_language(part.menu) == "he"


def test_any_other_menu_is_served_whole() -> None:
    hebrew = _mix(latin=4, hebrew=6)
    english = _mix(latin=5, hebrew=3)

    assert served_part(hebrew).menu is hebrew
    assert served_part(hebrew).withheld == ()
    assert served_part(english).menu is english
    assert served_part(english).withheld == ()


def test_a_dish_listed_twice_is_withheld_at_each_listing() -> None:
    steak = _dish("l1", "Steak")
    menu = _menu(
        (
            "a",
            "עיקריות",
            [_dish("h1", "סטייק"), _dish("h2", "שניצל"), _dish("h3", "סלמון")],
        ),
        (
            "b",
            "Mains",
            [
                steak,
                _dish("l2", "Schnitzel"),
                _dish("l3", "Salmon"),
                _dish("l4", "Burger"),
            ],
        ),
        ("c", "Specials", [steak]),
    )

    part = served_part(menu)

    assert part.withheld == ("Steak", "Schnitzel", "Salmon", "Burger", "Steak")
    assert [c.id for c in part.menu.categories] == ["a"]
