"""Tests for the sauces that are asked about sugar (D97, the owner, 2026-12-24).

Every dish here is invented. ``None`` as the evidence means that the model saw no
sugar. A text there is what the model showed for a sugar it was not sure of.
"""

from typing import Any

import pytest

from app.facts import reading, sauces
from app.facts.menu_words import MenuLine
from app.facts.reading import as_kept
from app.facts.record import validate
from tests.fact_bakeoff_support import facts
from tests.test_facts_rulings import (
    DRINK,
    FISH,
    GREENS,
    MEAT,
    PASTA,
    SWEET,
    letters,
    sandwich,
    shows,
)

Record = dict[str, Any]


def unsure(said: str, record: Record = GREENS) -> Record:
    """``record`` with a sugar that the model only guessed at, from ``said``."""
    groups = {**record["groups"], "added_sugar": "possible"}
    guess = {**record, "groups": groups, "sugar_kind": "other"}
    return shows(guess, added_sugar=said)


def sugar(record: Record, name: str, text: str = "", category: str = "") -> str:
    kept = as_kept(record, MenuLine(name, text, category))
    assert validate(kept) == []
    role: str = kept["groups"]["added_sugar"]
    return role


ASKED: tuple[tuple[Record, str, str], ...] = (
    # A sour dressing on leaves.
    (GREENS, "סלט חסה", "מלפפון, צנונית, וינגרט הדרים"),
    (GREENS, "סלט ירוק", "ויניגרט"),
    (GREENS, "סלט עלי בייבי", "אגוזים, ברוטב חרדל"),
    (GREENS, "סלט עלים", "שמן זית ולימון"),
    (GREENS, "Garden salad", "mixed leaves, radish, lemon vinaigrette"),
    (GREENS, "Kale salad", "almonds, mustard dressing"),
    (GREENS, "Green salad", "olive oil and lemon"),
    (MEAT, "סינטה פרוסה", "מוגשת עם סלט ירוק בוויניגרט חרדל"),
    # Red wine.
    (MEAT, "כבד עוף", "ברוטב יין אדום"),
    (MEAT, "שריר בקר ביין אדום", ""),
    (MEAT, "Beef fillet", "red wine jus"),
    (MEAT, "Beef bourguignon", ""),
    # Beef that is cooked slowly.
    (MEAT, "אסאדו", "12 שעות בתנור"),
    (MEAT, "אסאדו בבישול ארוך", ""),
    (MEAT, "בריסקט", "ירקות שורש"),
    (MEAT, "Braised short ribs", "root vegetables"),
    (MEAT, "Pot roast", "carrots"),
    (sandwich(meat="core"), "Pulled asado roll", "pickled onion"),
    # A mixed Asian sauce, and a slaw.
    (GREENS, "טופו צרוב", "רוטב סויה וג'ינג'ר"),
    (MEAT, "שיפודי פרגית", "ברוטב בוטנים"),
    (FISH, "Salmon", "soy ginger glaze"),
    (GREENS, "Crispy tofu", "Korean sauce"),
    (GREENS, "Cole slaw", ""),
)

NOT_ASKED: tuple[tuple[Record, str, str], ...] = (
    # Lemon and oil on chopped vegetables, creamy dressings, no leaves, no sugar.
    (GREENS, "סלט קצוץ", "עגבנייה, מלפפון, לימון ושמן זית"),
    (GREENS, "סלט ישראלי קצוץ", "חסה, עגבנייה, שמן זית ולימון"),
    (GREENS, "Chopped salad", "cucumber, tomato, olive oil and lemon"),
    (GREENS, "סלט ירוק", "רוטב יוגורט ולימון"),
    (GREENS, "Green salad", "creamy lemon tahini dressing"),
    (GREENS, "סלט עלים", "ויניגרט ללא סוכר"),
    (GREENS, "סלט עלים (ללא סוכר)", "ויניגרט"),
    (GREENS, "סלט עגבניות", "ויניגרט, בצל"),
    (GREENS, "Stuffed courgette", "mint leaves, lemon and olive oil"),
    (GREENS, "זיתים ירוקים", "שמן זית ולימון"),
    (MEAT, "עוף בלימון", "עם עלי רוקט"),
    (MEAT, "Lemon chicken", "with greens"),
    # Beef off the grill, in a patty, smoked, and wine that is no sauce.
    (MEAT, "אסאדו על האש", ""),
    (MEAT, "אסאדו", "נתח צרוב על גחלים"),
    (MEAT, "Asado", "charcoal grilled"),
    (MEAT, "המבורגר בריסקט", "200 גרם"),
    (MEAT, "Smoked brisket", "pickles"),
    (MEAT, "סטייק אנטריקוט", "וכוס יין אדום"),
    (MEAT, "Sirloin and red wine", "for two"),
    (FISH, "פילה דג", "ברוטב יין לבן"),
    (GREENS, "Beans", "red wine vinegar"),
    (MEAT, "צוואר טלה", "בבישול ארוך"),
    (MEAT, "Pulled chicken", "slow cooked for 8 hours"),
    (GREENS, "אסאדו פטריות", "בבישול ארוך"),
    (PASTA, "ספגטי בולונז", "בשר טחון, עגבניות ויין אדום"),
    # Rich sauces and plain ones.
    (MEAT, "סטייק", "ברוטב פלפל"),
    (MEAT, "Sirloin", "mushroom cream sauce"),
    (GREENS, "סשימי ירקות", "רוטב סויה"),
    (GREENS, "Edamame", "soy sauce"),
    (DRINK, "יין אדום", "כוס"),
)

TAKEN_BACK: tuple[tuple[str, str, str], ...] = (
    ("סטייק", "ברוטב פלפל", "רוטב פלפל"),
    ("פרגית", "רוטב שמנת ופטריות", "רוטב שמנת"),
    ("סלט קיסר", "חסה, קרוטונים", "סלט קיסר"),
    ("המבורגר", "בצל מקורמל, איולי", "מקורמל"),
    ("חציל", "טחינה גולמית", "טחינה"),
    ("סלט קצוץ", "לימון ושמן זית", "לימון ושמן זית"),
    ("שקשוקה", "ביצים", "שקשוקה"),
    ("חריימה", "דג, פלפלים מתוקים", "חריימה"),
    ("פרגית במרינדה", "עשבי תיבול", "מרינדה"),
    ("קישואים", "חמאת מרווה ופרמזן", "חמאת מרווה"),
    ("כרובית", "פסטו", "פסטו"),
    ("לחם הבית", "חמאה", "לחם"),
    ("Steak", "creamy mushroom sauce", "mushroom sauce"),
    ("Sea bass", "white wine and butter sauce", "white wine"),
    ("Eggs", "hollandaise sauce", "hollandaise"),
    ("Asparagus", "cheese sauce", "cheese sauce"),
    ("Burger", "pickles, mayo", "mayo"),
    ("Tofu", "soy sauce", "soy sauce"),
    ("Potatoes", "yogurt dip", "yogurt dip"),
)

KEPT: tuple[tuple[str, str, str], ...] = (
    ("כנפיים", "רוטב הבית", "רוטב הבית"),
    ("סלט עלים", "איולי, רוטב", "רוטב"),
    ("Skewers", "mayo, sauces to choose", "mayo"),
    ("שניצל", "צ'ילי מתוק, מיונז", "מיונז"),
    ("בריסקט", "ברוטב פטריות", "פטריות"),
    ("פטריות", "גלייז", "פטריות"),
    ("ברוקולי", "ברוטב סויה", "ברוטב סויה"),
    ("פרגית במרינדה אסייתית", "", "מרינדה אסייתית"),
    ("פרגית במרינדת אננס", "", "מרינדת אננס"),
    ("סלט ירוק", "חסה, שמן זית ולימון", "לימון"),
    ("Tofu", "soy sauce, ginger", "soy sauce"),
    ("Toast", "peanut butter", "peanut butter"),
    ("Toast", "sweet cream", "cream"),
    ("Prawns", "mayo with sriracha", "mayo"),
)


@pytest.mark.parametrize(("record", "name", "text"), ASKED)
def test_a_sour_or_slowly_cooked_sauce_is_a_question(
    record: Record, name: str, text: str
) -> None:
    kept = as_kept(record, MenuLine(name, text))
    assert sugar(record, name, text) == "possible"
    assert kept["sugar_kind"] == "other"
    assert kept["evidence"]["added_sugar"] in f"{name}\n{text}"
    assert kept["groups"]["honey"] == "none"
    assert letters(record, name, text)["sugar"] == "C"


@pytest.mark.parametrize(("record", "name", "text"), NOT_ASKED)
def test_another_sauce_is_no_question(record: Record, name: str, text: str) -> None:
    assert sugar(record, name, text) == "none"


@pytest.mark.parametrize(("name", "text", "said"), TAKEN_BACK)
def test_a_guess_that_rests_on_a_rich_sauce_goes(
    name: str, text: str, said: str
) -> None:
    kept = as_kept(unsure(said), MenuLine(name, text))
    assert sugar(unsure(said), name, text) == "none"
    assert kept["sugar_kind"] == "none"
    assert "added_sugar" not in kept["evidence"]


@pytest.mark.parametrize(("name", "text", "said"), KEPT)
def test_a_guess_with_another_food_to_explain_it_stays(
    name: str, text: str, said: str
) -> None:
    assert sugar(unsure(said, MEAT), name, text) == "possible"


@pytest.mark.parametrize(
    ("record", "name", "text"),
    [
        *ASKED,
        *((unsure(s), n, t) for n, t, s in TAKEN_BACK),
    ],
)
def test_keto_and_low_carb_do_not_move(
    record: Record, name: str, text: str, monkeypatch: pytest.MonkeyPatch
) -> None:
    """The same dish with the steps and without them."""
    line = MenuLine(name, text)
    after, now = as_kept(record, line), letters(record, name, text)
    monkeypatch.setattr(sauces, "before_the_table", lambda given, _: dict(given))
    before, then = as_kept(record, line), letters(record, name, text)
    for key in ("carb_facts", "carb_flags", "carb_load", "protein_level"):
        assert after[key] == before[key]
    assert (now["keto"], now["low"]) == (then["keto"], then["low"])


@pytest.mark.parametrize("name", ["Skewers in satay", "כבד ברוטב יין אדום"])
def test_the_new_rows_ask_nothing_about_carbohydrate(name: str) -> None:
    kept = as_kept(MEAT, MenuLine(name))
    assert kept["groups"]["added_sugar"] == "possible"
    assert kept["carb_flags"] == MEAT["carb_flags"]
    assert letters(MEAT, name)["keto"] == letters(MEAT, name)["low"] == "Y"


def test_whole_food_and_paleo_ask_too() -> None:
    got = letters(MEAT, "אסאדו בבישול ארוך")
    assert (got["whole"], got["paleo"]) == ("C", "C")


def test_the_rows_that_asked_keto_still_do() -> None:
    kept = as_kept(GREENS, MenuLine("קולסלאו"))
    assert "check_sugar_or_starch" in kept["carb_flags"]


def test_sugar_that_the_model_found_is_never_taken_away() -> None:
    glazed = shows(SWEET, added_sugar="איולי")
    assert sugar(glazed, "כנפיים", "איולי") == "core"


def test_honey_in_the_dressing_is_enough() -> None:
    given = facts(honey="removable", carb_facts=["keto_core", "sweet_sauce_separable"])
    assert sugar(given, "סלט עלים", "חסה, ויניגרט דבש") == "none"


def test_a_heading_of_salads_is_enough() -> None:
    assert sugar(GREENS, "הגינה", "רוקט, אגוזים, ויניגרט", "סלטים") == "possible"


def test_the_cream_of_a_dessert_is_left_alone() -> None:
    assert sugar(unsure("שמנת"), "פירות", "שמנת", "קינוחים") == "possible"


def test_a_record_that_is_refused_is_given_back() -> None:
    bad = facts(dairy="core")
    assert sauces.before_the_table(bad, MenuLine("סלט חסה", "ויניגרט")) == bad


def test_the_words_are_in_the_fingerprint() -> None:
    words = dict(reading._words_of(sauces))
    assert words["LOGIC_VERSION"] == str(sauces.LOGIC_VERSION)
    assert "_NEVER" in words


def test_the_record_given_is_not_changed() -> None:
    given = facts(carb_facts=["keto_core"])
    as_kept(given, MenuLine("סלט חסה", "ויניגרט"))
    assert given == facts(carb_facts=["keto_core"])
