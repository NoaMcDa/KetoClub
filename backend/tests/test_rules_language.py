"""The waiter script is in the dish's language, whichever table fired (#279).

Israeli menus write English words inside Hebrew names ("המבורגר BBQ"); the
script is read aloud in that restaurant, so every carb-modifier trigger has a
counterpart in the other language's table, and a trigger from the other
table gives its counterpart's sentence. The golden ``rules.json`` and
``heuristic.json`` pin the port to Dart; these tests say it in Python.

The reason is the exception (#601, D41): it is read by the user, so it is
written in every interface language and the app shows its own.
"""

import re

from app.keto.heuristic import classify_heuristic
from app.keto.language import REASON_LANGUAGES, reasons_by_language
from app.keto.models import (
    AnalysedDish,
    AnalysisOptionsSnapshot,
    Dish,
    DishOption,
    Menu,
    MenuCategory,
    VenueRef,
)
from app.keto.rules import is_hebrew_dish, match_dish
from app.keto.vocabulary import vocabulary

_HEBREW = re.compile("[֐-׿]")


def test_every_trigger_has_a_counterpart_in_the_other_table() -> None:
    vocab = vocabulary()
    en = dict(vocab.carb_modifiers_en)
    he = dict(vocab.carb_modifiers_he)
    assert set(vocab.carb_modifier_counterparts_en) == set(en)
    assert set(vocab.carb_modifier_counterparts_he) == set(he)
    assert set(vocab.carb_modifier_counterparts_en.values()) <= set(he)
    assert set(vocab.carb_modifier_counterparts_he.values()) <= set(en)


def test_an_english_trigger_in_a_hebrew_dish_asks_in_hebrew() -> None:
    he = dict(vocabulary().carb_modifiers_he)
    found = match_dish(Dish(id="d", name="המבורגר BBQ", price=10, options=[]))
    assert found.instructions == (he["המבורגר"], he["ברביקיו"])


def test_a_hebrew_option_of_an_english_dish_asks_in_english() -> None:
    steak = Dish(
        id="d",
        name="Steak",
        price=10,
        options=[DishOption(name="Sides", values=["צ'יפס"])],
    )
    found = match_dish(steak)
    assert found.instructions == (dict(vocabulary().carb_modifiers_en)["fries"],)
    assert not is_hebrew_dish(steak)
    assert not any(_HEBREW.search(sentence) for sentence in found.instructions)


# --- The reason follows the app's language (#601, D41) -------------------------

_OPTIONS = AnalysisOptionsSnapshot(net_carb_limit_grams=6)
_NOW = "2026-12-08T12:00:00.000"


def _judged(*dishes: Dish) -> list[AnalysedDish]:
    menu = Menu(
        venue_ref=VenueRef(source="scan", platform_id="language"),
        currency="ILS",
        fetched_at=_NOW,
        categories=[MenuCategory(id="c", name="Mains", dishes=list(dishes))],
    )
    return classify_heuristic(menu, _OPTIONS, analysed_at=_NOW).dishes


def test_the_rules_write_each_reason_in_both_languages_and_a_script_in_one() -> None:
    templates = vocabulary().templates
    hebrew_red, english_yellow, hebrew_green = _judged(
        Dish(id="p", name="פסטה ברוטב עגבניות", price=10, options=[]),
        Dish(id="s", name="Steak with fries", price=10, options=[]),
        Dish(id="g", name="סלט ירוק", price=10, options=[]),
    )

    # A red reason names the base as the menu wrote it, in either sentence.
    assert hebrew_red.why_by_language == {
        "en": templates.red_why_en.replace("{base}", "פסטה"),
        "he": templates.red_why_he.replace("{base}", "פסטה"),
    }
    assert hebrew_red.why == hebrew_red.why_by_language["he"]

    assert english_yellow.why_by_language == {
        "en": templates.yellow_why_en,
        "he": templates.yellow_why_he,
    }
    assert english_yellow.why == templates.yellow_why_en
    # The waiter script stays in the dish's language.
    assert english_yellow.modification is not None
    assert not _HEBREW.search(english_yellow.modification)

    assert hebrew_green.why_by_language == {
        "en": templates.green_why_en,
        "he": templates.green_why_he,
    }
    assert hebrew_green.why == templates.green_why_he


def test_the_reason_languages_are_the_vocabularys_in_its_order() -> None:
    assert REASON_LANGUAGES == ("en", "he")
    reasons = reasons_by_language(en="English", he="עברית")
    assert list(reasons) == list(REASON_LANGUAGES)
    assert reasons == {"en": "English", "he": "עברית"}
