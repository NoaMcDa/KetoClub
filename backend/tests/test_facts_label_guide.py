"""Tests for what a comparison of the labelling guide with these rules found.

Every dish here is invented. A case holds the record a model might give and the
letters that the guide asks for: Y fits, C with a change or a question, N does not
fit. A case whose rule ends with "not" is a near miss, which the rule must leave
alone.
"""

import pytest

from app.facts.menu_words import MenuLine
from app.facts.reading import as_kept
from tests.fact_bakeoff_support import facts
from tests.test_facts_rulings import (
    DRINK,
    GREENS,
    MEAT,
    PASTA,
    STARCH,
    SWEET,
    Case,
    letters,
    shows,
    wheat,
)

ASKED_SUGAR = {"added_sugar": "possible", "sugar_kind": "other"}
BREAD = facts(**wheat("core"), **ASKED_SUGAR, **STARCH)
SWEET_COFFEE = facts(
    item_type="drink", **ASKED_SUGAR, carb_flags=["check_sugar_or_starch"]
)
IN_A_BUN = facts(
    **wheat("removable"),
    legumes="possible",
    protein_level="medium",
    carb_facts=["keto_core", "in_bread"],
    carb_flags=["check_binder"],
)
ON_A_PLATE = facts(
    **wheat("possible"),
    legumes="possible",
    protein_level="medium",
    carb_facts=["keto_core"],
    carb_flags=["check_binder"],
)
MOZZARELLA = {"dairy": "core", "dairy_kind": "low_lactose"}
ANY_CHEESE = {"dairy": "core", "dairy_kind": "other"}
STUFFED = facts(
    gluten="possible",
    grains="core",
    refined_grain="core",
    meat="core",
    protein_level="medium",
    carb_facts=["keto_core", "sweet_or_starch_cooked_in"],
    carb_load="high",
    carb_flags=["check_binder"],
)
NO_MILK = "dairy Y lactose Y vegan Y"
MILK_ASKED = "dairy C lactose C vegan C"
WINGS_ASKED = "keto C low Y gluten C paleo C whole C"
WINGS_FIT = "keto Y low Y gluten Y paleo Y whole Y"
BLACK = "keto Y low Y sugar Y dairy Y lactose Y vegan Y paleo Y whole Y"


def bake(dairy: dict[str, str], said: str) -> dict[str, object]:
    return shows(facts(**wheat("core"), **dairy, **STARCH), dairy=said)


CASES = (
    # --- 1. Dips that the menu does not name, beside bread ---------------------------
    Case("1", "פוקצ'ה עם מטבלים", "", shows(BREAD, added_sugar="מטבלים"), MILK_ASKED),
    Case("1", "לחם הבית", "מוגש עם מבחר מטבלים", BREAD, f"sugar Y {MILK_ASKED}"),
    Case(
        "1",
        "House bread with dips",
        "",
        shows(BREAD, added_sugar="dips"),
        f"sugar Y {MILK_ASKED}",
    ),
    Case("1", "Warm focaccia", "three homemade dips", PASTA, f"sugar Y {MILK_ASKED}"),
    Case("1", "Focaccia", "dips (your choice)", PASTA, MILK_ASKED),
    Case("1 not", "לחם הבית", "עם מטבל טחינה", PASTA, NO_MILK),
    Case("1 not", "לחם ומטבלים", "שמן זית, סלסה", PASTA, NO_MILK),
    Case("1 not", "לחם עם מטבל עגבניות", "", PASTA, NO_MILK),
    Case("1 not", "לחם עם מטבל של פלפלים", "", PASTA, NO_MILK),
    Case("1 not", "House bread with dips", "olive oil, salsa", PASTA, NO_MILK),
    Case("1 not", "Bread and a tomato dip", "", PASTA, NO_MILK),
    Case("1 not", "Bread with dips: tomato, garlic", "", PASTA, NO_MILK),
    Case("1 not", "לחם ומטבלים", "טבעוני", PASTA, NO_MILK),
    Case("1 not", "לחם ומטבלים", "פרווה", PASTA, "dairy Y lactose Y"),
    Case("1 not", "Bread with dips (vegan)", "", PASTA, NO_MILK),
    Case("1 not", "House bread", "", PASTA, NO_MILK),
    Case("1 not", "מקלות ירקות עם מטבל", "", GREENS, NO_MILK),
    Case(
        "1 not",
        "Bread with dips",
        "sweet glaze",
        shows(BREAD, added_sugar="dips"),
        "sugar C",
    ),
    # --- 2. Halva cream --------------------------------------------------------------
    Case("2", "קרם חלבה", "", SWEET, MILK_ASKED),
    Case("2", "Halva cream", "sesame crumble", SWEET, "dairy C lactose C vegan C"),
    Case("2 not", "חלבה", "", SWEET, NO_MILK),
    Case("2 not", "Halva", "pistachio", SWEET, NO_MILK),
    Case("2 not", "קרם חלבה", "טבעוני", SWEET, NO_MILK),
    Case("2 not", "Halva cream", "made with coconut milk", SWEET, NO_MILK),
    # --- 3. Wings with no word on how they are cooked --------------------------------
    Case("3", "כנפיים חריפות", "", MEAT, WINGS_ASKED),
    Case("3", "כנפי עוף", "רוטב צ'ילי", MEAT, "gluten C whole C keto C"),
    Case("3", "Hot wings", "celery", MEAT, WINGS_ASKED),
    Case("3 not", "כנפיים צלויות", "", MEAT, WINGS_FIT),
    Case("3 not", "כנפיים על האש", "", MEAT, WINGS_FIT),
    Case("3 not", "כנפיים", "בגריל פחמים", MEAT, WINGS_FIT),
    Case("3 not", "כנפיים", "", MEAT, WINGS_FIT, "על הגריל"),
    Case("3 not", "Smoked chicken wings", "", MEAT, WINGS_FIT),
    Case("3 not", "Chicken wings", "baked, lemon", MEAT, WINGS_FIT),
    Case("3 not", "Grilled wings", "", MEAT, WINGS_FIT),
    Case("3 not", "Chicken breast", "", MEAT, WINGS_FIT),
    # --- 4. Black iced coffee --------------------------------------------------------
    Case("4", "קפה קר שחור", "", SWEET_COFFEE, BLACK, "קפה"),
    Case("4", "אמריקנו קר", "", SWEET_COFFEE, BLACK, "קפה"),
    Case("4", "Black iced coffee", "", SWEET_COFFEE, BLACK, "Coffee"),
    Case("4", "Iced americano", "", SWEET_COFFEE, BLACK, "Coffee"),
    Case("4", "Black iced coffee", "", DRINK, BLACK),
    Case("4 not", "קפה קר", "", DRINK, "sugar C dairy C vegan C"),
    Case("4 not", "Iced coffee", "", SWEET_COFFEE, "keto C sugar C dairy C"),
    Case("4 not", "אמריקנו קר", "עם סירופ וניל", SWEET_COFFEE, "sugar C keto C"),
    Case("4 not", "Iced americano", "vanilla", SWEET_COFFEE, "sugar C keto C"),
    # --- 5. A soufflé ----------------------------------------------------------------
    Case("5", "סופלה שוקולד", "", SWEET, "vegan N veg Y"),
    Case("5", "סופלה", "גבינת צ'דר", GREENS, "vegan N veg Y"),
    Case("5", "Chocolate soufflé", "", SWEET, "vegan N veg Y"),
    Case("5", "Cheese souffle", "", GREENS, "vegan N veg Y"),
    Case("5 not", "סופלה שוקולד טבעוני", "", SWEET, "vegan Y"),
    Case("5 not", "Chocolate souffle", "eggless", SWEET, "vegan C"),
    Case("5 not", "Chocolate mousse", "", SWEET, "vegan C"),
    # --- 6. A patty of plants --------------------------------------------------------
    Case("6", "המבורגר טבעוני", "קציצה מן הצומח בלחמנייה", IN_A_BUN, "keto N low C"),
    Case("6", "Plant-based burger in a bun", "lettuce", IN_A_BUN, "keto N low C"),
    Case("6", "House burger", "Beyond Meat, in a bun", IN_A_BUN, "keto N low C"),
    Case("6 not", "המבורגר טבעוני בצלחת", "סלט", ON_A_PLATE, "keto C"),
    Case("6 not", "Vegan burger on a plate", "salad", ON_A_PLATE, "keto C"),
    Case(
        "6 not",
        "Beef burger in a bun",
        "vegan mayo",
        {**IN_A_BUN, "groups": {**IN_A_BUN["groups"], "meat": "core"}},
        "keto C",
    ),
    Case(
        "6 not",
        "Vegan portobello burger in a bun",
        "",
        {**IN_A_BUN, "carb_flags": []},
        "keto C",
    ),
    # --- 7. A challah on its own -----------------------------------------------------
    Case("7", "חלה", "חלה קלועה טרייה", PASTA, "sugar N vegan N dairy Y"),
    Case("7", "חלת שבת", "", PASTA, "sugar N vegan N dairy Y"),
    Case("7", "Fresh challah", "", PASTA, "sugar N vegan N dairy Y"),
    Case("7 not", "חלת מים", "", PASTA, "vegan C"),
    Case("7 not", "Water challah", "", PASTA, "vegan C"),
    Case("7 not", "חלה טבעונית", "", PASTA, "vegan Y"),
    Case("7 not", "Challah pudding", "", PASTA, "sugar Y vegan C"),
    Case("7 not", "לחם", "", PASTA, "sugar Y vegan Y"),
    Case(
        "7 not",
        "Grilled mushrooms",
        "on a slice of challah",
        facts(**wheat("removable"), carb_facts=["keto_core", "in_bread"]),
        "sugar Y vegan C",
    ),
    # --- 8. An oven bake with a named hard cheese ------------------------------------
    Case("8", "לזניה בשר ומוצרלה", "", bake(MOZZARELLA, "מוצרלה"), "lactose C"),
    Case("8", "לזניה בשר ומוצרלה", "", bake(ANY_CHEESE, "מוצרלה"), "lactose C"),
    Case("8", "פסטיציו", "בקר, גבינת פרמזן", bake(MOZZARELLA, "פרמזן"), "lactose C"),
    Case(
        "8",
        "Beef lasagne",
        "mozzarella cheese",
        bake(ANY_CHEESE, "mozzarella"),
        "lactose C dairy N",
    ),
    Case("8", "Leek gratin", "gruyere", bake(MOZZARELLA, "gruyere"), "lactose C"),
    Case("8 not", "לזניה", "בשמל, מוצרלה", bake(ANY_CHEESE, "בשמל"), "lactose N"),
    Case(
        "8 not",
        "Lasagne",
        "ricotta, mozzarella",
        bake(ANY_CHEESE, "ricotta"),
        "lactose N",
    ),
    Case("8 not", "Lasagne", "cheese", bake(ANY_CHEESE, "cheese"), "lactose N"),
    Case("8 not", "Pasta", "parmesan", bake(MOZZARELLA, "parmesan"), "lactose Y"),
    # --- 9. Named in a dish marked vegan ---------------------------------------------
    Case("9", "סלט ירוק טבעוני", "חסה, דבש", GREENS, "vegan C"),
    Case("9", "סלט ירוק טבעוני", "חסה, רוטב דגים", GREENS, "vegan C veg C"),
    Case("9", "סלט ירוק טבעוני", "חסה, רוטב צדפות", GREENS, "vegan C shell C"),
    Case("9", "סלט ירוק טבעוני", "חסה, משחת שרימפס", GREENS, "vegan C shell C"),
    Case("9", "Vegan green salad", "lettuce, honey", GREENS, "vegan C"),
    Case("9", "Vegan green salad", "lettuce, fish sauce", GREENS, "vegan C veg C"),
    Case("9", "Vegan green salad", "oyster sauce", GREENS, "vegan C shell C"),
    Case("9", "Vegan green salad", "shrimp paste", GREENS, "vegan C shell C"),
    Case("9 not", "Vegan green salad", "date honey", GREENS, "vegan Y"),
    Case("9 not", "סלט ירוק טבעוני", "חסה, ללא דבש", GREENS, "vegan Y"),
    # --- 10. Leaves and vegetables stuffed with rice ---------------------------------
    Case(
        "10",
        "עלי כרוב ממולאים",
        "במילוי אורז ובשר טחון",
        shows(STUFFED, gluten="בשר טחון"),
        "gluten Y keto N paleo N",
    ),
    Case("10", "עלי גפן", "אורז ובקר טחון", STUFFED, "gluten Y"),
    Case(
        "10",
        "Stuffed peppers",
        "rice and minced beef",
        shows(STUFFED, gluten="minced beef"),
        "gluten Y keto N",
    ),
    Case("10 not", "Stuffed peppers", "minced beef", STUFFED, "gluten C"),
    Case("10 not", "Stuffed cabbage", "beef, rice, soy", STUFFED, "gluten C"),
    Case("10 not", "פלפל ממולא", "אורז, בשר ופירורי לחם", STUFFED, "gluten C"),
    Case("10 not", "Meatballs", "beef and rice", STUFFED, "gluten C"),
)


@pytest.mark.parametrize("case", CASES, ids=lambda c: f"{c.ruling}: {c.name} {c.text}")
def test_the_guide_holds(case: Case) -> None:
    got = letters(case.record, case.name, case.text, case.category, case.options)
    pairs = case.want.split()
    want = dict(zip(pairs[::2], pairs[1::2], strict=True))
    assert {short: got[short] for short in want} == want


def test_every_rule_has_cases_and_near_misses_in_both_languages() -> None:
    for number in range(1, 11):
        for rule in (str(number), f"{number} not"):
            names = [c.name for c in CASES if c.ruling == rule]
            assert any("א" <= letter <= "ת" for n in names for letter in n), rule
            assert any(not any("א" <= x <= "ת" for x in n) for n in names), rule


def test_wings_are_asked_about_their_coating() -> None:
    kept = as_kept(MEAT, MenuLine("Hot wings"))
    assert kept["carb_flags"] == ["check_coating"]
    assert kept["groups"]["deep_fried"] == "possible"


def test_a_challah_may_have_honey_and_a_bake_keeps_the_kind_of_its_cheese() -> None:
    challah = as_kept(PASTA, MenuLine("חלה"))["groups"]
    assert (challah["egg"], challah["added_sugar"]) == ("core", "core")
    assert challah["honey"] == "possible"
    lasagne = as_kept(bake(ANY_CHEESE, "מוצרלה"), MenuLine("לזניה", "מוצרלה"))
    assert lasagne["dairy_kind"] == "low_lactose"
    assert lasagne["also_possible"] == ["dairy"]
    assert lasagne["also_dairy_kind"] == "other"


def test_a_patty_in_a_bun_has_the_facts_of_the_unit_row() -> None:
    kept = as_kept(IN_A_BUN, MenuLine("המבורגר טבעוני", "קציצה מן הצומח בלחמנייה"))
    assert kept["carb_facts"] == ["in_bread"]
    assert kept["carb_load"] == "unknown"


def test_a_guessed_milk_of_a_halva_cream_is_a_question() -> None:
    sure = facts(
        added_sugar="core",
        sugar_kind="other",
        dairy="core",
        dairy_kind="other",
        **STARCH,
    )
    for name, said in (("קרם חלבה", "קרם"), ("Halva cream", "cream")):
        assert letters(shows(sure, dairy=said), name)["dairy"] == "C"
    assert letters(shows(sure, dairy="שמנת"), "קרם חלבה", "שמנת")["dairy"] == "N"
