"""Tests for the dishes that are known by their name, and for the guesses that
are taken back (:mod:`app.facts.known_dishes`).

Every dish here is invented. A case holds the record a model might give, and
the letters that are wanted: Y fits, C with a change or a question, N does not
fit.
"""

from typing import Any

import pytest

from app.facts.edits import put
from app.facts.names import Group, Role
from tests.fact_bakeoff_support import facts
from tests.test_facts_rulings import (
    DOUGH,
    FISH,
    GREENS,
    LEAN,
    MEAT,
    STARCH,
    Case,
    letters,
    wheat,
)

BEANS = facts(
    legumes="core",
    carb_facts=["carb_body"],
    carb_load="moderate",
    protein_level="medium",
    evidence={"legumes": "שעועית"},
)
COATED_BEANS = facts(
    legumes="core",
    gluten="possible",
    carb_facts=["carb_body", "coated"],
    carb_load="high",
    protein_level="medium",
    evidence={"legumes": "שעועית"},
)
DIP = facts(item_type="dip", carb_facts=["keto_core"])
IN_BUN = facts(
    **wheat("removable"),
    meat="core",
    processed_meat="core",
    carb_facts=["in_bread"],
    carb_load="high",
    protein_level="medium",
    evidence={"gluten": "bun", "meat": "bacon"},
)
FRIED_FISH = facts(fish_seafood="core", deep_fried="core", **LEAN)
FRIED_POTATO = facts(
    deep_fried="possible", evidence={"deep_fried": "מטוגנים"}, **STARCH
)
CHIPS = facts(deep_fried="possible", evidence={"deep_fried": "fries"}, **STARCH)
FATTOUSH = facts(**wheat("core"), evidence={"gluten": "פטוש"}, **STARCH)
TACO = facts(
    **wheat("core"),
    meat="core",
    carb_facts=["in_bread"],
    carb_load="high",
    protein_level="high",
    evidence={"gluten": "טאקו", "meat": "בקר"},
)
DRINK = facts(item_type="drink", carb_facts=["adjustable_drink"], carb_load="unknown")
PIZZA = facts(
    **wheat("core"), dairy="core", dairy_kind="other", **STARCH, protein_level="low"
)


def _guess(word: str, **more: Any) -> dict[str, Any]:
    return facts(
        dairy="possible",
        dairy_kind="other",
        evidence={"dairy": word},
        **{**STARCH, **more},
    )


SPREAD = facts(
    **wheat("core"),
    dairy="removable",
    dairy_kind="butter",
    evidence={"dairy": "חמאה"},
    **STARCH,
)
EGGS = facts(
    egg="core",
    dairy="core",
    dairy_kind="other",
    evidence={"egg": "ביצים", "dairy": "פטה"},
    **LEAN,
)

CASES = [
    # A name that says fish is fish, whatever the description holds.
    Case(
        "ceviche", "סביצ'ה הבית", "גזר, ליים, זעתר", GREENS, "veg:N vegan:N protein:Y"
    ),
    Case("ceviche", "Garden ceviche", "lime, chili, corn", GREENS, "veg:N vegan:N"),
    Case("day", "תפיסת היום", "שעועית לבנה ולימון", BEANS, "veg:N keto:C paleo:C"),
    Case("day", "תפיסת הדייגים", "שעועית ופריך", COATED_BEANS, "veg:N vegan:N"),
    Case("day", "Catch of the day", "fennel and lemon", GREENS, "veg:N vegan:N"),
    Case("day", "Fisherman's stew", "tomato, saffron", GREENS, "veg:N vegan:N"),
    Case("fish", "תבשיל דגים", "עגבניות ופלפלים", GREENS, "veg:N vegan:N"),
    Case("fish", "Fish of the house", "olives, capers", GREENS, "veg:N vegan:N"),
    Case("roe", "איקרה ביתית", "בצל ולימון", DIP, "veg:N vegan:N"),
    Case("roe", "ממרח סרדינים", "שום", DIP, "veg:N vegan:N"),
    # Meat by its name.
    Case("joe", "סלופי ג'ו של שישי", "ברוטב עגבניות", GREENS, "veg:N pesc:N"),
    Case("joe", "Spaghetti bolognese", "basil", DOUGH, "veg:N pesc:N vegan:N"),
    Case("blt", "B.L.T.", "bacon in a seeded bun", IN_BUN, "keto:N gluten:N paleo:N"),
    # Under a heading of burgers alone it is a burger with bacon.
    Case("blt", "BLT", "bacon in a bun", IN_BUN, "keto:C gluten:C", "Burgers"),
    # The pita of a fattoush can stay off; a taco may be of corn.
    Case(
        "fattoush", "פטוש חורפי", "מלפפון וסומאק", FATTOUSH, "keto:C gluten:C whole:C"
    ),
    Case("taco", "טאקו בקר", "בצל וכוסברה", TACO, "gluten:C keto:N paleo:N"),
    Case("taco", "טאקו בקר", "בטורטיית קמח", TACO, "gluten:N"),
    # Fried, with no word on how.
    Case("fried", "דג אמנון מטוגן", "", FRIED_FISH, "whole:C gluten:C keto:C"),
    Case("fried", "Whole mullet", "grilled or fried", FISH, "gluten:C keto:C paleo:C"),
    Case("fried", "Whole mullet", "grilled", FISH, "gluten:Y keto:Y paleo:Y"),
    Case("fried", "קוביות תפוחי אדמה", "מטוגנים", FRIED_POTATO, "gluten:C paleo:C"),
    Case("fried", "Paprika fries", "", CHIPS, "whole:N"),
    Case("fried", "Paprika fries", "oven baked", CHIPS, "whole:C"),
    # Sugar and milk by their kind.
    Case("lemonade", "לימונדה ביתית", "", DRINK, "sugar:N keto:N low:N whole:N"),
    Case("lemonade", "לימונדה ללא סוכר", "", DRINK, "sugar:Y"),
    Case("iced", "אייס קפה גדול", "", DRINK, "dairy:C lactose:C vegan:C"),
    Case("crumble", "Plum crumble", "", DOUGH, "dairy:C vegan:C lactose:Y"),
    Case("spread", "סל לחמים", "חמאה ונוטלה", SPREAD, "lactose:C dairy:C"),
    Case("spread", "סל לחמים", "חמאה ודבש", SPREAD, "lactose:Y dairy:C"),
    Case("feta", "שקשוקה ירוקה", "תרד, ביצים, פטה", EGGS, "dairy:C lactose:C"),
    Case("feta", "שקשוקה פטה", "תרד, ביצים", EGGS, "dairy:N lactose:N"),
    # Milk that is guessed for no reason.
    Case("milk", "סקורדליה", "שום ולחם ישן", _guess("סקורדליה"), "dairy:Y lactose:Y"),
    Case("milk", "Toum", "garlic and butter", _guess("Toum"), "dairy:C"),
    # Protein.
    Case("protein", "פיצה זיתים", "מוצרלה", PIZZA, "protein:C"),
    # Dishes that the old rows missed.
    Case("miso", "Omiso", "seaweed and leek", GREENS, "veg:C vegan:C"),
    Case("offer", "Fish soup", "can be ordered with shrimps", FISH, "shell:Y"),
    Case("curry", "קארי צהוב הודי", "תרד ועדשים", BEANS, "shell:Y veg:Y"),
    Case("curry", "קארי צהוב", "תרד ובזיליקום", BEANS, "shell:C veg:C"),
]


@pytest.mark.parametrize("case", CASES, ids=lambda c: f"{c.ruling}: {c.name}")
def test_what_the_name_says(case: Case) -> None:
    said = letters(case.record, case.name, case.text, case.category, case.options)
    want = dict(pair.split(":") for pair in case.want.split())
    assert {short: said[short] for short in want} == want


@pytest.mark.parametrize(
    ("name", "text", "category"),
    [
        ("סביצ'ה פטריות", "ליים וצ'ילי", ""),
        ("Watermelon sashimi", "sesame", ""),
        ("Mango ceviche", "lime", ""),
        ("סביצ'ה טבעונית", "ליים", ""),
        ("פיש אנד צ'יפס טבעוני", "", ""),
        ("Fish market salad", "leaves", ""),
        ("מנת היום", "ירקות העונה", ""),
        ("Lentil bolognese", "", ""),
        ("Vegan sloppy joe", "", ""),
        ("בולונז פטריות", "", ""),
    ],
)
def test_a_name_that_only_sounds_like_it_adds_nothing(
    name: str, text: str, category: str
) -> None:
    said = letters(GREENS, name, text, category)
    assert said["veg"] == "Y"


def test_what_the_model_found_is_left_as_it_was() -> None:
    offered = put(GREENS, {Group.FISH_SEAFOOD: Role.REMOVABLE})
    offered = {**offered, "option_exists": ["fish_seafood"]}
    assert letters(offered, "סביצ'ה הבית", "דג או סלק")["veg"] == "C"
    assert letters(MEAT, "Fish and steak platter", "")["pesc"] == "N"


def test_a_thai_word_is_no_pie() -> None:
    """ "פאי דנג" is Thai for a red flame."""
    assert letters(GREENS, "כרוב סיני פאי דנג", "שום וצ'ילי")["gluten"] == "Y"


def test_a_filling_that_no_menu_names_is_a_question() -> None:
    """The model that only guesses at rice, and cooks it in all the same."""
    guess = facts(
        grains="possible",
        refined_grain="possible",
        meat="possible",
        carb_facts=["sweet_or_starch_cooked_in"],
        carb_load="high",
        carb_flags=["check_sugar_or_starch"],
    )
    said = letters(guess, "בצל ממולא", "")
    assert (said["keto"], said["protein"], said["veg"]) == ("C", "C", "C")
