"""The owner's bread rule (D80), in Hebrew and in English. Every dish is
invented."""

import copy
from typing import Any

import pytest

from app.facts.bread import with_bread
from app.facts.menu_words import MenuLine
from app.facts.names import Profile, Verdict
from app.facts.profiles import only_the_bread, verdict, waiter_actions
from app.facts.reading import as_kept
from app.facts.record import parse
from app.facts.repair import answer_errors
from tests.fact_bakeoff_support import facts

WHEAT = ("gluten", "grains", "refined_grain")
BREAD_FIVE = ("keto", "low_carb", "gluten_free", "paleo", "whole_food")


def _filled(words: str = "", **changes: Any) -> dict[str, Any]:
    """Chicken in bread as the instructions before D80 had it: the bread comes
    off. What a model still writes when it misses the rule."""
    base: dict[str, Any] = {
        **dict.fromkeys(WHEAT, "removable"),
        "meat": "core",
        "protein_level": "high",
        "carb_facts": ["keto_core", "in_bread"],
    }
    if words:
        base["evidence"] = dict.fromkeys(WHEAT, words)
    return facts(**{**base, **changes})


def _read(line: MenuLine, record: dict[str, Any]) -> dict[str, Any]:
    before = copy.deepcopy(record)
    fixed = with_bread(record, line)
    assert record == before, "the record that was given is left as it is"
    assert answer_errors(fixed) == []
    assert with_bread(fixed, line) == fixed, "a second reading changes nothing"
    return fixed


def _letters(record: dict[str, Any]) -> str:
    short = {Verdict.SUITABLE: "Y", Verdict.NOT_SUITABLE: "N"}
    dish = parse(record)
    return "".join(short.get(verdict(dish, p).verdict, "C") for p in BREAD_FIVE)


def _said(record: dict[str, Any], profile: Profile) -> list[str]:
    dish = parse(record)
    return [a.kind for a in waiter_actions(dish, verdict(dish, profile))]


# --- 1 to 3: the bread is the dish ------------------------------------------------


@pytest.mark.parametrize(
    ("name", "description", "category"),
    [
        ("כריך חזה עוף", "עגבנייה, חסה וחרדל", "עיקריות"),
        ("סנדוויץ' חביתה", "", "בוקר"),
        ("סנדביץ חביתה", "", "בוקר"),
        ("הבאגט של אבא", "חזה עוף, חסה", "עיקריות"),
        ("חזה עוף בבאגט", "חסה ועגבנייה", "עיקריות"),
        ("חזה עוף על ג'בטה", "", "עיקריות"),
        ("בייגל סלמון", "", "בוקר"),
        ("טורטייה עוף", "חסה ואיולי", "עיקריות"),
        ("בוריטו עוף", "", "מקסיקו"),
        ("ראפ עוף", "", "עיקריות"),
        ("עוף בטורטיה", "", "עיקריות"),
        ("לאפה רול עוף ואבוקדו", "", "עיקריות"),
        ("טאקו עוף", "סלסה", "מקסיקו"),
        ("ברוסקטה עוף ופלפלים", "", "ראשונות"),
        ("טוסט עוף", "", "עיקריות"),
        ("קרוסטיני עוף", "", "ראשונות"),
        ("נקניקייה בלחמנייה", "חרדל", "עיקריות"),
        ("הוט דוג", "כרוב כבוש", "עיקריות"),
        ("חלה עם חזה עוף", "", "עיקריות"),
        ("שניצל בבאגט", "", "עיקריות"),
        ("עוף ואבוקדו", "חסה, איולי", "כריכים"),
        ("השף ממליץ", "באגט, חזה עוף, חסה", "עיקריות"),
        ("השף ממליץ", "חזה עוף בטורטייה וחסה", "עיקריות"),
        ("עראיס", "פיתה במילוי טלה", "עיקריות"),
        ("Chicken sandwich", "", "Mains"),
        ("Turkey baguette", "", "Mains"),
        ("Bagel with egg and turkey", "", "Breakfast"),
        ("Chicken burrito", "", "Mexican"),
        ("Chicken wrap", "", "Mains"),
        ("Chicken in a tortilla", "", "Mains"),
        ("Chicken tacos", "", "Mains"),
        ("Chicken bruschetta", "", "Starters"),
        ("Avocado toast with turkey", "", "Breakfast"),
        ("Hot dog", "mustard", "Mains"),
        ("Laffa roll", "chicken and avocado", "Mains"),
        ("Chicken quesadilla", "", "Mexican"),
    ],
)
def test_the_bread_is_the_dish(name: str, description: str, category: str) -> None:
    fixed = _read(MenuLine(name, description, category), _filled())
    assert _letters(fixed) == "NNNNN"
    assert fixed["bread"] == "is_the_dish"
    assert fixed["carb_facts"] == ["in_bread"]
    assert fixed["carb_load"] == "high"
    dish = parse(fixed)
    for profile in BREAD_FIVE:
        assert only_the_bread(dish, verdict(dish, profile)), profile
    # Nothing else moves: a diner without dairy may still eat it.
    assert verdict(dish, "dairy_free").verdict is Verdict.SUITABLE
    assert not only_the_bread(dish, verdict(dish, "vegan"))


@pytest.mark.parametrize(
    ("name", "description"),
    [
        ("אינג'ירה רול עוף", ""),
        ("רול אינג'ירה", "עוף ואורז"),
        ("ראפ עוף", "עטוף באינג'ירה מטף"),
        ("Injera roll with chicken", ""),
        ("Injera roll", "chicken, wheat-free"),
        ("Injera roll", "chicken, no wheat"),
        ("Injera roll", "chicken, does not contain wheat"),
        ("רול אינג'ירה", "עוף, לא מכיל חיטה"),
    ],
)
@pytest.mark.parametrize("wrote", ["none", "possible", "removable", "core"])
def test_an_injera_roll_is_its_bread_and_its_gluten_is_a_question(
    name: str, description: str, wrote: str
) -> None:
    shown = "injera" if name.isascii() else "אינג'ירה"
    given = _filled(gluten=wrote)
    if wrote != "none":
        given["evidence"] = {"gluten": shown}
    fixed = _read(MenuLine(name, description), given)
    assert _letters(fixed) == "NNCNN"
    assert fixed["bread"] == "is_the_dish"
    assert fixed["evidence"]["gluten"].lower() == shown
    answer = verdict(parse(fixed), "gluten_free")
    assert answer.rule == "M2"
    assert not only_the_bread(parse(fixed), answer)
    assert _said(fixed, Profile.GLUTEN_FREE) == ["ask"]


@pytest.mark.parametrize(
    ("name", "description"),
    [
        ("אינג'ירה רול עוף", "מטף וקמח חיטה"),
        ("רול אינג'ירה", "אינג'ירה משעורה, עוף"),
        ("Injera roll", "teff and wheat, chicken"),
        ("Laffa roll", "chicken, injera on the side"),
        # What fills it is of wheat.
        ("רול אינג'ירה", "עוף ובורגול"),
        ("רול אינג'ירה", "עוף וקוסקוס"),
        ("רול אינג'ירה עם שניצל", ""),
        ("רול אינג'ירה", "סייטן"),
        ("Injera roll", "chicken, bulgur"),
        ("Injera wrap with schnitzel", ""),
        ("Injera roll", "breaded chicken"),
    ],
)
def test_an_injera_roll_that_names_wheat_is_refused(
    name: str, description: str
) -> None:
    line = MenuLine(name, description)
    assert _letters(_read(line, _filled())) == "NNNNN"
    # Also when the model shows the flour by the bread.
    shown = dict.fromkeys(WHEAT, "injera" if name.isascii() else "אינג'ירה")
    given = _filled(**dict.fromkeys(WHEAT, "core"), evidence=shown)
    assert _letters(_read(line, given)) == "NNNNN"


def test_what_else_has_flour_in_an_injera_roll_keeps_its_role() -> None:
    line = MenuLine("אינג'ירה רול עוף", "קריספי, קרוטונים")
    coated = _filled(
        gluten="core",
        evidence={"gluten": "קריספי"},
        carb_facts=["coated", "in_bread"],
        carb_load="moderate",
    )
    assert _letters(_read(line, coated))[2] == "N"
    croutons = _filled(evidence={"gluten": "קרוטונים"})
    fixed = _read(line, croutons)
    assert fixed["groups"]["gluten"] == "removable"
    assert fixed["also_possible"] == ["gluten"]


def test_an_injera_roll_sold_without_gluten_is_not_asked_about() -> None:
    given = _filled(gluten="none")
    fixed = _read(MenuLine("אינג'ירה רול עוף", "ללא גלוטן"), given)
    assert _letters(fixed) == "NNYNN"


def test_a_model_that_wrote_no_bread_at_all_is_corrected() -> None:
    plain = facts(meat="core", protein_level="high", carb_facts=["keto_core"])
    fixed = _read(MenuLine("כריך הודו", "חסה, חרדל"), plain)
    assert _letters(fixed) == "NNNNN"
    assert fixed["evidence"] == dict.fromkeys(WHEAT, "כריך")


def test_cheese_in_a_sandwich_can_still_be_left_out() -> None:
    given = _filled(dairy="removable", dairy_kind="other")
    fixed = _read(MenuLine("כריך הודו", "חסה וגבינת שמנת"), given)
    assert verdict(parse(fixed), "dairy_free").rule == "M1"


def test_a_schnitzel_sandwich_is_refused_for_more_than_its_bread() -> None:
    given = _filled(
        **dict.fromkeys(WHEAT, "core"),
        egg="core",
        carb_facts=["keto_core", "coated", "in_bread"],
        carb_load="moderate",
    )
    fixed = _read(MenuLine("כריך שניצל"), given)
    dish = parse(fixed)
    assert _letters(fixed) == "NNNNN"
    # Its coating has flour on a plate too, and low carb accepts a coating.
    assert [p for p in BREAD_FIVE if only_the_bread(dish, verdict(dish, p))] == [
        "low_carb"
    ]


@pytest.mark.parametrize(
    ("description", "options", "letters"),
    [
        ("בלחם מלא", (), "NNNNY"),
        ("on whole wheat bread", (), "NNNNY"),
        ("אפשר בלחם מלא", (), "NNNNC"),
        ("", ("לחם לבן", "לחם מלא"), "NNNNC"),
        ("ניתן בלחם ללא גלוטן", (), "NNCNN"),
        ("", ("Regular", "Gluten-free bread"), "NNCNN"),
        ("בלחם לבן", (), "NNNNN"),
    ],
)
def test_the_kind_of_bread_the_menu_names_counts(
    description: str, options: tuple[str, ...], letters: str
) -> None:
    line = MenuLine("כריך חזה עוף", description, "עיקריות", options)
    assert _letters(_read(line, _filled("כריך"))) == letters


def test_an_offer_of_gluten_free_bread_says_that_the_usual_one_has_it() -> None:
    line = MenuLine("כריך חזה עוף", "ניתן לקבל בלחם ללא גלוטן")
    forgot = _filled(gluten="none")
    assert _read(line, forgot)["groups"]["gluten"] == "removable"
    only = MenuLine("כריך חזה עוף", "בלחם ללא גלוטן")
    assert _read(only, forgot)["groups"]["gluten"] == "none"


def test_a_corn_taco_has_gluten_by_its_own_flour() -> None:
    corn = _filled(gluten="none", refined_grain="none")
    fixed = _read(MenuLine("טאקו עוף", "טורטיית תירס, סלסה"), corn)
    assert _letters(fixed) == "NNYNY"
    # A model that is not sure of the flour asks, and still does.
    asked = _filled(gluten="possible", refined_grain="none")
    line = MenuLine("Chicken taco", "corn tortilla, salsa")
    assert _letters(_read(line, asked)) == "NNCNY"


# --- 4: a burger ------------------------------------------------------------------


@pytest.mark.parametrize(
    ("name", "description", "category"),
    [
        ("המבורגר הבית", "חסה ועגבנייה", "עיקריות"),
        ("צ'יזבורגר", "", "עיקריות"),
        ("המבורגר בבריוש", "", "עיקריות"),
        ("קלאסי", "200 גרם בקר, חסה", "המבורגרים"),
        ("קלאסי", "לחמניית המבורגר, בקר, חסה", "עיקריות"),
        ("House burger", "lettuce", "Mains"),
        ("Beef sliders", "", "Starters"),
        ("Classic", "beef, lettuce", "Burgers"),
    ],
)
def test_a_burgers_bun_comes_off(name: str, description: str, category: str) -> None:
    built_in = _filled(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["in_bread"], carb_load="high"
    )
    line = MenuLine(name, description, category)
    for given in (_filled(), built_in):
        fixed = _read(line, given)
        assert _letters(fixed) == "CCCCC"
        assert "bread" not in fixed
        assert "keto_core" in fixed["carb_facts"]
        assert fixed["carb_load"] == "trace"


def test_a_breaded_burger_keeps_the_flour_of_its_coating() -> None:
    given = _filled(
        "לחמנייה, ציפוי",
        **dict.fromkeys(WHEAT, "core"),
        carb_facts=["keto_core", "coated", "in_bread"],
        carb_load="moderate",
    )
    line = MenuLine("המבורגר עוף קריספי")
    assert _letters(_read(line, given)) == "NCNNN"


def test_a_burger_is_in_a_bun_that_the_menu_does_not_write() -> None:
    bare = facts(meat="core", protein_level="high", carb_facts=["keto_core"])
    assert _letters(_read(MenuLine("המבורגר הבית", "חסה"), bare)) == "CCCCC"
    for description in ("ללא לחמנייה", "מוגש בצלחת", "without a bun"):
        assert _read(MenuLine("המבורגר הבית", description), bare) == bare


def test_a_burger_in_a_tortilla_is_a_wrap() -> None:
    fixed = _read(MenuLine("המבורגר בטורטייה"), _filled())
    assert fixed["bread"] == "is_the_dish"


# --- 5: ask for a plate -----------------------------------------------------------


@pytest.mark.parametrize(
    ("name", "description", "category"),
    [
        ("שווארמה בפיתה", "", "עיקריות"),
        ("שוארמה בלאפה", "", "עיקריות"),
        ("פיתה פלאפל", "", "עיקריות"),
        ("סביח בפיתה", "", "עיקריות"),
        ("קבב בלאפה", "טחינה", "עיקריות"),
        ("שיפוד פרגית", "בפיתה עם טחינה", "על האש"),
        ("לאפה שווארמה", "", "כריכים"),
        ("פיתה חזה עוף", "", "עיקריות"),
        ("Shawarma in a pita", "", "Mains"),
        ("Falafel in laffa", "", "Mains"),
        ("Kebab pita", "", "Mains"),
        ("Chicken skewers", "in a pita with tahini", "Grill"),
    ],
)
def test_a_filling_in_a_pita_is_asked_for_on_a_plate(
    name: str, description: str, category: str
) -> None:
    line = MenuLine(name, description, category)
    built_in = _filled(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["in_bread"], carb_load="high"
    )
    for given in (_filled("פיתה"), built_in):
        fixed = _read(line, given)
        assert _letters(fixed) == "CCCCC"
        assert fixed["bread"] == "ask_for_plate"
        for profile in (Profile.GLUTEN_FREE, Profile.LOW_CARB):
            assert _said(fixed, profile) == ["ask_for_plate"]


def test_a_schnitzel_in_a_pita_keeps_its_coating() -> None:
    given = _filled(
        "פיתה, שניצל",
        **dict.fromkeys(WHEAT, "core"),
        egg="core",
        carb_facts=["keto_core", "coated", "in_bread"],
        carb_load="moderate",
    )
    fixed = _read(MenuLine("שניצל בפיתה"), given)
    assert _letters(fixed) == "NCNNN"
    assert fixed["bread"] == "ask_for_plate"


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("שווארמה בפיתה / צלחת"),
        MenuLine("שווארמה בפיתה", "אפשר גם בצלחת"),
        MenuLine("שווארמה", "", "עיקריות", ("בפיתה", "בלאפה", "בצלחת")),
        MenuLine("Shawarma in a pita", "or on a plate"),
        MenuLine("Shawarma", "", "Mains", ("Pita", "Plate")),
        MenuLine("כריך הודו", "ניתן להזמין ללא הלחם"),
        MenuLine("המבורגר", "", "עיקריות", ("לחמנייה", "ללא לחמנייה")),
    ],
)
def test_a_plate_the_menu_offers_is_a_choice(line: MenuLine) -> None:
    fixed = _read(line, _filled("פיתה"))
    assert _letters(fixed) == "CCCCC"
    assert "bread" not in fixed
    assert set(WHEAT) <= set(fixed["option_exists"])
    assert _said(fixed, Profile.GLUTEN_FREE) == ["choose"]


@pytest.mark.parametrize(
    "options", [("באגט", "לאפה", "פיתה"), ("Baguette", "Laffa", "Pita")]
)
def test_bread_to_choose_follows_what_the_menu_offers(options: tuple[str, ...]) -> None:
    name = "Shawarma" if options[0].isascii() else "שווארמה"
    ask = _read(MenuLine(name, "", "", options), _filled())
    assert ask["bread"] == "ask_for_plate"
    plate = _read(MenuLine(name, "", "", (*options, "בצלחת")), _filled())
    assert "bread" not in plate
    assert plate["option_exists"] == list(WHEAT)
    loaves = _read(MenuLine(name, "", "", options[:1]), _filled())
    assert loaves["bread"] == "is_the_dish"


# --- 6 and 7: on bread, and beside it ---------------------------------------------


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("סלמון על ברוסקטה"),
        MenuLine("חזה עוף על פרוסת לחם מחמצת"),
        MenuLine("סלמון ואבוקדו", "על מצע בריוש"),
        MenuLine("ביצים ורוטב", "לחם מחמצת, ביצים עלומות, חמאה"),
        MenuLine("Salmon on sourdough bread"),
        MenuLine("Salmon and avocado", "served on toast"),
    ],
)
def test_bread_that_is_only_the_base_comes_off(line: MenuLine) -> None:
    built_in = _filled(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["in_bread"], carb_load="high"
    )
    fixed = _read(line, built_in)
    assert _letters(fixed) == "CCCCC"
    assert "bread" not in fixed


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("סלט הבית", "מוגש עם באגט"),
        MenuLine("חזה עוף עם פיתה"),
        MenuLine("סטייק וטורטייה בצד"),
        MenuLine("Steak with a baguette"),
        MenuLine("Omelette", "served with toast"),
    ],
)
def test_bread_beside_the_dish_is_left_as_it_was(line: MenuLine) -> None:
    given = _filled(carb_facts=["keto_core", "fixed_carb_side"])
    assert _read(line, given) == given


# --- What is no bread, or not this rule's -----------------------------------------


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("סלט טאקו"),
        MenuLine("מרק טורטייה"),
        MenuLine("טורטייה ספרדית", "ביצים ותפוחי אדמה"),
        MenuLine("סלט עוף", "עם רצועות טורטייה"),
        MenuLine("פרנץ' טוסט"),
        MenuLine("ראפ חסה עוף"),
        MenuLine("טאקו חסה"),
        MenuLine("סושי סנדוויץ' סלמון"),
        MenuLine("כריך קטו עוף"),
        MenuLine("כריך עוף", "", "מנות קטו"),
        MenuLine("סביח בצלחת", "", "כריכים"),
        MenuLine("סלט עוף", "", "סלטים וכריכים"),
        MenuLine("French toast"),
        MenuLine("Taco salad"),
        MenuLine("Tortilla soup"),
        MenuLine("Tortilla española"),
        MenuLine("Lettuce wrap with chicken"),
        MenuLine("Ice cream sandwich"),
        MenuLine("Chicken without bread"),
    ],
)
def test_what_only_sounds_like_bread_is_not_read(line: MenuLine) -> None:
    given = facts(meat="core", protein_level="high", carb_facts=["keto_core"])
    assert _read(line, given) == given


def test_a_heading_alone_puts_no_bread_in_a_dish() -> None:
    plate = facts(meat="core", protein_level="high", carb_facts=["keto_core"])
    line = MenuLine("חזה עוף", "עם ירקות", "כריכים")
    assert _read(line, plate) == plate


@pytest.mark.parametrize("name", ["פיתה זעתר", "לאפה מהטאבון", "Za'atar pita"])
def test_a_pita_that_is_the_dish_itself_is_left_as_it_was(name: str) -> None:
    given = facts(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["carb_body"], carb_load="high"
    )
    assert _read(MenuLine(name), given) == given


def test_what_is_not_a_dish_is_left_as_it_was() -> None:
    dip = facts(item_type="dip")
    assert _read(MenuLine("ממרח לכריך"), dip) == dip


def test_bread_that_is_no_dish_of_its_own_is_mended_when_the_facts_disagree() -> None:
    # The grain can be left and the record still says that the bread is built in.
    given = _filled(carb_facts=["in_bread"], carb_load="high")
    fixed = _read(MenuLine("עוף של סבתא"), given)
    assert "keto_core" in fixed["carb_facts"]
    assert _letters(fixed) == "CCCCC"
    built_in = _filled(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["in_bread"], carb_load="high"
    )
    fixed = _read(MenuLine("עוף של סבתא"), built_in)
    assert fixed == {**built_in, "bread": "is_the_dish"}


# --- A bread for a name and nothing about its filling ------------------------------


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("טורטייה"),
        MenuLine("כריך", "מוגש עם סלט ירוק"),
        MenuLine("Sandwich", "served with salad"),
    ],
)
def test_an_unnamed_filling_is_a_question_for_every_other_diet(line: MenuLine) -> None:
    given = facts(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["carb_body"], carb_load="high"
    )
    fixed = _read(line, given)
    assert _letters(fixed) == "NNNNN"
    dish = parse(fixed)
    for profile in ("vegan", "dairy_free", "no_shellfish", "vegetarian"):
        assert verdict(dish, profile).rule == "M3"


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("טורטייה", "ירקות צלויים"),
        MenuLine("כריך", "", "", ("טונה", "ביצה")),
        MenuLine("טורטייה ירקות"),
    ],
)
def test_a_filling_that_is_named_is_no_question(line: MenuLine) -> None:
    given = facts(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["carb_body"], carb_load="high"
    )
    assert "missing_info" not in _read(line, given)["carb_facts"]


# --- Through the whole server ------------------------------------------------------


def test_the_server_reads_the_bread_before_the_table() -> None:
    falafel = facts(
        **dict.fromkeys(WHEAT, "removable"),
        legumes="core",
        carb_facts=["carb_body", "in_bread"],
        carb_load="moderate",
        protein_level="medium",
        evidence=dict.fromkeys(WHEAT, "פיתה"),
    )
    fixed = as_kept(falafel, MenuLine("פלאפל בפיתה"))
    assert fixed["bread"] == "ask_for_plate"
    assert fixed["also_possible"] == list(WHEAT), "the flour in the mix is asked too"
    assert _said(fixed, Profile.GLUTEN_FREE) == ["ask_for_plate", "ask"]


# --- What is not about the bread (the D80 review) --------------------------------


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("כריך ביצים", "חסה"),
        MenuLine("סנדוויץ' כרובית", "טחינה"),
        MenuLine("טאקו ביצים", "סלסה"),
        MenuLine("כריך כרוב כבוש", "חרדל"),
        MenuLine("Egg wrap", "chives"),
    ],
)
def test_a_filling_is_not_the_bread(line: MenuLine) -> None:
    given = _filled(egg="core", meat="none")
    fixed = _read(line, given)
    assert fixed["groups"]["grains"] == fixed["groups"]["gluten"] == "core"


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("לחם כרובית", "ביצה"),
        MenuLine("טאקו בעלי כרוב", "עוף"),
        MenuLine("כריך של כרובית", "עוף"),
        MenuLine("ראפ חסה", "עוף"),
        MenuLine("Cauliflower bun", "beef"),
        MenuLine("Lettuce wrap", "chicken"),
    ],
)
def test_a_bread_made_of_a_vegetable_is_not_read(line: MenuLine) -> None:
    fixed = _read(line, _filled())
    assert fixed["groups"]["gluten"] == "removable"


@pytest.mark.parametrize(
    ("description", "gluten"),
    [
        ("אין לחם ללא גלוטן", "core"),
        ("אין אפשרות ללחם ללא גלוטן", "core"),
        ("לא ניתן ללא גלוטן", "core"),
        ("Gluten free bread not available", "core"),
        ("איולי ללא גלוטן", "core"),
        ("House chips (gluten free)", "core"),
        ("בלחם ללא גלוטן", "removable"),
        ("אפשר ללא גלוטן", "removable"),
        ("gluten free sourdough bread", "removable"),
    ],
)
def test_only_a_bread_without_gluten_is_a_way_round_it(
    description: str, gluten: str
) -> None:
    fixed = _read(MenuLine("כריך עוף", description), _filled())
    assert fixed["groups"]["gluten"] == gluten


@pytest.mark.parametrize(
    ("description", "refined"),
    [
        ("בלחם מלא", "none"),
        ("בלחם מלא, 30% חלבון", "none"),
        ("100% whole wheat bread", "none"),
        ("בלחם מלא או לבן", "removable"),
        ("בלחם מלא / לבן", "removable"),
        ("whole wheat or white bread", "removable"),
        ("בלחם חצי מלא", "core"),
        ("לחם מלא 70%", "core"),
    ],
)
def test_whole_bread_that_is_one_of_two_is_an_offer(
    description: str, refined: str
) -> None:
    fixed = _read(MenuLine("כריך עוף", description), _filled())
    assert fixed["groups"]["refined_grain"] == refined


def test_corn_beside_the_bread_is_no_corn_tortilla() -> None:
    forgot = _filled(gluten="none", refined_grain="none")
    for line in (
        MenuLine("טאקו עוף", "סלסת תירס"),
        MenuLine("בוריטו עוף", "אורז, תירס"),
        MenuLine("Chicken taco", "corn salsa"),
    ):
        fixed = _read(line, forgot)
        assert fixed["groups"]["gluten"] == fixed["groups"]["refined_grain"] == "core"
    for line in (
        MenuLine("טאקו עוף", "טורטייה רכה מתירס"),
        MenuLine("טאקו עוף", "", "", ("תירס",)),
        MenuLine("Chicken taco", "blue corn tortillas"),
    ):
        assert _read(line, forgot)["groups"]["gluten"] == "none"


# --- Soup, and bread that is only beside (2026-12-24) --------------------------------


@pytest.mark.parametrize(
    "name", ["סופה דה טורטייה", "Sopa de tortilla", "מרק של טורטייה", "Tortilla soup"]
)
def test_the_bread_of_a_soup_makes_it_no_sandwich(name: str) -> None:
    given = facts(
        grains="removable",
        meat="core",
        protein_level="medium",
        carb_facts=["keto_core", "carb_base_or_topping"],
    )
    fixed = _read(MenuLine(name, "ציר עגבניות, עוף, רצועות תירס"), given)
    assert fixed["groups"] == given["groups"]
    assert "bread" not in fixed


@pytest.mark.parametrize(
    "name", ["מרק / כריך", "מרק עדשים בטורטייה", "Soup, half sandwich", "Soup / wrap"]
)
def test_a_soup_beside_a_sandwich_or_in_a_bread_is_read_as_before(name: str) -> None:
    fixed = _read(MenuLine(name), facts(meat="core", carb_facts=["keto_core"]))
    assert fixed["groups"]["grains"] == "core"


@pytest.mark.parametrize(
    "line",
    [
        MenuLine("מטיאס", "בצל סגול, חמאה ולחם קלוי"),
        MenuLine("צלי הודו", "חרדל עם טוסט"),
        MenuLine("Smoked mackerel", "pickled onion, butter and toast"),
    ],
)
def test_bread_in_the_list_of_what_comes_with_it_comes_off(line: MenuLine) -> None:
    given = _filled(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["in_bread"], carb_load="high"
    )
    assert _letters(_read(line, given)) == "CCCCC"


@pytest.mark.parametrize(
    "line",
    [
        # Something else has flour, or the bread is the dish.
        MenuLine("צלי הודו", "פתיתים, חמאה ולחם קלוי"),
        MenuLine("צלי הודו", "חמאה ולחם", "כריכים"),
        MenuLine("Roast turkey", "on toast"),
    ],
)
def test_bread_that_is_more_than_beside_stays(line: MenuLine) -> None:
    given = _filled(
        **dict.fromkeys(WHEAT, "core"), carb_facts=["in_bread"], carb_load="high"
    )
    assert _read(line, given)["groups"]["grains"] in ("core", "removable")
    if line.name.isascii():
        return
    assert _letters(_read(line, given))[2] == "N"


@pytest.mark.parametrize(
    "category",
    ["בפיתה / בלאפה / בבאגט", "בבאגט או בפיתה", "In a baguette or in a pita"],
)
def test_a_heading_that_offers_a_pita_too_asks_for_the_plate(category: str) -> None:
    """The diner picks the bread, and a pita can stay away. The baguette in the
    same heading does not make the dish a sandwich."""
    fixed = _read(MenuLine("Grandpa's chicken", "", category), _filled())
    assert _letters(fixed) == "CCCCC"
    assert "ask_for_plate" in _said(fixed, Profile.GLUTEN_FREE)


def test_a_heading_of_baguettes_alone_is_still_a_sandwich() -> None:
    fixed = _read(MenuLine("Grandpa's chicken", "", "בבאגט"), _filled())
    assert _letters(fixed) == "NNNNN"
