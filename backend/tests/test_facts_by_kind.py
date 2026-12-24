"""Tests for what the kind of a dish settles (D96, the owner, 2026-12-24).

Every dish here is invented. A case holds the record a model might give and the
letters that the rule asks for: Y fits, C with a change or a question, N does not
fit. A case whose rule ends with "not" is one that the rule must leave alone.
"""

from typing import Any

import pytest

from app.facts import by_kind
from app.facts.menu_words import MenuLine
from app.facts.reading import as_kept
from tests.fact_bakeoff_support import facts
from tests.test_facts_rulings import (
    DRINK,
    GREENS,
    PASTA,
    STARCH,
    SWEET,
    Case,
    letters,
    sandwich,
    shows,
    wheat,
)


def cheese(role: str = "core", said: str = "", **changes: Any) -> dict[str, Any]:
    base = {"dairy": role, "dairy_kind": "other", "carb_facts": ["keto_core"]}
    record = facts(**{**base, **changes})
    return shows(record, dairy=said) if said else record


def on_dough(role: str = "core", said: str = "", **changes: Any) -> dict[str, Any]:
    return cheese(role, said, **wheat("core"), **{**STARCH, **changes})


def eggs(role: str = "core", **changes: Any) -> dict[str, Any]:
    return facts(**{"egg": role, "carb_facts": ["keto_core"], **changes})


TOAST = {"carb_facts": ["in_bread"], "carb_load": "high"}
HUMMUS = facts(
    legumes="core",
    protein_level="medium",
    carb_facts=["carb_body"],
    carb_load="moderate",
)
HUMMUS_DIP = {**HUMMUS, "item_type": "dip"}
MILKY_SWEET = facts(
    added_sugar="core", sugar_kind="other", dairy="core", dairy_kind="other", **STARCH
)
MILKY_DRINK = facts(item_type="drink", dairy="core", dairy_kind="other")
PIZZA = {**wheat("core"), "dairy": "core", "dairy_kind": "low_lactose", **STARCH}
MEAT_PIZZA = facts(**PIZZA, meat="removable", processed_meat="removable")
FISH_PIZZA = facts(**PIZZA, fish_seafood="removable")
PLAIN_PIZZA = facts(**PIZZA)

PROTEIN = (
    # --- Cheese is a main part -------------------------------------------------------
    Case(
        "1 cheese", "טוסט גבינות", "", on_dough("core", "גבינות", **TOAST), "protein C"
    ),
    Case(
        "1 cheese",
        "טוסט הבית",
        "גאודה, עגבנייה, פסטו",
        on_dough("core", "גאודה", **TOAST),
        "protein C",
    ),
    Case(
        "1 cheese",
        "Garden toastie",
        "cheddar, tomato",
        on_dough("core", "cheddar", **TOAST),
        "protein C",
    ),
    Case("1 cheese", "בורקס גבינה", "", on_dough("core", "גבינה"), "protein C"),
    Case("1 cheese", "Goat cheese and leek quiche", "", on_dough(), "protein C"),
    Case("1 cheese", "קיש בצל", "", on_dough(egg="core"), "protein C"),
    Case(
        "1 cheese",
        "Garden",
        "tomato, mozzarella, onion",
        on_dough("core", "mozzarella"),
        "protein C",
        "Pizzas",
    ),
    Case("1 cheese", "סלט חלומי", "עלים, אגוזים", cheese("removable"), "protein C"),
    Case("1 cheese", "Burrata salad", "Leaves, basil", cheese("core"), "protein C"),
    Case(
        "1 cheese",
        "Roasted beets with feta",
        "mint",
        cheese("removable", "feta"),
        "protein C",
    ),
    Case("1 cheese", "רביולי ריקוטה", "ברוטב עגבניות", on_dough(), "protein C"),
    # --- Cheese is a sprinkle, a sauce or beside the dish ----------------------------
    Case(
        "1 cheese not",
        "סלט עלים",
        "חסה, רוקט, גילופי פרמזן",
        cheese("removable", "פרמזן", dairy_kind="low_lactose"),
        "protein N",
    ),
    Case(
        "1 cheese not",
        "Green salad",
        "lettuce, cucumber, onion, shaved manchego",
        cheese("removable", "manchego"),
        "protein N",
    ),
    Case(
        "1 cheese not",
        "סלט גינה",
        "חסה, מלפפון, בצל, צנונית, מעט גבינה מגוררת",
        cheese("removable", "גבינה"),
        "protein N",
    ),
    Case(
        "1 cheese not",
        "ספגטי עגבניות",
        "רוטב עגבניות, בזיליקום, פרמזן",
        on_dough("removable", "פרמזן"),
        "protein N",
    ),
    Case(
        "1 cheese not",
        "Penne arrabbiata",
        "tomato, chili, Parmesan",
        on_dough("removable", "Parmesan"),
        "protein N",
    ),
    Case(
        "1 cheese not",
        "פנה ברוטב גורגונזולה",
        "",
        on_dough("core", "גורגונזולה"),
        "protein N",
    ),
    Case(
        "1 cheese not",
        "Fries with cheddar",
        "",
        cheese("removable", "cheddar", **STARCH),
        "protein N",
    ),
    Case(
        "1 cheese not",
        "ניוקי שמנת",
        "שמנת, פטריות",
        on_dough("core", "שמנת"),
        "protein N",
    ),
    Case("1 cheese not", "לחם שום", "חמאה", on_dough("core", "חמאה"), "protein N"),
    Case(
        "1 cheese not",
        "ברוסקטה עגבניות, בזיליקום, זיתים וגבינה בולגרית",
        "",
        on_dough("removable", "גבינה בולגרית", **TOAST),
        "protein N",
    ),
    # --- A dessert stays low ---------------------------------------------------------
    Case("1 dessert", "עוגת גבינה", "", MILKY_SWEET, "protein N"),
    Case("1 dessert", "צ'יזקייק לימון", "", on_dough("core", "צ'יזקייק"), "protein N"),
    Case("1 dessert", "Baked cheesecake", "", on_dough(), "protein N"),
    Case(
        "1 dessert",
        "בלינצ'ס גבינה",
        "",
        on_dough("core", "גבינה"),
        "protein N",
        "קינוחים",
    ),
    Case("1 dessert", "כנאפה", "גבינת עיזים", on_dough("core", "גבינת"), "protein N"),
    # --- Egg -------------------------------------------------------------------------
    Case("1 egg", "סלט ביצים", "בצל ירוק, מיונז", eggs(), "protein C"),
    Case("1 egg", "Egg salad", "spring onion, mayo", eggs(), "protein C"),
    Case("1 egg", "שקשוקה ירוקה", "תרד", eggs(), "protein C"),
    Case("1 egg", "Mushroom omelette", "", eggs(), "protein C"),
    Case("1 egg", "כריך חביתה", "חסה", sandwich(egg="core"), "protein C"),
    Case("1 egg", "Egg salad", "", eggs(item_type="dip"), "protein C keto Y"),
    Case("1 egg", "סלט ביצים", "", eggs(item_type="dip"), "protein C", "ראשונות"),
    Case(
        "1 egg not",
        "נודלס ביצים",
        "כרוב, גזר",
        facts(**wheat("core"), egg="core", **STARCH),
        "protein N",
    ),
    Case(
        "1 egg not",
        "Vegetable egg rolls",
        "cabbage",
        facts(**wheat("core"), egg="possible", **STARCH),
        "protein N",
    ),
    Case("1 egg not", "סלט ירוק", "חסה, מיונז", eggs("removable"), "protein N"),
    Case(
        "1 egg not",
        "קציצות כרישה",
        "כרישה, ביצה, פירורי לחם",
        facts(egg="core", **wheat("core"), carb_facts=["coated"], carb_load="moderate"),
        "protein N",
    ),
    Case("1 egg not", "איולי", "", eggs(item_type="dip"), "protein Y"),
    # --- High stays high -------------------------------------------------------------
    Case(
        "1 high",
        "Cheese omelette with salmon",
        "",
        eggs(dairy="core", dairy_kind="other", protein_level="high"),
        "protein Y",
    ),
)

STARTERS = (
    Case("2 dip", "ממרח ארטישוק", "", GREENS, "protein Y", "ראשונות"),
    Case("2 dip", "Green tahini", "herbs", GREENS, "protein Y", "Starters"),
    Case("2 dip", "זיתים ואגוזים", "", GREENS, "protein Y", "פתיחה"),
    Case("2 vegetable", "חציל שרוף", "טחינה, עגבניות", GREENS, "protein Y", "ראשונות"),
    Case("2 vegetable", "כרובית צלויה", "", GREENS, "protein Y", "מנות פתיחה"),
    Case("2 vegetable", "Roasted peppers", "garlic", GREENS, "protein Y", "Appetizers"),
    Case("2 vegetable", "Charred leeks", "almonds", GREENS, "protein Y", "Mezze"),
    Case(
        "2 vegetable",
        "פטריות צלויות",
        "לאבנה",
        cheese("removable", "לאבנה"),
        "protein Y",
        "מתחילים",
    ),
    Case("2 vegetable", "סלט חצילים", "", GREENS, "protein Y", "סלטים"),
    Case("2 vegetable", "Beet salad", "walnuts", GREENS, "protein Y", "Small plates"),
    Case("2 hummus", "חומוס", "", HUMMUS, "protein Y keto N low Y", "ראשונות"),
    Case("2 hummus", "חומוס הבית", "טחינה, 2 פיתות", HUMMUS, "protein Y", "מזטים"),
    Case("2 hummus", "Hummus", "olive oil, parsley", HUMMUS, "protein Y", "Starters"),
    Case("2 hummus", "Hummus", "", HUMMUS_DIP, "protein Y keto N", "Mezze"),
    Case(
        "2 hummus",
        "חומוס עם 3 פיתות",
        "",
        {**HUMMUS, "item_type": "deal"},
        "protein Y keto N",
        "ראשונות",
    ),
    # --- Judged as before ------------------------------------------------------------
    Case("2 not", "חומוס", "", HUMMUS, "protein C", "חומוסים"),
    Case("2 not", "Hummus", "", HUMMUS, "protein C", "Mains"),
    Case("2 not", "חומוס", "", {**HUMMUS, "protein_level": "low"}, "protein C"),
    Case(
        "2 not",
        "חומוס בשר",
        "בשר טחון, צנוברים",
        {**HUMMUS, "groups": {**HUMMUS["groups"], "meat": "removable"}},
        "protein C",
        "ראשונות",
    ),
    Case("2 not", "חומוס פטריות", "", HUMMUS, "protein C", "ראשונות"),
    Case("2 not", "Hummus", "mushrooms", HUMMUS_DIP, "protein C", "Starters"),
    Case("2 not", "חציל שרוף", "טחינה", GREENS, "protein N", "עיקריות"),
    Case("2 not", "Roasted cauliflower", "", GREENS, "protein N"),
    Case("2 not", "סלט ירוק", "חסה, מלפפון", GREENS, "protein N", "ראשונות"),
    Case("2 not", "Tomato salad", "red onion", GREENS, "protein N", "Starters"),
    Case(
        "2 not",
        "סלט סלק",
        "חסה, רוקט, תפוח, אגוזים, בצל",
        GREENS,
        "protein N",
        "סלטים",
    ),
    Case(
        "2 not",
        "צ'יפס",
        "",
        facts(deep_fried="core", **STARCH),
        "protein N",
        "ראשונות",
    ),
    Case(
        "2 not",
        "Roasted potatoes",
        "rosemary",
        facts(**STARCH),
        "protein N",
        "Starters",
    ),
    Case(
        "2 not",
        "כרובית בפנקו",
        "",
        facts(**wheat("core"), carb_facts=["coated"], carb_load="moderate"),
        "protein N",
        "ראשונות",
    ),
    Case("2 not", "פוקאצ'ה ומטבלים", "", PASTA, "protein N", "ראשונות"),
    Case(
        "2 body",
        "קרפצ'יו בקר",
        "",
        facts(meat="core", protein_level="high", carb_facts=["keto_core"]),
        "protein Y",
        "ראשונות",
    ),
    Case("2 body", "חלומי צרוב", "", cheese("core", "חלומי"), "protein C", "ראשונות"),
    Case(
        "2 body",
        "Fried halloumi",
        "",
        cheese("core", "halloumi", item_type="dip"),
        "protein C",
        "Starters",
    ),
    Case(
        "2 body",
        "Eggplant with feta",
        "mint",
        cheese("removable", "feta"),
        "protein C",
        "Starters",
    ),
)

MILK = (
    Case("3", "מלבי", "מי ורדים, קוקוס", SWEET, "dairy C lactose C vegan C"),
    Case("3", "Malabi", "rose water", SWEET, "dairy C lactose C vegan C"),
    Case("3 guess", "מלבי", "", shows(MILKY_SWEET, dairy="מלבי"), "dairy C vegan C"),
    Case("3", "שוקו חם", "", DRINK, "dairy C lactose C vegan C"),
    Case("3 guess", "Hot chocolate", "", MILKY_DRINK, "dairy C lactose C vegan C"),
    Case("3", "קפה קר", "", DRINK, "dairy C lactose C vegan C"),
    Case("3", "Iced coffee", "", DRINK, "dairy C lactose C vegan C"),
    Case("3", "פראפה", "", DRINK, "dairy C lactose C"),
    Case(
        "3 guess",
        "אייס קפה",
        "",
        shows(MILKY_DRINK, dairy="אייס קפה"),
        "dairy C lactose C vegan C",
    ),
    Case("3", "בראוני", "", SWEET, "dairy C lactose C"),
    Case("3", "Dark chocolate mousse", "", SWEET, "dairy C lactose C vegan C"),
    Case("3", "מוס", "שוקולד מריר, פטל", SWEET, "dairy C lactose C vegan C"),
    Case(
        "3 guess",
        "עוגת שוקולד",
        "חמה ועשירה",
        shows(MILKY_SWEET, dairy="עוגת שוקולד"),
        "dairy C lactose C",
        "עוגות",
    ),
    Case(
        "3 guess",
        "Chocolate fondant",
        "raspberries",
        shows(MILKY_SWEET, dairy="fondant"),
        "dairy C lactose C",
    ),
    Case(
        "3 butter",
        "Chocolate brownie",
        "",
        {**MILKY_SWEET, "dairy_kind": "butter", "evidence": {"dairy": "brownie"}},
        "dairy C lactose C",
    ),
    # --- The menu's own mark, or a plant milk ----------------------------------------
    Case("3 mark", "מלבי טבעוני", "", MILKY_SWEET, "dairy Y vegan Y"),
    Case("3 mark", "Malabi (parve)", "", SWEET, "dairy Y lactose Y"),
    Case("3 mark", "מוס שוקולד פרווה", "", SWEET, "dairy Y lactose Y"),
    Case("3 mark", "Dairy-free chocolate mousse", "", SWEET, "dairy Y lactose Y"),
    Case("3 mark", "מלבי", "ללא חלב", MILKY_SWEET, "dairy Y lactose Y"),
    Case("3 mark", "Chocolate cake", "", MILKY_SWEET, "dairy Y", "Dairy-free desserts"),
    Case("3 plant", "מלבי", "מחלב קוקוס", SWEET, "dairy Y lactose Y vegan Y"),
    Case(
        "3 plant",
        "Hot chocolate",
        "made with oat milk",
        shows(MILKY_DRINK, dairy="Hot chocolate"),
        "dairy Y lactose Y",
    ),
    Case("3 plant", "קפה קר", "חלב סויה", DRINK, "dairy Y vegan Y"),
    Case("3 offer", "קפה קר", "אפשר עם חלב סויה", DRINK, "dairy C lactose C"),
    # --- Milk that is written stays as it is -----------------------------------------
    Case(
        "3 written",
        "מלבי",
        "חלב, מי ורדים",
        shows(MILKY_SWEET, dairy="חלב"),
        "dairy N lactose N",
    ),
    Case(
        "3 written",
        "Chocolate cake",
        "with whipped cream frosting",
        shows(MILKY_SWEET, dairy="cream"),
        "dairy N",
    ),
    Case(
        "3 written",
        "מוס שוקולד לבן",
        "",
        shows(MILKY_SWEET, dairy="שוקולד לבן"),
        "dairy N",
    ),
    Case(
        "3 written",
        "Iced latte",
        "",
        shows(MILKY_DRINK, dairy="latte"),
        "dairy C",
    ),
    Case("3 written", "Chocolate cake", "", MILKY_SWEET, "dairy N", "Dairy desserts"),
    Case("3 batter", "וופל שוקולד", "", MILKY_SWEET, "dairy N"),
    # --- A black coffee has none -----------------------------------------------------
    Case("3 black", "קולד ברו", "", DRINK, "dairy Y lactose Y vegan Y"),
    Case("3 black", "אמריקנו קר", "", DRINK, "dairy Y vegan Y"),
    Case("3 black", "Cold brew iced coffee", "", DRINK, "dairy Y vegan Y"),
    Case(
        "3 black",
        "Iced americano",
        "",
        shows(
            facts(item_type="drink", dairy="possible", dairy_kind="other"),
            dairy="americano",
        ),
        "dairy Y vegan Y",
    ),
    Case(
        "3 black not",
        "קולד ברו לאטה",
        "",
        shows(MILKY_DRINK, dairy="לאטה"),
        "dairy C",
    ),
    Case("3 not", "גזפצ'ו", "עגבניות", GREENS, "dairy Y"),
    Case("3 not", "Salmon mousse", "dill", GREENS, "dairy Y"),
)

PIZZAS = (
    Case("4", "פיצה פפרוני", "", MEAT_PIZZA, "veg N vegan N pesc N whole N"),
    Case("4", "Pepperoni pizza", "", MEAT_PIZZA, "veg N vegan N pesc N"),
    Case("4", "פיצת בשר", "בצל, פלפל", MEAT_PIZZA, "veg N vegan N pesc N"),
    Case("4 missed", "Meat lovers pizza", "", PLAIN_PIZZA, "veg N vegan N pesc N"),
    Case("4", "פיצה פטריות ונקניק", "", MEAT_PIZZA, "veg N pesc N"),
    Case("4 heading", "פפרוני", "רוטב, מוצרלה", MEAT_PIZZA, "veg N pesc N", "פיצות"),
    Case("4 heading", "Salami", "mozzarella", MEAT_PIZZA, "veg N pesc N", "Pizza"),
    Case("4 fish", "פיצה טונה", "", FISH_PIZZA, "veg N vegan N pesc Y"),
    Case("4 fish", "Anchovy pizza", "capers", FISH_PIZZA, "veg N vegan N pesc Y"),
    Case("4 fish", "פיצה פירות ים", "", FISH_PIZZA, "veg N pesc Y shell N"),
    # --- Only the description names it -----------------------------------------------
    Case("4 not", "פיצה הבית", "פפרוני, זיתים", MEAT_PIZZA, "veg C pesc C"),
    Case("4 not", "House pizza", "pepperoni, olives", MEAT_PIZZA, "veg C pesc C"),
    Case("4 not", "Garden pizza", "tuna, corn", FISH_PIZZA, "veg C pesc Y"),
    # --- The menu offers it without, or it is of plants ------------------------------
    Case(
        "4 offered",
        "פיצה פפרוני",
        "",
        {**MEAT_PIZZA, "option_exists": ["meat", "processed_meat"]},
        "veg C pesc C",
    ),
    Case(
        "4 offered",
        "Pepperoni pizza",
        "can be ordered without pepperoni",
        MEAT_PIZZA,
        "veg C pesc C",
    ),
    Case(
        "4 offered",
        "פיצה פפרוני",
        "ניתן להזמין גם בגרסה צמחונית",
        MEAT_PIZZA,
        "veg C pesc C",
    ),
    Case("4 plants", "פיצה פפרוני טבעונית", "", PLAIN_PIZZA, "veg Y pesc Y"),
    Case("4 plants", "Plant-based pepperoni pizza", "", PLAIN_PIZZA, "veg Y pesc Y"),
    Case("4 plants", "פיצה פפרוני", "פפרוני מהצומח", PLAIN_PIZZA, "veg Y pesc Y"),
    Case("4 choice", "פיצה פפרוני / זיתים", "", MEAT_PIZZA, "veg C"),
    Case("4 choice", "פיצה (תוספת בייקון 10)", "", PLAIN_PIZZA, "veg Y"),
    Case("4 beside", "Pizza and chicken wings", "", MEAT_PIZZA, "veg C"),
    Case("4 not meat", "פיצה עגבניות בשרניות", "", PLAIN_PIZZA, "veg Y"),
    Case("4 not meat", "Beef tomato pizza", "", PLAIN_PIZZA, "veg Y"),
)

CASES = (*PROTEIN, *STARTERS, *MILK, *PIZZAS)


@pytest.mark.parametrize(
    "case", CASES, ids=lambda c: f"{c.ruling}: {c.name}, {c.text}, {c.category}"
)
def test_the_kind_of_a_dish_settles_it(case: Case) -> None:
    got = letters(case.record, case.name, case.text, case.category, case.options)
    pairs = case.want.split()
    want = dict(zip(pairs[::2], pairs[1::2], strict=True))
    assert {short: got[short] for short in want} == want


def test_every_rule_has_cases_in_both_languages() -> None:
    for number in "1234":
        names = [c.name for c in CASES if c.ruling.startswith(number)]
        assert sum(name.isascii() for name in names) >= 6, number
        assert sum(not name.isascii() for name in names) >= 6, number


@pytest.mark.parametrize("level", ["medium", "high"])
def test_a_level_is_never_lowered(level: str) -> None:
    given = cheese("removable", "פרמזן", protein_level=level)
    kept = as_kept(given, MenuLine("סלט עלים", "חסה, גילופי פרמזן"))
    assert kept["protein_level"] == level


def test_an_ice_cream_beside_a_chocolate_cake_can_still_be_left() -> None:
    given = shows(
        facts(
            added_sugar="core",
            sugar_kind="other",
            dairy="removable",
            dairy_kind="other",
            **STARCH,
        ),
        dairy="גלידה",
    )
    kept = as_kept(given, MenuLine("עוגת שוקולד", "לצד כדור גלידה"))
    assert kept["groups"]["dairy"] == "removable"
    assert "dairy" in kept["also_possible"]


def test_a_pizza_that_is_also_made_vegan_can_lose_its_meat() -> None:
    line = MenuLine("פיצה פפרוני", "יש אופציה טבעונית")
    kept = as_kept(MEAT_PIZZA, line)
    assert kept["groups"]["meat"] == "removable"
    assert "meat" in kept["option_exists"]


def test_the_doubt_of_the_reader_does_not_undo_a_plant_milk() -> None:
    line = MenuLine("Malabi", "with coconut milk")
    kept = as_kept(shows(MILKY_SWEET, dairy="Malabi"), line, ["dairy"])
    assert kept["groups"]["dairy"] == "none"


def test_a_record_that_is_refused_is_given_back() -> None:
    bad = facts(dairy="core")
    line = MenuLine("מלבי")
    assert by_kind.before_the_table(bad, line) == bad
    assert by_kind.after_the_table(bad, line) == bad


def test_the_record_given_is_not_changed() -> None:
    given = facts(**PIZZA, meat="removable")
    as_kept(given, MenuLine("פיצה פפרוני"))
    assert given == facts(**PIZZA, meat="removable")
