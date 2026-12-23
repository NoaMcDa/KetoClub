"""What the menu's own words settle in a record (D80). Every dish is invented.

Each step that takes a caution away has its exclusions here.
"""

import copy
from typing import Any

import pytest

from app.facts import bread, menu_says, reading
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
        MenuLine("סטייק טונה"),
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
        MenuLine("Salmon steak"),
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
        (MenuLine("סלמון בגלייז סויה"), "סויה"),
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
        (MenuLine("תפריט חלבי"), "חלבי"),
    ],
)
def test_another_dairy_word_keeps_the_dairy(line: MenuLine, words: str) -> None:
    assert _before(line, _dairy(words))["groups"]["dairy"] == "removable"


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
    words = dict(reading._words_of(bread))
    assert "כריכון" in words["_SANDWICH"]
    assert words["LOGIC_VERSION"] == str(bread.LOGIC_VERSION)
    assert "_CUT" in dict(reading._words_of(menu_says))
    monkeypatch.setattr(bread, "_SANDWICH", ("אחר", "other"))
    assert dict(reading._words_of(bread)) != words
