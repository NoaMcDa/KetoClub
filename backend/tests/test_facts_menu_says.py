"""What the menu's own words settle in a record (D80). Every dish is invented.

Each step that takes a caution away has its exclusions here.
"""

import copy
from typing import Any

import pytest

from app.facts import bread, doubts, menu_says, reading
from app.facts.menu_says import after_the_table, before_the_table
from app.facts.menu_words import MenuLine
from app.facts.profiles import verdict
from app.facts.reading import READING_FINGERPRINT, as_kept
from app.facts.record import parse
from app.facts.repair import answer_errors
from tests.fact_bakeoff_support import facts

WHEAT = ("gluten", "grains", "refined_grain")
POSSIBLE_WHEAT = dict.fromkeys(WHEAT, "possible")
ANIMAL = ("meat", "fish_seafood", "shellfish", "egg", "dairy", "honey", "gelatin")


def _before(line: MenuLine, record: dict[str, Any]) -> dict[str, Any]:
    kept = copy.deepcopy(record)
    fixed = before_the_table(record, line)
    assert record == kept, "the record that was given is left as it is"
    assert answer_errors(fixed) == []
    return fixed


def _after(line: MenuLine, record: dict[str, Any]) -> dict[str, Any]:
    fixed = after_the_table(record, line)
    assert answer_errors(fixed) == []
    return fixed


def _some(record: dict[str, Any]) -> set[str]:
    return {group for group, role in record["groups"].items() if role != "none"}


# --- The restaurant's mark ------------------------------------------------------


def _guesses(**changes: Any) -> dict[str, Any]:
    base: dict[str, Any] = {
        **dict.fromkeys(("fish_seafood", "shellfish", "egg", "gluten"), "possible"),
        "carb_facts": ["keto_core"],
    }
    return facts(**{**base, **changes})


@pytest.mark.parametrize(
    ("line", "left"),
    [
        (MenuLine("טופו מוקפץ (טבעוני)"), {"gluten"}),
        (MenuLine("ירקות ווק", "", "מנות טבעוניות"), {"gluten"}),
        (MenuLine("ירקות ווק", "ברוקולי, גזר. טבעוני"), {"gluten"}),
        (
            MenuLine("ירקות ווק", "ברוקולי, ללא גלוטן"),
            {"fish_seafood", "shellfish", "egg"},
        ),
        (MenuLine("Wok vegetables (vegan)"), {"gluten"}),
    ],
)
def test_a_mark_on_the_whole_dish_answers_a_guess(
    line: MenuLine, left: set[str]
) -> None:
    assert _some(_before(line, _guesses())) == left


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("ירקות ווק", "אופציה טבעונית"),
        MenuLine("ירקות ווק", "לא טבעוני"),
        MenuLine("ירקות ווק", "ברוטב טבעוני"),
        MenuLine("ירקות עם מיונז טבעוני"),
        MenuLine("ירקות ווק", "אפשר ללא גלוטן"),
        MenuLine("ירקות ווק"),
        MenuLine("Wok vegetables", "can be made vegan"),
    ],
)
def test_an_offer_or_a_mark_on_one_part_answers_nothing(line: MenuLine) -> None:
    assert _some(_before(line, _guesses())) == _some(_guesses())


def test_a_mark_does_not_answer_what_is_written() -> None:
    given = _guesses(egg="core", evidence={"egg": "ביצה"})
    assert _before(MenuLine("סלט טבעוני", "ביצה"), given)["groups"]["egg"] == "core"
    goat = facts(dairy="possible", dairy_kind="other", evidence={"dairy": "גבינת עזים"})
    line = MenuLine("סלט טבעוני", "גבינת עזים")
    assert _before(line, goat)["groups"]["dairy"] == "possible"


def test_a_vegan_dish_that_names_honey_is_still_asked() -> None:
    given = facts(honey="possible", evidence={"honey": "דבש"})
    fixed = as_kept(given, MenuLine("סלט טבעוני", "ברוטב דבש"))
    assert fixed["groups"]["honey"] == "possible"


def test_a_vegetarian_mark_is_about_meat_alone() -> None:
    given = _guesses(meat="possible")
    fixed = _before(MenuLine("ירקות ווק (צמחוני)"), given)
    assert _some(fixed) == _some(_guesses())


def test_the_soup_of_the_day_of_a_vegan_heading_fits_a_vegan() -> None:
    soup = facts(protein_level="unknown", carb_facts=["missing_info"])
    marked = as_kept(soup, MenuLine("מרק היום", "", "מרקים טבעוניים"))
    dish = parse(marked)
    assert set(ANIMAL) < set(marked["ruled_out"])
    for profile in ("vegan", "vegetarian", "dairy_free", "no_shellfish"):
        assert verdict(dish, profile).rule == "S0", profile
    # The mark says nothing of its flour or of its beans.
    for profile in ("gluten_free", "paleo", "low_carb", "no_added_sugar"):
        assert verdict(dish, profile).rule != "S0", profile
    plain = as_kept(soup, MenuLine("מרק היום", "", "מרקים"))
    assert "ruled_out" not in plain
    assert verdict(parse(plain), "vegan").rule != "S0"


# --- Sold as keto ---------------------------------------------------------------


def _keto_guess(**changes: Any) -> dict[str, Any]:
    base: dict[str, Any] = {
        **POSSIBLE_WHEAT,
        "added_sugar": "possible",
        "sugar_kind": "other",
        "carb_facts": ["carb_body"],
        "carb_load": "high",
        "carb_flags": ["check_sugar_or_starch"],
    }
    return facts(**{**base, **changes})


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("פיצה קטו"),
        MenuLine("עוגת גבינה קיטו", "ללא סוכר"),
        MenuLine("לחם שקדים", "", "מאפים קטוגניים"),
        MenuLine("Keto pancakes", "no added sugar"),
    ],
)
def test_a_dish_sold_as_keto_hides_no_starch(line: MenuLine) -> None:
    fixed = _before(line, _keto_guess())
    dish = parse(fixed)
    assert verdict(dish, "keto").verdict == "suitable"
    assert verdict(dish, "low_carb").verdict == "suitable"
    # Wheat gluten is a usual keto flour.
    assert verdict(dish, "gluten_free").rule == "M2"


@pytest.mark.parametrize(
    ("line", "record"),
    [
        (MenuLine("פיצה", "אפשר בבצק קטו"), _keto_guess()),
        (MenuLine("פיצה בגרסת קטו"), _keto_guess()),
        (MenuLine("פיצה (לא קטו)"), _keto_guess()),
        (MenuLine("פיצה", "מתאים לקטו"), _keto_guess()),
        (MenuLine("בורגר קטו", "עם צ'יפס"), _keto_guess()),
        (MenuLine("סלט קטו", "ברוטב דבש"), _keto_guess()),
        (MenuLine("Keto bowl", "with rice"), _keto_guess()),
        (
            MenuLine("פיצה קטו"),
            _keto_guess(**dict.fromkeys(WHEAT, "core")),
        ),
        (MenuLine("קארי קטו"), _keto_guess(legumes="core")),
        (
            MenuLine("מרק קטו"),
            _keto_guess(carb_facts=["missing_info"], carb_load="unknown"),
        ),
    ],
)
def test_the_word_keto_does_not_answer_a_starch_that_is_named(
    line: MenuLine, record: dict[str, Any]
) -> None:
    fixed = _before(line, record)
    assert fixed["carb_facts"] == record["carb_facts"]
    assert fixed["carb_flags"] == record["carb_flags"]
    assert fixed["groups"]["added_sugar"] == "possible"
    assert verdict(parse(fixed), "keto").verdict != "suitable"


# --- A name that is meat --------------------------------------------------------


@pytest.mark.parametrize(
    ("name", "cut"),
    [
        ("סטייק אנטריקוט", True),
        ("סינטה 300 גרם", True),
        ("שווארמה", True),
        ("שניצל", False),
        ("פרגית", False),
        ("Sirloin steak", True),
        ("Entrecôte", True),
        ("Schnitzel", False),
    ],
)
def test_a_dish_called_a_steak_is_meat(name: str, cut: bool) -> None:
    word = name.split()[0]
    given = facts(
        **POSSIBLE_WHEAT,
        meat="possible",
        fish_seafood="possible",
        protein_level="unknown",
        carb_facts=["missing_info"],
        evidence=dict.fromkeys(WHEAT, word),
    )
    fixed = _before(MenuLine(name, "", "עיקריות"), given)
    assert fixed["groups"]["meat"] == "core"
    assert fixed["groups"]["fish_seafood"] == "none"
    assert fixed["protein_level"] == "high"
    assert ("missing_info" in fixed["carb_facts"]) is not cut
    assert fixed["groups"]["gluten"] == ("none" if cut else "possible")


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("סטייק כרובית"),
        MenuLine("סטייק סלרי"),
        MenuLine("סטייק דג"),
        MenuLine("שניצל טופו"),
        MenuLine("שניצל טבעוני"),
        MenuLine("שניצל תירס"),
        MenuLine("שניצל", "חזה מהצומח"),
        MenuLine("שניצל", "", "צמחוני"),
        MenuLine("שווארמה", "סייטן מתובל"),
        MenuLine("שווארמה פטריות"),
        MenuLine("סטייק חלומי"),
        MenuLine("שווארמה", "", "עיקריות", ("הודו", "טופו")),
        MenuLine("סלט עם סטייק"),
        MenuLine("צ'יפס ברוטב סטייק"),
        MenuLine("Cauliflower steak"),
        MenuLine("סטייק אבטיח", "על הגריל"),
        MenuLine("סטייק קולרבי"),
        MenuLine("שניצל ברוקולי"),
        MenuLine('שניצל תפו"א'),
        MenuLine("שווארמה ירקות שורש"),
        MenuLine("שניצל סול"),
        MenuLine("Watermelon steak"),
        MenuLine("Leek shawarma"),
        MenuLine("Mahi steak"),
        MenuLine("Plant-based schnitzel"),
        MenuLine("Vegan shawarma"),
        MenuLine("Steak fries"),
        MenuLine("Salad with steak"),
    ],
)
def test_a_steak_of_something_else_stays_as_it_was(line: MenuLine) -> None:
    given = facts(**POSSIBLE_WHEAT, evidence=dict.fromkeys(WHEAT, "סטייק"))
    assert _before(line, given) == given


@pytest.mark.parametrize(
    ("line", "shown"),
    [
        (MenuLine("סטייק בציפוי פריך"), "סטייק"),
        (MenuLine("סטייק ברוטב פטל"), "סטייק"),
        (MenuLine("סטייק טחון"), "סטייק"),
        (MenuLine("סטייק הבית"), "סטייק הבית"),
        (MenuLine("סטייק קצוץ"), "סטייק"),
        (MenuLine("סטייק", "עם טבעות בצל"), "סטייק"),
        (MenuLine("סטייק עם צ'יפס"), "סטייק"),
        (MenuLine("Salisbury steak"), "steak"),
        (MenuLine("Steak frites"), "Steak"),
        (MenuLine("Chicken fried steak"), "steak"),
        (MenuLine("שניצל"), "שניצל"),
        (MenuLine("Steak in gravy"), "steak"),
        (MenuLine("Crispy steak"), "steak"),
        (MenuLine("המבורגר"), "המבורגר"),
        (MenuLine("קבב"), "קבב"),
        (MenuLine("נקניקיות"), "נקניקיות"),
    ],
)
def test_only_a_plain_cut_loses_the_question_about_flour(
    line: MenuLine, shown: str
) -> None:
    given = facts(
        **POSSIBLE_WHEAT,
        meat="core",
        protein_level="high",
        carb_facts=["keto_core"],
        evidence=dict.fromkeys(WHEAT, shown),
    )
    assert _before(line, given) == given


# --- Teff, oats and soy sauce ---------------------------------------------------


def _gluten(words: str) -> dict[str, Any]:
    return facts(gluten="core", evidence={"gluten": words}, carb_facts=["keto_core"])


@pytest.mark.parametrize(
    ("line", "words"),
    [
        (MenuLine("תבשיל עדשים", "על אינג'ירה מטף"), "אינג'ירה"),
        (MenuLine("יוגורט ופירות", "גרנולה"), "גרנולה"),
        (MenuLine("עוף מוקפץ", "ירקות, רוטב סויה"), "רוטב סויה"),
        (MenuLine("Chicken stir fry", "soy sauce"), "soy sauce"),
        (MenuLine("Yogurt", "oats and berries"), "oats"),
    ],
)
def test_what_may_hold_wheat_is_a_question(line: MenuLine, words: str) -> None:
    fixed = _before(line, _gluten(words))
    assert verdict(parse(fixed), "gluten_free").rule == "M2"


@pytest.mark.parametrize(
    ("line", "words"),
    [
        (MenuLine("עוף טריאקי", "רוטב סויה"), "רוטב סויה"),
        (MenuLine("עוף בגלייז סויה"), "סויה"),
        (MenuLine("באו עוף", "רוטב סויה"), "רוטב סויה"),
        (MenuLine("Udon", "soy sauce, ginger"), "soy sauce"),
        (MenuLine("עוף ברוטב סויה"), "רוטב סויה"),
        (MenuLine("עוף", "רוטב סויה, נודלס"), "רוטב סויה"),
        (MenuLine("עוף", "רוטב סויה, קמח"), "רוטב סויה, קמח"),
        (MenuLine("לביבות שיבולת שועל", "קמח חיטה"), "שיבולת שועל"),
        (MenuLine("עוף בפיתה"), "פיתה"),
        (MenuLine("Chicken in soy glaze"), "soy"),
        (MenuLine("Granola", "wheat flakes"), "granola"),
        (MenuLine("עוף"), ""),
    ],
)
def test_wheat_and_a_sauce_that_is_the_dish_are_refused(
    line: MenuLine, words: str
) -> None:
    given = _gluten(words) if words else facts(gluten="core", carb_facts=["keto_core"])
    assert _before(line, given) == given


# --- Dairy words that are no dairy ----------------------------------------------


def _dairy(words: str) -> dict[str, Any]:
    return facts(dairy="removable", dairy_kind="other", evidence={"dairy": words})


@pytest.mark.parametrize(
    ("line", "words"),
    [
        (MenuLine("סלט סלק", "פיסטוק חלבי, נענע"), "פיסטוק חלבי"),
        (MenuLine("דג בחלב קוקוס"), "חלב קוקוס"),
        (MenuLine("עוף סאטה", "חמאת בוטנים"), "חמאת בוטנים"),
        (MenuLine("Fish curry", "coconut milk"), "coconut milk"),
    ],
)
def test_a_coconuts_milk_is_no_dairy(line: MenuLine, words: str) -> None:
    fixed = _before(line, _dairy(words))
    assert fixed["groups"]["dairy"] == "none"
    assert fixed["dairy_kind"] == "none"
    assert "dairy" not in fixed["evidence"]


@pytest.mark.parametrize(
    ("line", "words"),
    [
        (MenuLine("סלט סלק", "פיסטוק חלבי, לאבנה"), "פיסטוק חלבי"),
        (MenuLine("קארי בחלב קוקוס ושמנת"), "חלב קוקוס ושמנת"),
        (MenuLine("קארי בחלב קוקוס", "חמאה"), "חלב קוקוס"),
        (MenuLine("טיקה מסאלה", "חלב קוקוס"), "חלב קוקוס"),
        (MenuLine("עוגה", "חמאת בוטנים", "קינוחים"), "חמאת בוטנים"),
        (MenuLine("קפה", "", "", ("חלב סויה", "חלב רגיל")), "חלב סויה"),
        (MenuLine("Smoothie", "almond milk, yogurt"), "almond milk"),
        (MenuLine("Waffle", "peanut butter, milk chocolate"), "peanut butter"),
        (MenuLine("מרק", "חלב"), "חלב"),
        # Goat is no oat.
        (MenuLine("Beet salad", "goat yogurt"), "goat yogurt"),
        (MenuLine("Panna cotta", "goat milk"), "goat milk"),
        # Butter, sugar, eggs and almonds; and a fish fried in butter.
        (MenuLine("קרואסון", "קרם שקדים"), "קרם שקדים"),
        (MenuLine("Pear tart", "almond cream"), "almond cream"),
        (MenuLine("מוסר בחמאת שקדים"), "חמאת שקדים"),
        (MenuLine("Trout in almond butter"), "almond butter"),
        (MenuLine("Coconut cream pie"), "coconut cream"),
        # A cheese that is named beside the coconut, known here or not.
        (MenuLine("קארי", "פניר בחלב קוקוס"), "פניר, חלב קוקוס"),
        (MenuLine("Curry", "raita, coconut milk"), "raita, coconut milk"),
        (MenuLine("קארי", "גבינצ'ולה, חלב קוקוס"), "גבינצ'ולה, חלב קוקוס"),
        (MenuLine("Curry", "quark-ish, coconut milk"), "quark-ish, coconut milk"),
        (MenuLine("תפריט חלבי"), "חלבי"),
    ],
)
def test_another_dairy_word_keeps_the_dairy(line: MenuLine, words: str) -> None:
    assert _before(line, _dairy(words))["groups"]["dairy"] == "removable"


def test_the_milk_of_a_plant_is_still_no_dairy() -> None:
    for line, words in (
        (MenuLine("Smoothie", "banana, peanut butter, oat milk"), "oat milk"),
        (MenuLine("שייק תמרים", "חלב שקדים"), "חלב שקדים"),
        (MenuLine("גלידת קוקוס", "קרם קוקוס, ליים"), "קרם קוקוס"),
        (MenuLine("Satay", "peanut butter and coconut milk"), "Peanut butter"),
    ):
        assert _before(line, _dairy(words))["groups"]["dairy"] == "none", line


# --- A fish or a meat that a model may misread ----------------------------------

FISH = {"fish_seafood": "core"}
SEAFOOD = {"fish_seafood": "core", "shellfish": "core"}
MEAT = {"meat": "core"}


def _animals(line: MenuLine, **given: Any) -> dict[str, str]:
    groups = _before(line, facts(**given))["groups"]
    return {g: role for g, role in groups.items() if g in ANIMAL and role != "none"}


@pytest.mark.parametrize(
    ("line", "found"),
    [
        (MenuLine("דניס"), FISH),
        (MenuLine("דניס בגריל", "תפוחי אדמה"), FISH),
        (MenuLine("הלברק של סבתא"), FISH),
        (MenuLine("לברק או דניס"), FISH),
        (MenuLine("מוסר ים צלוי", "אפשר טבעוני"), FISH),
        (MenuLine("Trout amandine"), FISH),
        (MenuLine("קלמרי", "עם איולי טבעוני"), SEAFOOD),
        (MenuLine("Seared scallops", "corn puree"), SEAFOOD),
        (MenuLine("פרגית במרינדה"), MEAT),
        (MenuLine("שקדי עגל"), MEAT),
        (MenuLine("Picanha"), MEAT),
        # A part of the dish, or one of two.
        (MenuLine("פסטה", "שרימפס, שום"), dict.fromkeys(SEAFOOD, "removable")),
        (MenuLine("שיפודים", "פרגית, פלפל"), {"meat": "removable"}),
        (MenuLine("פורל / טופו"), {"fish_seafood": "removable"}),
        (MenuLine("סלט", "חסה בתוספת אנשובי"), {"fish_seafood": "removable"}),
    ],
)
def test_a_named_fish_or_cut_is_in_the_dish(
    line: MenuLine, found: dict[str, str]
) -> None:
    assert _animals(line) == found


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("שרימפס טבעוני"),
        MenuLine("קלמרי (טבעוני)"),
        MenuLine("קלמרי", "", "צמחוני וטבעוני"),
        MenuLine("טופו בסגנון שרימפס"),
        MenuLine("חטיף בטעם שרימפס"),
        MenuLine("סלט (ללא טונה)"),
        MenuLine("סלט", "ניתן להוסיף שרימפס"),
        MenuLine("סלט", "תוספת סינטה 20"),
        MenuLine("השקשוקה של דניס"),
        MenuLine("דניס קינמון", "", "מאפים"),
        MenuLine("קרואסון שקדים"),
        MenuLine("סטייק סינטה כרובית"),
        MenuLine("Mushroom scallops"),
        MenuLine("Watermelon tuna"),
        MenuLine("Vegan shrimp"),
        MenuLine("Scalloped potatoes"),
        MenuLine("קוד קופון"),
    ],
)
def test_a_word_that_only_looks_like_one_adds_nothing(line: MenuLine) -> None:
    assert _animals(line) == {}


def test_a_name_is_only_a_floor() -> None:
    given = {"fish_seafood": "removable", "evidence": {"fish_seafood": "דניס"}}
    assert _animals(MenuLine("דניס"), **given) == {"fish_seafood": "removable"}
    assert _animals(MenuLine("דניס"), fish_seafood="possible") == FISH


# --- Facts that contradict each other -------------------------------------------


def test_a_body_of_starch_with_only_a_grain_to_be_it_is_that_grain() -> None:
    given = facts(
        **POSSIBLE_WHEAT, carb_facts=["carb_body"], carb_load="high", egg="core"
    )
    fixed = _before(MenuLine("כדורי הבית"), given)
    assert fixed["groups"]["grains"] == "core"
    assert fixed["groups"]["gluten"] == "possible", "which grain is still asked"
    for line in (
        MenuLine("כדורי תפוחי אדמה"),
        MenuLine("צלחת פירות"),
        MenuLine("Sweet potato balls", "chips"),
    ):
        assert _before(line, given) == given
    beans = {**given, "groups": {**given["groups"], "legumes": "core"}}
    assert _before(MenuLine("כדורי הבית"), beans) == beans


def test_a_body_of_grain_is_a_high_load() -> None:
    given = facts(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["carb_body"], carb_load="moderate"
    )
    assert _before(MenuLine("כיסוני בצק"), given)["carb_load"] == "high"
    for name in ("סיגר מרוקאי", "אגרול ירקות", "Rice paper rolls"):
        assert _before(MenuLine(name), given)["carb_load"] == "moderate"


# --- Protein --------------------------------------------------------------------


def _sweet(**changes: Any) -> dict[str, Any]:
    base: dict[str, Any] = {
        "dairy": "core",
        "dairy_kind": "other",
        "added_sugar": "core",
        "sugar_kind": "other",
        "protein_level": "medium",
        "carb_facts": ["carb_body"],
        "carb_load": "high",
    }
    return facts(**{**base, **changes})


def test_a_dessert_is_low_in_protein() -> None:
    for line in (
        MenuLine("עוגת גבינה"),
        MenuLine("השמש", "", "קינוחים"),
        MenuLine("Cheesecake"),
    ):
        assert _after(line, _sweet())["protein_level"] == "low"
    pie = _sweet(added_sugar="none", sugar_kind="none", meat="core")
    assert _after(MenuLine("פאי רועים"), pie)["protein_level"] == "medium"
    fish = _sweet(added_sugar="none", sugar_kind="none")
    assert _after(MenuLine("Fish cakes"), fish)["protein_level"] == "medium"


def test_cheese_on_a_salad_makes_it_medium() -> None:
    given = facts(
        dairy="removable",
        dairy_kind="other",
        protein_level="low",
        carb_facts=["keto_core"],
        evidence={"dairy": "פטה"},
    )
    assert _after(MenuLine("סלט יווני", "פטה"), given)["protein_level"] == "medium"
    assert _after(MenuLine("ירקות צלויים", "פטה"), given)["protein_level"] == "low"
    vegan = {**given, "evidence": {"dairy": "שמנת"}}
    assert _after(MenuLine("סלט הבית", "שמנת"), vegan)["protein_level"] == "low"


def test_a_plate_of_hummus_is_a_dish() -> None:
    given = facts(
        item_type="dip",
        legumes="core",
        protein_level="medium",
        carb_facts=["carb_body"],
        carb_load="moderate",
    )
    assert _after(MenuLine("חומוס פול"), given)["item_type"] == "dish"
    assert _after(MenuLine("ממרח עדשים"), given)["item_type"] == "dip"
    spread = {**given, "protein_level": "low"}
    assert _after(MenuLine("חומוס"), spread)["item_type"] == "dip"


# --- A vegan version ------------------------------------------------------------


def _curry(**changes: Any) -> dict[str, Any]:
    base: dict[str, Any] = {
        "meat": "core",
        "dairy": "core",
        "dairy_kind": "other",
        "protein_level": "high",
        "carb_facts": ["keto_core"],
    }
    return facts(**{**base, **changes})


@pytest.mark.parametrize(
    "description",
    [
        "אופציה טבעונית",
        "ניתן להכין טבעוני",
        "אפשר לקבל גם בגרסה טבעונית",
        "קיים גם בטבעוני",
        "יש גם טבעוני",
        "אין אגוזים, אפשר טבעוני",
        "vegan on request",
        "vegan option available",
        "can be made vegan",
    ],
)
def test_a_vegan_version_is_a_change(description: str) -> None:
    fixed = _after(MenuLine("תבשיל עוף", description), _curry())
    assert verdict(parse(fixed), "vegan").rule == "M1"
    assert fixed["option_exists"] == ["meat", "dairy"]


@pytest.mark.parametrize(
    "description",
    [
        "אפשר גבינה טבעונית",
        "ניתן להוסיף רוטב טבעוני",
        "אופציה לקציצה טבעונית",
        "אין אפשרות טבעונית",
        "לא ניתן להכין טבעוני",
        "אי אפשר להכין טבעוני",
        "No vegan option",
        "Vegan option not available",
        "קינוח: אופציה טבעונית",
        "vegan option for dessert",
        "vegan cheese available",
        "",
    ],
)
def test_a_vegan_part_is_no_vegan_version(description: str) -> None:
    given = _curry()
    assert _after(MenuLine("תבשיל עוף", description), given) == given


def test_a_rice_paper_roll_with_a_vegan_sauce_to_choose_has_another() -> None:
    given = facts(carb_facts=["coated"], carb_load="moderate")
    line = MenuLine("רול דפי אורז", "ירקות. אפשר ברוטב טבעוני")
    fixed = _after(line, given)
    assert _some(fixed) == {"fish_seafood", "shellfish"}
    assert verdict(parse(fixed), "vegan").rule == "M2"
    assert _after(MenuLine("רול דפי אורז", "ירקות"), given) == given


# --- The steps together ---------------------------------------------------------


# --- The third check: general rules about food (2026-12-24) -------------------------

A_DANISH: dict[str, Any] = {
    **dict.fromkeys(WHEAT, "core"),
    "carb_facts": ["carb_body"],
    "carb_load": "high",
    "protein_level": "low",
    "evidence": dict.fromkeys(WHEAT, "דניס"),
}


def test_a_sea_bream_read_as_a_pastry_is_a_fish() -> None:
    fixed = _before(MenuLine("דניס בתנור", "לימון, שמן זית ועשבים"), facts(**A_DANISH))
    assert _some(fixed) == {"fish_seafood"}
    assert (fixed["carb_load"], fixed["protein_level"]) == ("trace", "high")
    assert fixed["carb_facts"] == ["keto_core"]


def test_what_else_came_with_the_pastry_is_a_question() -> None:
    shown = {**A_DANISH["evidence"], "dairy": "דניס"}
    more = {"dairy": "core", "dairy_kind": "other", "evidence": shown}
    given = facts(**{**A_DANISH, **more})
    fixed = _before(MenuLine("דניס בתנור", "חמאה ולימון"), given)
    assert fixed["groups"]["dairy"] == "possible"
    assert fixed["groups"]["gluten"] == "none"


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("דניס וניל"),
        MenuLine("דניס", "מאפה חמאה"),
        MenuLine("דניס בציפוי פריך"),
        MenuLine("דניס וולינגטון"),
        MenuLine("דניס", "ברוטב סויה"),
        MenuLine("דניס", "על קוסקוס"),
        MenuLine("סלמון וולינגטון"),
        MenuLine("Salmon Wellington"),
    ],
)
def test_the_flour_of_a_fish_dish_stays_where_a_word_may_mean_it(
    line: MenuLine,
) -> None:
    name = line.name.split()[0]
    given = facts(**{**A_DANISH, "evidence": dict.fromkeys(WHEAT, name)})
    assert _before(line, given)["groups"]["gluten"] == "core"


@pytest.mark.parametrize("name", ["סלט שניצל", "Schnitzel salad", "סלט פרגית"])
def test_a_salad_called_by_its_meat_has_it(name: str) -> None:
    given = facts(meat="possible", evidence={"meat": name})
    assert _before(MenuLine(name, "חסה, מלפפון"), given)["groups"]["meat"] == "core"


def test_a_salad_of_tofu_schnitzel_has_no_meat() -> None:
    line = MenuLine("סלט שניצל טופו")
    assert _before(line, facts())["groups"]["meat"] == "none"


def _sugar(words: str) -> dict[str, Any]:
    return facts(
        added_sugar="possible",
        sugar_kind="other",
        evidence={"added_sugar": words},
        carb_facts=["keto_core"],
        carb_flags=["check_sugar_or_starch"],
    )


@pytest.mark.parametrize(
    ("line", "words"),
    [
        (MenuLine("סלט מטבוחה"), "מטבוחה"),
        (MenuLine("קציצות", "ברוטב עגבניות"), "רוטב עגבניות"),
        (MenuLine("Aubergine", "tomato sauce, basil"), "tomato sauce"),
        (MenuLine("Pickles"), "Pickles"),
    ],
)
def test_a_tomato_sauce_is_not_asked_about_sugar(line: MenuLine, words: str) -> None:
    fixed = _before(line, _sugar(words))
    assert fixed["groups"]["added_sugar"] == "none"
    assert fixed["carb_flags"] == []


@pytest.mark.parametrize(
    ("line", "words"),
    [
        (MenuLine("מטבוחה מתוקה"), "מטבוחה"),
        (MenuLine("מטבוחה", "עם סילאן"), "מטבוחה"),
        (MenuLine("קציצות", "רוטב עגבניות, רוטב הבית"), "רוטב עגבניות"),
        (MenuLine("Aubergine", "tomato sauce, honey"), "tomato sauce"),
        (MenuLine("Aubergine", "tomato chutney"), "tomato chutney"),
    ],
)
def test_a_sweet_word_or_another_sauce_keeps_the_question(
    line: MenuLine, words: str
) -> None:
    assert _before(line, _sugar(words)) == _sugar(words)


@pytest.mark.parametrize("wrote", ["none", "possible"])
def test_seafood_on_a_menu_is_shellfish(wrote: str) -> None:
    for words in ("פירות ים", "seafood"):
        given = facts(
            fish_seafood="core", shellfish=wrote, evidence={"fish_seafood": words}
        )
        fixed = _before(MenuLine("Stew", words), given)
        assert fixed["groups"]["shellfish"] == "core"
    fish = facts(fish_seafood="core", evidence={"fish_seafood": "bass"})
    assert _before(MenuLine("Stew", "bass"), fish)["groups"]["shellfish"] == "none"


def _fried(words: str, **changes: Any) -> dict[str, Any]:
    return facts(
        **{"deep_fried": "removable", "evidence": {"deep_fried": words}}, **changes
    )


def test_fries_and_an_unnamed_coating_may_have_flour() -> None:
    for words in ("צ'יפס", "fries"):
        fixed = _before(MenuLine("Grilled chicken", words), _fried(words))
        assert {fixed["groups"][g] for g in WHEAT} == {"possible"}
    asked = _fried("מטוגן", carb_facts=["keto_core"], carb_flags=["check_coating"])
    fixed = _before(MenuLine("קלמרי מטוגן"), asked)
    assert fixed["groups"]["gluten"] == "possible"


@pytest.mark.parametrize(
    ("line", "words"),
    [
        (MenuLine("עוף", "צ'יפס (ללא גלוטן)"), "עוף"),
        (MenuLine("עוף", "טורטייה צ'יפס"), "צ'יפס"),
        (MenuLine("Guacamole", "corn chips"), "chips"),
        (MenuLine("עוף (ללא גלוטן)", "צ'יפס"), "צ'יפס"),
        (MenuLine("כרובית מטוגנת"), "מטוגנת"),
    ],
)
def test_other_frying_adds_no_question(line: MenuLine, words: str) -> None:
    assert _before(line, _fried(words))["groups"]["gluten"] == "none"


def _coating(words: str) -> dict[str, Any]:
    return facts(
        **dict.fromkeys(WHEAT, "core"),
        meat="core",
        evidence=dict.fromkeys(WHEAT, words),
        carb_facts=["coated", "keto_core"],
        carb_load="moderate",
    )


@pytest.mark.parametrize(
    ("line", "words", "role"),
    [
        (MenuLine("עוף", "בציפוי פריך"), "ציפוי פריך", "possible"),
        (MenuLine("Chicken", "crispy coating"), "crispy coating", "possible"),
        (MenuLine("עוף", "בציפוי פנקו פריך"), "ציפוי פריך", "core"),
        (MenuLine("שניצל קריספי"), "קריספי", "core"),
        (MenuLine("Chicken", "beer batter"), "batter", "core"),
    ],
)
def test_a_coating_that_is_only_crispy_is_a_question(
    line: MenuLine, words: str, role: str
) -> None:
    assert _before(line, _coating(words))["groups"]["gluten"] == role


def _wrapped(load: str, *carb_facts: str) -> dict[str, Any]:
    return facts(
        **dict.fromkeys(WHEAT, "core"),
        meat="core",
        protein_level="medium",
        carb_facts=list(carb_facts),
        carb_load=load,
    )


@pytest.mark.parametrize(
    ("line", "load"),
    [
        (MenuLine("סיגרים מרוקאים", "במילוי בשר טלה"), "moderate"),
        (MenuLine("Moroccan cigars", "lamb and mint"), "moderate"),
        (MenuLine("סיגרים", "במילוי בשר ואורז"), "high"),
        (MenuLine("סיגר טלה", "על קוסקוס"), "high"),
        (MenuLine("סיגר טלה", "עם סילאן"), "high"),
        (MenuLine("Lamb cigars", "with mashed potato"), "high"),
        (MenuLine("Lamb pie"), "high"),
    ],
)
def test_one_thin_sheet_is_a_moderate_load(line: MenuLine, load: str) -> None:
    assert _before(line, _wrapped("high", "carb_body"))["carb_load"] == load


@pytest.mark.parametrize(
    ("line", "load"),
    [
        (MenuLine("גיוזה עוף"), "high"),
        (MenuLine("Beef dumplings"), "high"),
        (MenuLine("מרק וונטון"), "moderate"),
        (MenuLine("Salad with gyoza"), "moderate"),
    ],
)
def test_a_shell_of_dough_is_a_high_load(line: MenuLine, load: str) -> None:
    given = _wrapped("moderate", "coated", "keto_core")
    assert _before(line, given)["carb_load"] == load


@pytest.mark.parametrize(
    ("line", "words", "role"),
    [
        (MenuLine("פנה פטריות", "שמנת, שום"), "שמנת", "core"),
        (MenuLine("Mushroom penne", "cream and garlic"), "cream", "core"),
        (MenuLine("פנה פטריות", "שמנת חמוצה מעל"), "שמנת חמוצה", "removable"),
        (MenuLine("פנה", "רוטב עגבניות / שמנת"), "שמנת", "removable"),
        (MenuLine("Penne", "tomato or cream"), "cream", "removable"),
        (MenuLine("Penne", "", "", ("tomato", "cream")), "cream", "removable"),
        (MenuLine("Penne", "parmesan on top"), "parmesan", "removable"),
        (MenuLine("Baked potato", "cream"), "cream", "removable"),
    ],
)
def test_the_cream_of_a_pasta_is_its_sauce(
    line: MenuLine, words: str, role: str
) -> None:
    given = facts(
        **dict.fromkeys(WHEAT, "core"),
        dairy="removable",
        dairy_kind="other",
        evidence={"dairy": words},
        carb_facts=["carb_body"],
        carb_load="high",
    )
    assert _before(line, given)["groups"]["dairy"] == role


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("קפה הפוך"),
        MenuLine("נס על חלב"),
        MenuLine("קפה קר", "אספרסו, חלב וקרח"),
        MenuLine("Cappuccino"),
        MenuLine("Iced latte", "espresso, milk"),
    ],
)
def test_the_milk_of_a_coffee_can_be_another(line: MenuLine) -> None:
    fixed = _before(line, _milky("milk" if line.name.isascii() else "חלב"))
    assert fixed["groups"]["dairy"] == "removable"
    assert verdict(parse(fixed), "vegan").rule == "M1"
    # The menu does not offer it, so in delivery mode it is still refused.
    assert "dairy" not in fixed.get("option_exists", [])


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("אייס קפה"),
        MenuLine("ברד קפה"),
        MenuLine("קפה הפוך", "עם קצפת"),
        MenuLine("קפה וייטנאמי", "חלב מרוכז"),
        MenuLine("צ'אי לאטה"),
        MenuLine("Coffee frappé"),
        MenuLine("Latte", "whipped cream"),
        MenuLine("Affogato", "coffee over vanilla ice cream"),
        MenuLine("Milkshake"),
        MenuLine("שוקו חם"),
    ],
)
def test_milk_that_is_mixed_in_before_the_order_stays(line: MenuLine) -> None:
    given = _milky("milk" if line.name.isascii() else "חלב")
    assert _before(line, given)["groups"]["dairy"] == "core"


def _milky(words: str, **changes: Any) -> dict[str, Any]:
    base: dict[str, Any] = {
        "item_type": "drink",
        "dairy": "core",
        "dairy_kind": "other",
        "evidence": {"dairy": words},
        "carb_facts": ["keto_core", "adjustable_drink"],
        "carb_load": "moderate",
    }
    return facts(**{**base, **changes})


@pytest.mark.parametrize(
    ("line", "words", "role"),
    [
        (MenuLine("פולנטה עם גבינה"), "גבינה", "removable"),
        (MenuLine("אבטיח עם גבינה בולגרית"), "גבינה בולגרית", "removable"),
        (MenuLine("Hash browns with cheese"), "cheese", "removable"),
        (MenuLine("Roast beetroot with feta"), "feta", "removable"),
        # It is baked or melted in, or there is more dairy, or it is the dish.
        (MenuLine("פיצה עם גבינה"), "גבינה", "core"),
        (MenuLine("בורקס עם גבינה"), "גבינה", "core"),
        (MenuLine("פולנטה עם גבינה", "ושמנת"), "גבינה", "core"),
        (MenuLine("עגבניות עם מוצרלה"), "מוצרלה", "core"),
        (MenuLine("Pasta with cheese"), "cheese", "core"),
        (MenuLine("Chicken with cheese sauce"), "cheese sauce", "core"),
        (MenuLine("Potato with cheese", "baked in cream"), "cheese", "core"),
        (MenuLine("Cheese platter"), "Cheese", "core"),
    ],
)
def test_cheese_after_with_lies_on_top(line: MenuLine, words: str, role: str) -> None:
    given = _milky(words, item_type="dish", carb_facts=["keto_core"])
    assert _before(line, given)["groups"]["dairy"] == role


def test_a_sabich_is_medium_in_protein() -> None:
    for name in ("סביח", "Sabich plate"):
        given = facts(egg="possible", protein_level="low")
        assert _after(MenuLine(name), given)["protein_level"] == "medium"
    vegan = facts(protein_level="low")
    assert _after(MenuLine("סביח טבעוני"), vegan)["protein_level"] == "low"


def test_a_record_that_is_refused_is_returned_as_it_came() -> None:
    bad = facts(honey="core")
    assert before_the_table(bad, MenuLine("סלט")) == bad
    assert after_the_table(bad, MenuLine("סלט")) == bad


def test_what_is_not_a_dish_gets_nothing() -> None:
    given = facts(item_type="not_a_dish", protein_level="unknown", carb_load="unknown")
    assert as_kept(given, MenuLine("סטייק קטו טבעוני")) == given


def test_the_fingerprint_holds_the_word_lists_and_the_versions(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    assert len(READING_FINGERPRINT) == 64
    assert "LOGIC_VERSION" in dict(reading._words_of(doubts))
    words = dict(reading._words_of(bread))
    assert "כריכון" in words["_SANDWICH"]
    assert words["LOGIC_VERSION"] == str(bread.LOGIC_VERSION)
    assert "_CUT" in dict(reading._words_of(menu_says))
    monkeypatch.setattr(bread, "_SANDWICH", ("אחר", "other"))
    assert dict(reading._words_of(bread)) != words
