"""Tests for the rulings on dishes a menu describes only in part (D89).

Every dish here is invented. A case holds the record a model might give, and the
letters the ruling asks for: Y fits, C with a change or a question, N does not
fit. ``A`` cases are the owner's answers of 2026-12-24, ``B`` cases the gaps that
were settled with them.
"""

from dataclasses import dataclass, field
from typing import Any

import pytest

from app.facts.menu_words import MenuLine
from app.facts.names import Profile, Verdict
from app.facts.profiles import verdict
from app.facts.reading import as_kept
from app.facts.record import parse, validate
from tests.fact_bakeoff_support import facts

_LETTER = {Verdict.SUITABLE: "Y", Verdict.MODIFIABLE: "C", Verdict.NOT_SUITABLE: "N"}
_SHORT = {
    "keto": "keto",
    "low": "low_carb",
    "sugar": "no_added_sugar",
    "protein": "high_protein",
    "dairy": "dairy_free",
    "lactose": "lactose_free",
    "gluten": "gluten_free",
    "veg": "vegetarian",
    "pesc": "pescatarian",
    "shell": "no_shellfish",
    "vegan": "vegan",
    "paleo": "paleo",
    "whole": "whole_food",
}
_WHEAT = ("gluten", "grains", "refined_grain")


@dataclass(frozen=True)
class Case:
    ruling: str
    name: str
    text: str
    record: dict[str, Any]
    want: str
    category: str = ""
    options: tuple[str, ...] = field(default=())


def wheat(role: str) -> dict[str, str]:
    return dict.fromkeys(_WHEAT, role)


def letters(
    record: dict[str, Any],
    name: str,
    text: str = "",
    category: str = "",
    options: tuple[str, ...] = (),
) -> dict[str, str]:
    kept = as_kept(record, MenuLine(name, text, category, options))
    assert validate(kept) == []
    known = parse(kept)
    return {
        short: _LETTER[verdict(known, Profile(profile)).verdict]
        for short, profile in _SHORT.items()
    }


# --- Records a model might give -----------------------------------------------------

LEAN = {"carb_facts": ["keto_core"], "protein_level": "high"}
MEAT = facts(meat="core", **LEAN)
FISH = facts(fish_seafood="core", **LEAN)
GREENS = facts(carb_facts=["keto_core"])
STARCH = {"carb_facts": ["carb_body"], "carb_load": "high"}
PASTA = facts(**wheat("core"), **STARCH)
MOZZARELLA_PIZZA = facts(
    **wheat("core"), dairy="core", dairy_kind="low_lactose", **STARCH
)
DOUGH = facts(**wheat("possible"), **STARCH)
RICE = facts(grains="core", refined_grain="core", **STARCH)
SWEET = facts(added_sugar="core", sugar_kind="other", **STARCH)
DRINK = facts(item_type="drink")
EGGS = facts(egg="core", protein_level="medium", carb_facts=["keto_core"])


def sandwich(**changes: Any) -> dict[str, Any]:
    return facts(
        **wheat("core"),
        **{"carb_facts": ["in_bread"], "carb_load": "high", **changes},
    )


def shows(record: dict[str, Any], **words: str) -> dict[str, Any]:
    return {**record, "evidence": words}


CASES = (
    # --- A1. A side with no name ------------------------------------------------
    Case(
        "A1",
        "חזה עוף על הגריל",
        "מוגש עם תוספת לבחירה",
        MEAT,
        "keto C low C paleo C whole C gluten Y dairy Y",
    ),
    Case(
        "A1",
        "Grilled chicken breast",
        "Served with a side",
        MEAT,
        "keto C low C paleo C whole C gluten Y dairy Y",
    ),
    Case("A1", "אנטריקוט", "300 גרם, 2 תוספות", MEAT, "keto C low C paleo C whole C"),
    Case(
        "A1",
        "Entrecote",
        "with two sides of your choice",
        MEAT,
        "keto C low C paleo C whole C",
    ),
    Case(
        "A1 not",
        "חזה עוף על הגריל",
        "עם תוספת ירקות מאודים",
        MEAT,
        "keto Y low Y paleo Y whole Y",
    ),
    Case(
        "A1 not",
        "Grilled chicken breast",
        "with a side of steamed greens",
        MEAT,
        "keto Y low Y paleo Y whole Y",
    ),
    Case(
        "A1 not",
        "חזה עוף על הגריל",
        "אבוקדו בתוספת תשלום",
        MEAT,
        "keto Y low Y paleo Y whole Y",
    ),
    # --- A2. A sauce to choose --------------------------------------------------
    Case(
        "A2",
        "פנה",
        "רוטב לבחירה: עגבניות / שמנת",
        shows(
            facts(**wheat("core"), dairy="core", dairy_kind="other", **STARCH),
            dairy="שמנת",
        ),
        "dairy C lactose C vegan C gluten N",
    ),
    Case(
        "A2",
        "Penne",
        "Sauce of choice: tomato or cream",
        shows(
            facts(**wheat("core"), dairy="core", dairy_kind="other", **STARCH),
            dairy="cream",
        ),
        "dairy C lactose C vegan C gluten N",
    ),
    Case(
        "A2 none fits",
        "פנה",
        "רוטב לבחירה: רוזה / שמנת",
        shows(
            facts(**wheat("core"), dairy="core", dairy_kind="other", **STARCH),
            dairy="שמנת",
        ),
        "dairy N lactose N vegan N",
    ),
    Case(
        "A2 none fits",
        "Penne",
        "Sauce of choice: alfredo or cream",
        shows(
            facts(**wheat("core"), dairy="core", dairy_kind="other", **STARCH),
            dairy="cream",
        ),
        "dairy N lactose N vegan N",
    ),
    Case("A2", "חזה עוף צלוי", "עם רוטב לבחירה", MEAT, "sugar C"),
    Case("A2", "Roast chicken", "with your choice of sauce", MEAT, "sugar C"),
    # --- A3. A filling that only the description names ----------------------------
    Case(
        "A3",
        "כריך הבית",
        "פסטרמה, חרדל, חסה",
        shows(sandwich(meat="removable", processed_meat="removable"), meat="פסטרמה"),
        "veg N pesc N vegan N dairy Y",
    ),
    Case(
        "A3",
        "The house sandwich",
        "Pastrami, mustard, lettuce",
        shows(sandwich(meat="removable", processed_meat="removable"), meat="Pastrami"),
        "veg N pesc N vegan N dairy Y",
    ),
    Case(
        "A3",
        "כריך מספר 4",
        "גבינה צהובה, עגבנייה, חסה",
        shows(
            sandwich(dairy="removable", dairy_kind="low_lactose"), dairy="גבינה צהובה"
        ),
        "dairy N vegan N veg Y",
    ),
    Case(
        "A3 named",
        "כריך אבוקדו",
        "אבוקדו, בצל, פטה",
        shows(sandwich(dairy="removable", dairy_kind="other"), dairy="פטה"),
        "dairy C vegan C",
    ),
    Case(
        "A3 named",
        "Avocado sandwich",
        "Avocado, onion, feta",
        shows(sandwich(dairy="removable", dairy_kind="other"), dairy="feta"),
        "dairy C vegan C",
    ),
    Case(
        "A3 beside",
        "The house sandwich",
        "Grilled vegetables, pesto, feta",
        shows(sandwich(dairy="removable", dairy_kind="other"), dairy="feta"),
        "dairy C vegan C",
    ),
    # --- A4. Foods made of flour ------------------------------------------------
    Case("A4", "ניוקי ברוטב עגבניות", "", DOUGH, "gluten N paleo N whole N"),
    Case("A4", "Gnocchi al pomodoro", "", DOUGH, "gluten N paleo N whole N"),
    Case("A4", "טירמיסו", "", SWEET, "gluten N"),
    Case("A4", "Tiramisu", "", SWEET, "gluten N"),
    Case("A4", "פאני פורי", "תפוחי אדמה וחומוס", DOUGH, "gluten N"),
    Case("A4", "Pani puri", "Potato and chickpeas", DOUGH, "gluten N"),
    Case("A4 marked", "ניוקי ללא גלוטן", "ברוטב עגבניות", facts(**STARCH), "gluten Y"),
    Case(
        "A4 marked", "Gluten free gnocchi", "Tomato sauce", facts(**STARCH), "gluten Y"
    ),
    Case("A4 flavour", "Tiramisu ice cream", "", SWEET, "gluten C"),
    Case(
        "A4 pita",
        "סלט פטוש",
        "עגבניות, מלפפון, סומק",
        GREENS,
        "gluten C paleo C whole C keto C",
    ),
    Case(
        "A4 pita",
        "Fattoush",
        "Tomato, cucumber, sumac",
        GREENS,
        "gluten C paleo C whole C keto C",
    ),
    # --- A5. An Asian sauce -----------------------------------------------------
    Case(
        "A5", "סלט כרוב", "ברוטב אסייתי", GREENS, "veg C vegan C shell C pesc Y sugar C"
    ),
    Case(
        "A5",
        "Cabbage salad",
        "Asian dressing",
        GREENS,
        "veg C vegan C shell C pesc Y sugar C",
    ),
    Case(
        "A5 described",
        "סלט כרוב",
        "רוטב אסייתי (סויה, שומשום ולימון)",
        facts(gluten="possible", legumes="possible", carb_facts=["keto_core"]),
        "veg Y vegan Y shell Y",
    ),
    Case(
        "A5 vegan", "Cabbage salad (vegan)", "Asian dressing", GREENS, "veg Y vegan Y"
    ),
    # --- A6. Purées -------------------------------------------------------------
    Case("A6", "דג לבן", "על מחית כרובית", FISH, "dairy C lactose C paleo C pesc Y"),
    Case(
        "A6",
        "White fish",
        "on cauliflower puree",
        FISH,
        "dairy C lactose C paleo C pesc Y",
    ),
    Case(
        "A6",
        "פולנטה עם פטריות",
        "",
        facts(grains="core", **STARCH),
        "dairy C lactose C vegan C",
    ),
    Case(
        "A6",
        "Polenta with mushrooms",
        "",
        facts(grains="core", **STARCH),
        "dairy C lactose C vegan C",
    ),
    Case("A6 not", "דג לבן", "עם מחית עגבניות", FISH, "dairy Y paleo Y"),
    Case("A6 not", "White fish", "with tomato puree", FISH, "dairy Y paleo Y"),
    # --- A7. Cocktails ----------------------------------------------------------
    Case(
        "A7",
        "גן סודי",
        "ג'ין, ליקר סמבוק, לימון",
        DRINK,
        "sugar N keto N low N paleo N whole N gluten Y",
    ),
    Case(
        "A7",
        "Secret garden",
        "Gin, elderflower liqueur, lemon",
        DRINK,
        "sugar N keto N low N paleo N whole N gluten Y",
    ),
    Case("A7", "נגרוני", "", DRINK, "sugar N keto N low N"),
    Case("A7", "Evening red", "Rye, sweet vermouth, bitters", DRINK, "sugar N keto N"),
    Case("A7 not", "ג'ין וסודה", "ג'ין, סודה, לימון", DRINK, "sugar Y keto Y low Y"),
    Case("A7 not", "Dry martini", "Gin, dry vermouth, olive", DRINK, "sugar Y keto Y"),
    # --- A8. Hidden flour and egg -------------------------------------------------
    Case(
        "A8",
        "קלמרי",
        "עם לימון",
        facts(fish_seafood="core", shellfish="core", **LEAN),
        "gluten C whole C paleo C pesc Y",
    ),
    Case(
        "A8",
        "Calamari",
        "with lemon",
        facts(fish_seafood="core", shellfish="core", **LEAN),
        "gluten C whole C paleo C pesc Y",
    ),
    Case(
        "A8 grilled",
        "קלמרי על הגריל",
        "",
        facts(fish_seafood="core", shellfish="core", **LEAN),
        "gluten Y whole Y keto Y",
    ),
    Case(
        "A8 grilled",
        "Grilled calamari",
        "",
        facts(fish_seafood="core", shellfish="core", **LEAN),
        "gluten Y whole Y keto Y",
    ),
    Case(
        "A8",
        "טרמוסלטה",
        "",
        facts(item_type="dip", fish_seafood="core"),
        "gluten C protein Y",
    ),
    Case(
        "A8",
        "Taramasalata",
        "",
        facts(item_type="dip", fish_seafood="core"),
        "gluten C protein Y",
    ),
    Case(
        "A8",
        "כרובית בציפוי פנקו",
        "",
        facts(
            **wheat("core"), carb_facts=["keto_core", "coated"], carb_load="moderate"
        ),
        "vegan C veg Y",
    ),
    Case(
        "A8",
        "Panko cauliflower",
        "",
        facts(
            **wheat("core"), carb_facts=["keto_core", "coated"], carb_load="moderate"
        ),
        "vegan C veg Y",
    ),
    # --- A9. Sausage ------------------------------------------------------------
    Case(
        "A9",
        "נקניקיות מרגז",
        "עם חרדל",
        facts(meat="core", processed_meat="core", carb_flags=["check_binder"], **LEAN),
        "keto Y low Y gluten C sugar C",
    ),
    Case(
        "A9",
        "Lamb merguez sausages",
        "with mustard",
        facts(meat="core", processed_meat="core", carb_flags=["check_binder"], **LEAN),
        "keto Y low Y gluten C sugar C",
    ),
    Case("A9 kebab", "קבב טלה", "", MEAT, "keto C gluten C sugar Y"),
    Case("A9 kebab", "Lamb kebab", "", MEAT, "keto C gluten C sugar Y"),
    # --- B1. Eggs ---------------------------------------------------------------
    Case("B1", "ביצים מקושקשות", "עם סלט", EGGS, "dairy Y lactose Y paleo Y"),
    Case(
        "B1",
        "Scrambled eggs",
        "with a salad",
        shows(
            {
                **EGGS,
                "groups": {**EGGS["groups"], "dairy": "possible"},
                "dairy_kind": "other",
            },
            dairy="Scrambled eggs",
        ),
        "dairy Y lactose Y paleo Y",
    ),
    Case(
        "B1 written",
        "Scrambled eggs",
        "with cream",
        shows(
            {
                **EGGS,
                "groups": {**EGGS["groups"], "dairy": "possible"},
                "dairy_kind": "other",
            },
            dairy="cream",
        ),
        "dairy C lactose C",
    ),
    # --- B2. Foods known by their name --------------------------------------------
    Case("B2", "קרם ברולה", "", SWEET, "dairy N lactose N vegan N sugar N veg Y"),
    Case("B2", "Crème brûlée", "", SWEET, "dairy N lactose N vegan N sugar N veg Y"),
    Case("B2", "פיצה מרגריטה", "", PASTA, "dairy N vegan N veg Y lactose N"),
    Case("B2", "Pizza Margherita", "", PASTA, "dairy N vegan N veg Y lactose N"),
    Case(
        "B2",
        "סינייה",
        "מוגשת חמה",
        facts(carb_facts=["keto_core"]),
        "veg N pesc N vegan N",
    ),
    Case(
        "B2",
        "Siniya",
        "served hot",
        facts(carb_facts=["keto_core"]),
        "veg N pesc N vegan N",
    ),
    Case("B2 fish", "סיניית דגים", "", FISH, "pesc Y"),
    Case("B2 marked", "קרם ברולה טבעוני", "", SWEET, "dairy Y vegan Y"),
    # --- B3. Protein ------------------------------------------------------------
    Case(
        "B3",
        "סלט קיסר עם עוף",
        "חסה, קרוטונים",
        facts(meat="removable", protein_level="medium", carb_facts=["keto_core"]),
        "protein Y",
    ),
    Case(
        "B3",
        "Caesar with chicken",
        "Lettuce, croutons",
        facts(meat="removable", protein_level="medium", carb_facts=["keto_core"]),
        "protein Y",
    ),
    Case(
        "B3",
        "כריך רוסטביף",
        "חרדל, חסה",
        sandwich(meat="core", protein_level="medium"),
        "protein Y",
    ),
    Case(
        "B3",
        "Roast beef sandwich",
        "Mustard, lettuce",
        sandwich(meat="core", protein_level="medium"),
        "protein Y",
    ),
    Case(
        "B3 pieces",
        "סלט השוק",
        "חסה, מלפפון, רצועות עוף",
        facts(meat="removable", **LEAN),
        "protein C",
    ),
    Case(
        "B3 pieces",
        "Market noodles",
        "Rice noodles, carrot, chicken strips",
        facts(**wheat("core"), meat="removable", protein_level="high", **STARCH),
        "protein C",
    ),
    Case("B3 starter", "זיתים מתובלים", "", GREENS, "protein Y keto Y"),
    Case("B3 starter", "Marinated olives", "", GREENS, "protein Y keto Y"),
    Case("B3 not a starter", "סלט ירוק", "חסה וזיתים", GREENS, "protein N"),
    # --- B4. White flour --------------------------------------------------------
    Case(
        "B4",
        "תבשיל עוף",
        "עם אינג'רה",
        shows(facts(meat="core", grains="removable", **LEAN), grains="אינג'רה"),
        "whole C",
    ),
    Case(
        "B4",
        "Chicken stew",
        "with a tortilla",
        shows(
            facts(meat="core", grains="removable", gluten="removable", **LEAN),
            grains="tortilla",
        ),
        "whole C",
    ),
    Case(
        "B4 corn",
        "Chicken stew",
        "with a corn tortilla",
        shows(facts(meat="core", grains="removable", **LEAN), grains="corn tortilla"),
        "whole Y",
    ),
    Case(
        "B4 whole",
        "תבשיל עוף",
        "עם טורטייה מקמח מלא",
        shows(
            facts(meat="core", grains="removable", gluten="removable", **LEAN),
            grains="טורטייה",
        ),
        "whole Y",
    ),
    Case(
        "B4 row 81",
        "אינג'רה עם תבשילי ירקות",
        "עדשים ותרד",
        shows(
            facts(grains="core", gluten="possible", legumes="core", **STARCH),
            grains="אינג'רה",
        ),
        "whole Y",
    ),
    Case("B4", "פולנטה", "", shows(RICE, refined_grain="פולנטה"), "whole Y paleo N"),
    Case("B4", "Polenta", "", shows(RICE, refined_grain="Polenta"), "whole Y paleo N"),
    # --- B5. A caprese ----------------------------------------------------------
    Case(
        "B5",
        "קפרזה",
        "עגבניות ובזיליקום",
        shows(
            facts(
                dairy="removable", dairy_kind="low_lactose", carb_facts=["keto_core"]
            ),
            dairy="קפרזה",
        ),
        "dairy N vegan N",
    ),
    Case("B5", "Caprese salad", "Tomatoes and basil", GREENS, "dairy N vegan N veg Y"),
    Case(
        "B5 row 91",
        "סלט עגבניות ומוצרלה",
        "",
        shows(
            facts(
                dairy="removable", dairy_kind="low_lactose", carb_facts=["keto_core"]
            ),
            dairy="מוצרלה",
        ),
        "dairy C vegan C",
    ),
    Case("B5 cake", "Torta caprese", "", SWEET, "dairy Y"),
    # --- B6. Papaya salad -------------------------------------------------------
    Case(
        "B6", "סלט פפאיה", "פפאיה ירוקה, בוטנים", GREENS, "veg N vegan N shell C pesc Y"
    ),
    Case(
        "B6",
        "Green papaya salad",
        "Peanuts, lime",
        GREENS,
        "veg N vegan N shell C pesc Y",
    ),
    # --- B7. A plant burger in a bun: unit row 53 wins ------------------------------
    Case(
        "B7 row 53",
        "המבורגר טבעוני",
        "קציצה מן הצומח בלחמנייה",
        facts(
            **wheat("removable"),
            legumes="possible",
            protein_level="medium",
            carb_facts=["in_bread"],
            carb_load="unknown",
        ),
        "keto N low C",
    ),
    # --- B8. Egg in noodles -----------------------------------------------------
    Case(
        "B8",
        "נודלס ירקות",
        "ביצה, גזר, כרוב",
        shows(facts(**wheat("core"), egg="core", **STARCH), egg="ביצה"),
        "vegan C",
    ),
    Case(
        "B8",
        "Vegetable fried rice",
        "Egg, carrot, cabbage",
        shows(
            facts(grains="core", refined_grain="core", egg="core", **STARCH), egg="Egg"
        ),
        "vegan C",
    ),
    Case(
        "B8 named",
        "נודלס עוף",
        "ביצה, גזר",
        shows(
            facts(**wheat("core"), meat="removable", egg="core", **STARCH),
            egg="ביצה",
            meat="עוף",
        ),
        "vegan N veg N",
    ),
    Case(
        "B8 named",
        "Chicken fried rice",
        "Egg, carrot",
        shows(
            facts(
                grains="core",
                refined_grain="core",
                meat="removable",
                egg="core",
                **STARCH,
            ),
            egg="Egg",
            meat="Chicken",
        ),
        "vegan N veg N",
    ),
    Case(
        "B8 egg noodles",
        "Vegetable noodles",
        "Egg noodles, carrot",
        shows(facts(**wheat("core"), egg="core", **STARCH), egg="Egg noodles"),
        "vegan N",
    ),
    # --- B9. A burger with no bun written -----------------------------------------
    Case(
        "B9",
        "המבורגר 220 גרם",
        "חסה, עגבנייה, בצל",
        MEAT,
        "keto C low C gluten C paleo C whole C dairy Y",
    ),
    Case(
        "B9",
        "Beef burger",
        "Lettuce, tomato, onion",
        MEAT,
        "keto C low C gluten C paleo C whole C dairy Y",
    ),
    Case("B9 no bun", "המבורגר בצלחת", "ללא לחמנייה", MEAT, "keto Y low Y"),
    Case("B9 no bun", "Bunless burger", "with a salad", MEAT, "keto Y low Y"),
    # --- B10. Fried potatoes ----------------------------------------------------
    Case(
        "B10",
        "תפוחי אדמה מטוגנים",
        "",
        shows(facts(deep_fried="core", **STARCH), deep_fried="מטוגנים"),
        "whole C",
    ),
    Case(
        "B10",
        "Fried potatoes",
        "",
        shows(facts(deep_fried="core", **STARCH), deep_fried="Fried"),
        "whole C",
    ),
    Case(
        "B10 body",
        "צ'יפס",
        "",
        shows(facts(deep_fried="core", **STARCH), deep_fried="צ'יפס"),
        "whole N",
    ),
    Case(
        "B10 side",
        "Grilled steak with fries",
        "",
        shows(
            facts(
                meat="core",
                deep_fried="core",
                protein_level="high",
                carb_facts=["keto_core", "fixed_carb_side"],
            ),
            deep_fried="fries",
        ),
        "whole C",
    ),
    Case(
        "B10 side",
        "סטייק סינטה",
        "עם צ'יפס",
        shows(
            facts(
                meat="core",
                deep_fried="core",
                protein_level="high",
                carb_facts=["keto_core", "fixed_carb_side"],
            ),
            deep_fried="צ'יפס",
        ),
        "whole C",
    ),
    # --- B11. The cheese of a pizza ---------------------------------------------
    Case("B11", "פיצה פטריות", "", PASTA, "dairy N lactose N vegan N"),
    Case("B11", "Mushroom pizza", "", PASTA, "dairy N lactose N vegan N"),
    Case(
        "B11 list",
        "פיצה מהגינה",
        "רוטב עגבניות, פטריות, בצל, זיתים",
        PASTA,
        "dairy C lactose C vegan C",
    ),
    Case(
        "B11 list",
        "Garden pizza",
        "Tomato sauce, mushrooms, onion, olives",
        PASTA,
        "dairy C lactose C vegan C",
    ),
    # --- D92. The cheese of a pizza that the menu does not name ------------------
    Case("D92", "פיצה זוגית", "", MOZZARELLA_PIZZA, "dairy N lactose N"),
    Case("D92", "Family pizza", "", MOZZARELLA_PIZZA, "dairy N lactose N"),
    Case("D92", "Four corners pizza", "cheese mix", MOZZARELLA_PIZZA, "lactose N"),
    Case("D92", "פיצה כפולה", "תערובת גבינות", MOZZARELLA_PIZZA, "lactose N"),
    Case(
        "D92 extra",
        "פיצה זוגית",
        "",
        MOZZARELLA_PIZZA,
        "lactose N",
        options=("תוספת גבינה צהובה",),
    ),
    Case("D92 named", "פיצה זוגית", "רוטב ומוצרלה", MOZZARELLA_PIZZA, "lactose Y"),
    Case("D92 named", "Family pizza", "mozzarella", MOZZARELLA_PIZZA, "lactose Y"),
    Case("D92 named", "פיצה זוגית", "גבינה צהובה", MOZZARELLA_PIZZA, "lactose Y"),
    Case(
        "D92 deal",
        "דיל לזוג",
        "2 פיצות ושתייה",
        {**MOZZARELLA_PIZZA, "item_type": "deal"},
        "lactose N",
    ),
    Case("D92 caprese", "קפרזה", "", MOZZARELLA_PIZZA, "lactose Y"),
    Case("B11 vegan", "פיצה טבעונית", "", PASTA, "dairy Y vegan Y"),
    # --- B12. Stuffed leaves and vegetables -----------------------------------------
    Case("B12", "עלי גפן ממולאים", "", GREENS, "paleo N whole N"),
    Case("B12", "Stuffed vine leaves", "", GREENS, "paleo N whole N"),
    Case(
        "B12",
        "כרוב ממולא",
        "ברוטב עגבניות",
        shows(RICE, grains="ממולא"),
        "keto C paleo C whole C",
    ),
    Case(
        "B12",
        "Stuffed cabbage",
        "in tomato sauce",
        shows(RICE, grains="Stuffed"),
        "keto C paleo C whole C",
    ),
    Case(
        "B12 written",
        "Stuffed cabbage",
        "rice and herbs",
        shows(RICE, grains="rice"),
        "keto N paleo N whole N",
    ),
    Case("B12", "עלי מנגולד ממולאים", "", GREENS, "paleo C whole C veg C keto C"),
    Case("B12", "Stuffed chard", "", GREENS, "paleo C whole C veg C keto C"),
    # --- B13. Buns --------------------------------------------------------------
    Case(
        "B13",
        "שניצל בלחמנייה",
        "",
        shows(
            sandwich(meat="core", egg="core", dairy="possible", dairy_kind="other"),
            dairy="לחמנייה",
        ),
        "dairy Y lactose Y",
    ),
    Case(
        "B13",
        "Avocado in a bun",
        "",
        shows(
            sandwich(dairy="possible", dairy_kind="other", egg="possible"),
            dairy="bun",
            egg="bun",
        ),
        "dairy Y lactose Y vegan Y",
    ),
    Case(
        "B13 challah",
        "כריך אבוקדו",
        "בחלה",
        shows(sandwich(dairy="possible", dairy_kind="other"), dairy="חלה"),
        "dairy Y lactose Y vegan C",
    ),
    Case(
        "B13 challah", "Avocado sandwich", "on challah", sandwich(), "dairy Y vegan C"
    ),
    # --- B14. Batter ------------------------------------------------------------
    Case("B14", "פנקייק", "עם פירות", SWEET, "dairy N lactose N vegan N gluten N"),
    Case("B14", "Belgian waffle", "with fruit", SWEET, "dairy N lactose N vegan N"),
    Case("B14", "פרנץ' טוסט", "", SWEET, "dairy N vegan N"),
    Case("B14", "Crepe", "with jam", SWEET, "dairy N vegan N"),
    Case("B14 marked", "פנקייק טבעוני", "", SWEET, "dairy Y vegan Y"),
    Case("B14 other", "Scallion pancake", "", PASTA, "dairy C"),
    Case("B14 beside", "Ice cream in a waffle cone", "", SWEET, "gluten C"),
    # --- B15. A sweet spoon -----------------------------------------------------
    Case(
        "B15",
        "חציל קלוי",
        "טחינה, צמצום בלסמי",
        GREENS,
        "sugar C low C keto C paleo C whole C",
    ),
    Case(
        "B15",
        "Roasted eggplant",
        "Tahini, balsamic reduction",
        GREENS,
        "sugar C low C keto C paleo C whole C",
    ),
    Case("B15 inside", "כבד עוף מזוגג בסילאן", "", MEAT, "sugar N low N keto N"),
    Case(
        "B15 inside",
        "Chicken livers",
        "glazed with onion jam",
        MEAT,
        "sugar N low N keto N",
    ),
    Case("B15 plain", "חציל קלוי", "טחינה, חומץ בלסמי", GREENS, "sugar Y keto Y"),
    # --- B16. Ice cream ---------------------------------------------------------
    Case(
        "B16",
        "גלידת וניל",
        "",
        shows(
            {
                **DOUGH,
                "groups": {**DOUGH["groups"], "added_sugar": "core"},
                "sugar_kind": "other",
            },
            gluten="גלידת",
        ),
        "gluten Y",
    ),
    Case("B16", "Vanilla ice cream", "", SWEET, "gluten Y"),
    Case("B16", "גלידה", "בגביע", SWEET, "gluten C"),
    Case("B16", "Vanilla ice cream", "with a cookie", SWEET, "gluten C"),
)


@pytest.mark.parametrize("case", CASES, ids=lambda c: f"{c.ruling}: {c.name}, {c.text}")
def test_a_ruling_holds(case: Case) -> None:
    got = letters(case.record, case.name, case.text, case.category, case.options)
    pairs = case.want.split()
    want = dict(zip(pairs[::2], pairs[1::2], strict=True))
    assert {short: got[short] for short in want} == want


@pytest.mark.parametrize(
    ("name", "text"),
    [
        ("ביצים פלורנטין", "תרד ורוטב הולנדז"),
        ("Fried eggs", "asparagus, hollandaise"),
        ("ביצים בנדיקט", "תרד"),
    ],
)
def test_eggs_under_a_butter_sauce_keep_the_milk_question(name: str, text: str) -> None:
    record = shows(facts(egg="core", dairy="possible", dairy_kind="other"), dairy=name)
    assert letters(record, name, text)["dairy"] == "C"


@pytest.mark.parametrize(
    ("name", "text", "group", "short"),
    [
        ("שניצל בלחמנייה", "גבינה צהובה", "dairy", "dairy"),
        ("Schnitzel in a bun", "yellow cheese", "dairy", "dairy"),
        ("שניצל בלחמנייה", "מיונז", "egg", "vegan"),
    ],
)
def test_a_bun_with_cheese_or_mayonnaise_keeps_its_question(
    name: str, text: str, group: str, short: str
) -> None:
    bun = "לחמנייה" if "לחמנייה" in name else "bun"
    changes = {group: "possible"}
    if group == "dairy":
        changes["dairy_kind"] = "other"
    record = shows(sandwich(**changes), **{group: bun})
    assert letters(record, name, text)[short] != "Y"


@pytest.mark.parametrize(
    ("name", "text"), [("ג'לטו", "עם ביסקוטי"), ("Gelato", "with biscotti")]
)
def test_an_ice_cream_with_a_biscuit_keeps_the_flour_question(
    name: str, text: str
) -> None:
    record = shows(DOUGH, gluten=name)
    assert letters(record, name, text)["gluten"] == "C"


def test_a_dish_sold_without_a_side_is_not_asked_about_one() -> None:
    assert letters(MEAT, "סטייק", "ללא תוספת")["keto"] == "Y"
    assert letters(MEAT, "סטייק", "מוגש עם תוספת")["keto"] == "C"


def test_every_ruling_has_a_case_in_both_languages() -> None:
    for ruling in [f"A{i}" for i in range(1, 10)] + [f"B{i}" for i in range(1, 17)]:
        names = [c.name + c.text for c in CASES if c.ruling.split()[0] == ruling]
        assert any("א" <= letter <= "ת" for n in names for letter in n), ruling
        if ruling != "B7":  # The unit row is one dish.
            assert any(n.isascii() or "û" in n for n in names), ruling


def test_the_record_given_is_not_changed() -> None:
    given = facts(meat="core", **LEAN)
    as_kept(given, MenuLine("המבורגר", "עם תוספת"))
    assert given == facts(meat="core", **LEAN)
