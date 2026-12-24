"""The table of what a dish usually hides (D77). Every dish is invented."""

import copy
from random import Random
from typing import Any

import pytest

from app.facts.dish_table import INFERENCE, ROWS, rows_for, with_usual
from app.facts.names import (
    ROLE_STRENGTH,
    SEVERITY,
    SUBSETS,
    Group,
    Profile,
    Role,
    Verdict,
)
from app.facts.profiles import verdict
from app.facts.record import parse
from app.facts.repair import answer_errors
from app.model.decision import FLAGS
from tests.fact_bakeoff_support import facts
from tests.test_diet_profiles_table import TABLE
from tests.test_diet_rules_fixture import _random_record

WHEAT = ("gluten", "grains", "refined_grain")
SEA = ("fish_seafood", "shellfish")


def _ids(name: str, description: str = "", category: str = "") -> set[str]:
    return {row.id for row, _ in rows_for(name, description, category)}


def _groups(record: dict[str, Any], **dish: str) -> dict[str, str]:
    fixed = with_usual(record, **dish)
    assert answer_errors(fixed) == []
    return {g: r for g, r in fixed["groups"].items() if r != "none"}


# --- The table itself -----------------------------------------------------------


def test_the_table_is_well_formed() -> None:
    assert 40 <= len(ROWS) <= 90
    assert len({row.id for row in ROWS}) == len(ROWS)
    for row in ROWS:
        assert row.reason.endswith("."), row.id
        assert "\n" not in row.reason
        assert row.source == INFERENCE or row.source.startswith("https://"), row.id
        assert set(row.flags) <= set(FLAGS)
        raised = dict(row.raises)
        assert len(raised) == len(row.raises) > 0
        assert set(raised.values()) <= {Role.POSSIBLE, Role.CORE}, row.id
        for narrow, wide in SUBSETS:
            if narrow in raised and wide in raised:
                assert ROLE_STRENGTH[raised[narrow]] <= ROLE_STRENGTH[raised[wide]], (
                    row.id
                )


def test_only_a_few_rows_say_core() -> None:
    assert {row.id for row in ROWS if Role.CORE in dict(row.raises).values()} == {
        "egg roll and wheat dumplings",
        "spring roll",
        "stuffed vine leaves",
        "makhani",
        "nachos",
        "cakes, tarts and pies",
        "the white flour of a cake",
        "French toast",
        "falafel is legumes",
        "onion rings",
        "papaya salad",
        "milk chocolate, spreads and mascarpone",
        # The rulings of 2026-12-24 (D89).
        "pancakes, waffles and crepes",
        "crème brûlée",
        "caprese and Margherita",
        "siniya",
        "gnocchi, tiramisu and pani puri",
        "firfir",
        "the cream of a panna cotta",
    }


# --- What it adds ---------------------------------------------------------------


def test_a_moussaka_asks_about_its_white_sauce() -> None:
    given = facts(meat="core", protein_level="high", carb_facts=["keto_core"])
    before = copy.deepcopy(given)
    fixed = with_usual(given, name="מוסקה של סבתא", description="בשר טחון וחצילים")
    assert given == before, "the record that was given is left as it is"
    assert fixed["groups"] == {
        **given["groups"],
        **dict.fromkeys(("dairy", "egg", *WHEAT), "possible"),
    }
    assert fixed["dairy_kind"] == "other"
    assert fixed["carb_flags"] == ["check_sugar_or_starch"]
    assert fixed["evidence"]["dairy"] == "מוסקה"
    dish = parse(fixed)
    for profile in ("dairy_free", "gluten_free", "keto", "vegan"):
        assert verdict(parse(given), profile).verdict is not Verdict.MODIFIABLE
    for profile in ("dairy_free", "gluten_free", "keto"):
        assert verdict(dish, profile).verdict is Verdict.MODIFIABLE


def test_a_stronger_role_and_its_words_stay() -> None:
    given = facts(
        dairy="core",
        dairy_kind="butter",
        meat="removable",
        evidence={"dairy": "חמאה"},
    )
    fixed = with_usual(given, name="ריזוטו פטריות")
    # Parmesan and the stock are a second question; the butter and the meat
    # that are written keep their roles and their words.
    assert fixed == {
        **given,
        "also_possible": ["dairy", "meat"],
        "also_dairy_kind": "low_lactose",
    }


def test_a_guess_about_the_same_role_takes_the_heavier_dairy() -> None:
    given = facts(dairy="possible", dairy_kind="butter")
    assert with_usual(given, name="מוסקה")["dairy_kind"] == "other"
    heavy = facts(dairy="possible", dairy_kind="other")
    assert with_usual(heavy, name="ריזוטו")["dairy_kind"] == "other"


def test_core_is_used_where_the_dish_cannot_be_without_it() -> None:
    rice = facts(carb_facts=["carb_body"], carb_load="high")
    assert _groups(rice, name="עלי גפן ממולאים") == {
        "grains": "core",
        "refined_grain": "core",
    }
    assert _groups(rice, name="גיוזה ירקות") == dict.fromkeys(WHEAT, "core")
    assert _groups(facts(), name="דאל מקאני") == {"dairy": "core"}


def test_a_core_that_would_break_the_record_becomes_a_question() -> None:
    # No carb fact says where the rice is, so "core" would be refused.
    given = facts(carb_facts=["keto_core"])
    assert _groups(given, name="עלי גפן ביתיים") == {
        "grains": "possible",
        "refined_grain": "possible",
    }


def test_a_record_that_is_refused_is_returned_as_it_came() -> None:
    given = facts(honey="core")
    assert answer_errors(given) != []
    assert with_usual(given, name="מוסקה") == given


def test_what_is_not_a_dish_gets_nothing() -> None:
    given = facts(item_type="not_a_dish", protein_level="unknown", carb_load="unknown")
    assert with_usual(given, name="מוסקה") == given


def test_a_row_is_about_its_own_item_types() -> None:
    drink = facts(item_type="drink")
    assert with_usual(drink, name="קובה ליברה") == drink
    assert _groups(drink, name="אייס קפה") == {
        "added_sugar": "possible",
        "dairy": "possible",
    }


def test_an_option_the_menu_offers_is_left_alone() -> None:
    given = facts(
        dairy="removable",
        dairy_kind="other",
        option_exists=["dairy"],
        carb_facts=["keto_core"],
    )
    fixed = with_usual(given, name="דאל מקאני")
    assert fixed["groups"]["dairy"] == "removable"
    assert fixed["option_exists"] == ["dairy"]


@pytest.mark.parametrize(
    ("dish", "asked"),
    [
        ({"name": "עוגת גבינה"}, WHEAT),
        ({"name": "Almond cake"}, WHEAT),
        ({"name": "חצ'פורי"}, ("dairy",)),
        ({"name": "רביולי בטטה"}, ("dairy",)),
        ({"name": "צ'וריסו בגריל"}, WHEAT),
        ({"name": "Merguez"}, WHEAT),
        ({"name": "אגרול ירקות"}, ("egg",)),
    ],
)
def test_more_dishes_that_hide_something(
    dish: dict[str, str], asked: tuple[str, ...]
) -> None:
    fixed = with_usual(facts(), **dish)
    for group in asked:
        assert fixed["groups"][group] == "possible", group


@pytest.mark.parametrize(
    "name",
    ["פאי רועים", "עוגת אורז", "עוגת שוקולד ללא קמח", "Flourless cake", "Rice cakes"],
)
def test_a_cake_with_no_flour_is_not_asked_about_it(name: str) -> None:
    assert with_usual(facts(), name=name)["groups"]["gluten"] == "none"


# --- Cakes, tarts and pies (the owner, 2026-12-23) --------------------------------


def _baked(**changes: Any) -> dict[str, Any]:
    """A sweet as a model that asks about its flour writes it."""
    base: dict[str, Any] = {
        **dict.fromkeys(WHEAT, "possible"),
        "added_sugar": "core",
        "sugar_kind": "other",
        "carb_facts": ["carb_body"],
        "carb_load": "high",
    }
    return facts(**{**base, **changes})


def _flour(name: str, description: str = "", category: str = "") -> set[str]:
    """The roles of the three flour groups, for a model that saw none."""
    given = _baked(**dict.fromkeys(WHEAT, "none"))
    dish = {"name": name, "description": description, "category": category}
    fixed = with_usual(given, **dish)
    assert answer_errors(fixed) == []
    return {fixed["groups"][group] for group in WHEAT}


@pytest.mark.parametrize(
    "dish",
    [
        ("עוגת גזר",),
        ("עוגה חמה",),
        ("הבראוני שלנו", "עם קרם מסקרפונה"),
        ("עוגיות שוקולד צ'יפס",),
        ("עוגיית טחינה",),
        ("טארט לימון",),
        ("פאי פקאן",),
        ("פאי תפוחים ואגוזים",),
        ("אקלר פיסטוק",),
        ("פחזניות וניל",),
        ("קרואסון שקדים",),
        ("פנקייק מייפל",),
        ("וופל בלגי",),
        # What is in it, or beside it, does not make it another sweet.
        ("עוגת שוקולד ושקדים",),
        ("עוגת שוקולד עם פיסטוק",),
        ("עוגת שוקולד", "עם גלידת וניל"),
        ("עוגת שוקולד", "פצפוצי אורז ומוס וניל"),
        ("Chocolate cake",),
        ("Carrot cake", "cream cheese and walnuts"),
        ("Pecan pie",),
        ("Apple and pear pie",),
        ("Steak & ale pie",),
        ("Apple pie with ice cream",),
        ("Brownie & ice cream",),
        ("Fudge brownie",),
        ("Oatmeal cookies",),
        ("Lemon tart",),
        ("Chocolate éclair",),
        ("Sweet potato pie",),
    ],
)
def test_a_cake_has_flour_even_when_the_menu_does_not_write_it(
    dish: tuple[str, ...],
) -> None:
    assert _flour(*dish) == {"core"}
    name, *rest = dish
    asked = with_usual(_baked(), name=name, description="".join(rest))
    for profile in ("gluten_free", "paleo", "whole_food"):
        assert verdict(parse(asked), profile).verdict is Verdict.NOT_SUITABLE


@pytest.mark.parametrize(
    "dish",
    [
        ("עוגת גבינה",),
        ("עוגת גבינה אפויה",),
        ("צ'יזקייק פירורים",),
        ("סופלה שוקולד",),
        ("פונדנט שוקולד",),
        ("פאדג' שוקולד",),
        ("עוגת מוס שוקולד",),
        ("עוגת גלידה",),
        ("עוגת ביסקוויטים קרה",),
        ("גלידת עוגיות",),
        ("עוגת שקדים",),
        ("עוגת קוקוס",),
        ("עוגיות שקדים",),
        ("טארט לימון", "תחתית פיסטוק"),
        ("טארט שוקולד", "על בסיס אגוזים"),
        ("עוגת תפוזים מקמח שקדים",),
        ("עוגת שוקולד", "קמח אורז"),
        ("עוגת שוקולד קיטו",),
        ("בראוני", "", "קינוחים קטוגניים"),
        ("Cheesecake",),
        ("Chocolate soufflé",),
        ("Chocolate fondant",),
        ("Ice cream cake",),
        ("Cookie dough ice cream",),
        ("Almond cake",),
        ("Lemon tart", "almond crust"),
        ("Orange cake", "a base of ground almonds"),
        ("Keto brownie",),
        # An offer, and bread or ice cream beside it, is not the cake.
        ("עוגת שוקולד", "אפשר ללא גלוטן"),
        ("עוגת שוקולד", "עם גלידה ללא גלוטן"),
        ("עוגת שוקולד", "ללא קמח חיטה"),
        ("Chocolate cake", "gluten free option"),
    ],
)
def test_a_sweet_that_may_have_no_flour_is_asked_about(dish: tuple[str, ...]) -> None:
    assert _flour(*dish) == {"possible"}


@pytest.mark.parametrize(
    "dish",
    [
        ("עוגת שוקולד ללא קמח",),
        ("עוגת שוקולד", "ללא קמח"),
        ("עוגת תפוזים ללא גלוטן",),
        ("בראוני", "", "קינוחים ללא גלוטן"),
        ("Flourless cake",),
        ("Gluten-free brownie",),
        ("Chocolate cake", "flourless"),
        ("פאי רועים",),
        ("Shepherd's pie",),
        ("Cottage pie",),
        ("עוגת אורז",),
        ("Crispy rice cakes",),
        ("עוגת תפוחי אדמה",),
        ("Potato cakes",),
        # The cake is only in the heading, or is no cake of flour.
        ("סלט פירות", "", "עוגות"),
        ("סלט אצות", "עם עוגת אורז"),
        # Words that only look like one.
        ("Tart cherry salad",),
        ("Waffle fries",),
        ("סטייק טרטר",),
        ("פאייה",),
    ],
)
def test_what_is_no_cake_of_flour_is_left_alone(dish: tuple[str, ...]) -> None:
    assert _flour(*dish) == {"none"}


@pytest.mark.parametrize(
    "dish",
    [
        ("קפה ועוגה",),
        ("גלידה עם עוגיות",),
        ("גלידה עם פונדנט",),
        ("קינוח היום", "עוגת שוקולד"),
        ("סורבה מנגו", "על שברי בראוני"),
        ("Coffee and cake",),
        ("Coffee & apple pie",),
        ("Ice cream with a brownie",),
        ("Ice cream and cheesecake",),
        ("Mango sorbet", "cookie crumble"),
    ],
)
def test_a_cake_beside_another_dish_is_asked_about(dish: tuple[str, ...]) -> None:
    assert _flour(*dish) == {"possible"}


@pytest.mark.parametrize(
    "name",
    ["Cookie milk shake", "Cookie milkshake", "Cookie milk-shake", "מילקשייק עוגיות"],
)
def test_a_cake_that_flavours_a_shake_is_asked_about(name: str) -> None:
    assert _flour(name) == {"possible"}


@pytest.mark.parametrize(
    "dish",
    [("עוגת גזר מקמח מלא",), ("Carrot cake", "whole wheat"), ("עוגת כוסמין",)]
    + [("Wholegrain carrot cake",), ("Whole-meal muffin",), ("Whole grain pie",)],
)
def test_flour_that_is_not_white_is_still_gluten(dish: tuple[str, ...]) -> None:
    given = _baked(**dict.fromkeys(WHEAT, "none"))
    fixed = with_usual(given, name=dish[0], description="".join(dish[1:]))
    assert [fixed["groups"][group] for group in WHEAT] == ["core", "core", "possible"]


@pytest.mark.parametrize(
    "name", ["Crab cakes", "Fishcakes", "Salmon & dill cakes", "עוגת בשר"]
)
def test_a_cake_of_fish_or_meat_is_a_patty(name: str) -> None:
    assert "patties and dumplings in broth" in _ids(name)
    assert not {i for i in _ids(name) if "cake" in i}
    assert _groups(facts(), name=name)["gluten"] == "possible"


def test_a_cake_whose_starch_no_fact_places_still_has_gluten() -> None:
    # A grain that is "core" in no known place would be refused.
    assert _groups(facts(), name="עוגת גזר") == {
        "gluten": "core",
        "grains": "possible",
        "refined_grain": "possible",
    }


def test_a_cake_that_the_menu_also_makes_without_gluten_keeps_its_offer() -> None:
    given = _baked(gluten="removable", option_exists=["gluten"])
    dish = {"name": "עוגת שוקולד", "description": "ניתן ללא גלוטן"}
    assert with_usual(given, **dish)["groups"]["gluten"] == "removable"


def test_milk_chocolate_is_dairy_and_a_topping_stays_one() -> None:
    dish = {"name": "בננה", "description": "עם נוטלה"}
    assert with_usual(facts(), **dish)["groups"]["dairy"] == "core"
    topping = facts(dairy="removable", dairy_kind="other")
    assert with_usual(topping, **dish)["groups"]["dairy"] == "removable"
    vegan = {**dish, "category": "קינוחים טבעוניים"}
    assert with_usual(facts(), **vegan)["groups"]["dairy"] == "none"
    assert _groups(facts(), name="Nachos") == {"deep_fried": "core"}


@pytest.mark.parametrize(
    ("description", "asked"),
    [
        ("ירקות. אופציה טבעונית: טופו בטמפורה", False),
        ("ירקות. אופציה טבעונית טופו בטמפורה", False),
        ("ירקות. אפשר טבעוני עם טופו, טמפורה", False),
        ("tofu, vegan option: tempura", False),
        # What follows a comma is about the dish as it comes.
        ("אפשר טבעוני, ירקות בטמפורה", True),
        ("אופציה טבעונית. ירקות בטמפורה", True),
        ("vegan option, tempura vegetables", True),
        ("ירקות בטמפורה", True),
        ("ירקות בטמפורה, אפשר טבעוני", True),
        ("גבינה טבעונית בטמפורה", True),
        ("(אפשר טבעוני) ירקות בטמפורה", True),
        ("אופציה טבעונית | ירקות בטמפורה", True),
        ("ירקות. אפשרות טבעונית - ירקות בטמפורה", True),
        ("ניתן להזמין טבעוני עם אורז, ירקות בטמפורה", True),
        ("(vegan option) tempura vegetables", True),
    ],
)
def test_a_row_does_not_read_what_the_vegan_version_holds(
    description: str, asked: bool
) -> None:
    fixed = with_usual(facts(), name="קארי עוף", description=description)
    assert (fixed["groups"]["gluten"] == "possible") is asked


# --- Written here, hidden there (D78) -------------------------------------------


def _also(record: dict[str, Any], **dish: str) -> list[str]:
    fixed = with_usual(record, **dish)
    assert answer_errors(fixed) == []
    assert ("also_dairy_kind" in fixed) == ("dairy" in fixed.get("also_possible", []))
    return fixed.get("also_possible", [])


def _pita(**changes: Any) -> dict[str, Any]:
    return facts(
        **dict.fromkeys(WHEAT, "removable"),
        legumes="core",
        carb_facts=["carb_body", "in_bread"],
        carb_load="moderate",
        evidence=dict.fromkeys(WHEAT, "פיתה"),
        **changes,
    )


def test_a_falafel_in_a_pita_asks_about_the_mix_too() -> None:
    fixed = with_usual(_pita(), name="פלאפל בפיתה")
    assert {fixed["groups"][group] for group in WHEAT} == {"removable"}
    assert fixed["also_possible"] == list(WHEAT)
    assert fixed["evidence"]["gluten"] == "פיתה"


def test_an_offer_about_one_part_still_leaves_the_question() -> None:
    plate = _pita(option_exists=list(WHEAT))
    assert _also(plate, name="פלאפל בפיתה או בצלחת") == list(WHEAT)
    whole = {"name": "פלאפל בפיתה", "description": "ניתן ללא גלוטן"}
    assert "gluten" not in _also(plate, **whole)


def test_a_mark_and_a_dish_without_a_hiding_place_ask_nothing_more() -> None:
    marked = {"name": "פלאפל בפיתה", "description": "ללא גלוטן"}
    assert "gluten" not in _also(_pita(), **marked)
    assert _also(_pita(), name="ביצה בפיתה") == []


def test_the_food_the_row_is_about_is_not_asked_about_twice() -> None:
    croutons = facts(
        **dict.fromkeys(WHEAT, "removable"),
        dairy="removable",
        dairy_kind="low_lactose",
        evidence={**dict.fromkeys(WHEAT, "קרוטונים"), "dairy": "פרמזן"},
    )
    assert _also(croutons, name="סלט קיסר") == []
    sauce = facts(egg="removable", evidence={"egg": "איולי"}, carb_facts=["keto_core"])
    assert "egg" not in _also(sauce, name="סטייק", description="ברוטב איולי")


def test_a_lighter_dairy_can_lie_over_a_heavier_one() -> None:
    mozzarella = facts(
        **dict.fromkeys(WHEAT, "core"),
        dairy="core",
        dairy_kind="low_lactose",
        evidence={"dairy": "מוצרלה"},
        carb_facts=["carb_body"],
        carb_load="high",
    )
    fixed = with_usual(mozzarella, name="לזניה עם מוצרלה")
    assert fixed["dairy_kind"] == "low_lactose"
    assert "dairy" in fixed["also_possible"]
    assert fixed["also_dairy_kind"] == "other"
    answer = verdict(parse(fixed), "lactose_free")
    assert (answer.rule, answer.groups) == ("M2", (Group.DAIRY,))
    feta = {**mozzarella, "dairy_kind": "other"}
    assert "dairy" not in _also(feta, name="לזניה עם פטה")


def test_a_syrup_on_the_dish_does_not_hide_the_sugar_in_the_sauce() -> None:
    silan = facts(
        added_sugar="core", sugar_kind="syrup", carb_facts=["sweet_or_starch_cooked_in"]
    )
    assert _also(silan, name="עוף בטריאקי") == ["added_sugar"]
    sugar = facts(
        added_sugar="core", sugar_kind="other", carb_facts=["sweet_or_starch_cooked_in"]
    )
    assert _also(sugar, name="עוף בטריאקי") == []


# --- A potato (D78) -------------------------------------------------------------


@pytest.mark.parametrize(
    "dish",
    [
        {"name": "סטייק", "description": "מוגש עם תפוחי אדמה אפויים"},
        {"name": "דג לבן ופירה"},
        {"name": "המבורגר עם צ'יפס"},
        {"name": "המבורגר עם ציפס"},
        {"name": 'קציצות ותפו"א'},
        {"name": "פירה תפוחי אדמה"},
        {"name": "Fish and chips"},
        {"name": "Steak with mashed potatoes"},
        {"name": "צלחת ילדים", "description": "פירה בטטה או צ'יפס"},
    ],
)
def test_a_potato_that_is_named_is_noted(dish: dict[str, str]) -> None:
    fixed = with_usual(facts(), **dish)
    assert fixed["potato"] is True
    assert answer_errors(fixed) == []


@pytest.mark.parametrize(
    "dish",
    [
        {"name": "סטייק עם פירה כרובית"},
        {"name": "פירה בטטה"},
        {"name": "צ'יפס בטטה"},
        {"name": "Sweet potato fries"},
        {"name": "Cauliflower mash"},
        {"name": "עוגיות שוקולד צ'יפס", "description": "chocolate chips"},
        {"name": "סטייק ללא צ'יפס"},
        {"name": "Burger without fries"},
        {"name": "סלט תפוחים"},
    ],
)
def test_what_only_sounds_like_a_potato_is_none(dish: dict[str, str]) -> None:
    assert "potato" not in with_usual(facts(), **dish)


# --- A dish marked vegan that names honey or fish sauce (D78) -------------------


@pytest.mark.parametrize(
    ("dish", "group", "words"),
    [
        ({"name": "טופו בדבש", "description": "טבעוני"}, "honey", "דבש"),
        ({"name": "סלט טבעוני", "description": "ברוטב דבש וחרדל"}, "honey", "דבש"),
        (
            {"name": "סלט טבעוני", "description": "ללא גלוטן, ברוטב דבש"},
            "honey",
            "דבש",
        ),
        (
            {
                "name": "טופו מוקפץ",
                "description": "רוטב דגים, בצל",
                "category": "טבעוני",
            },
            "fish_seafood",
            "רוטב דגים",
        ),
        ({"name": "Tofu (vegan)", "description": "honey glaze"}, "honey", "honey"),
        (
            {"name": "כרוב טבעוני", "description": "ברוטב צדפות"},
            "shellfish",
            "רוטב צדפות",
        ),
        (
            {"name": "Cabbage (vegan)", "description": "oyster sauce"},
            "shellfish",
            "oyster sauce",
        ),
    ],
)
def test_a_vegan_dish_that_names_one_is_asked(
    dish: dict[str, str], group: str, words: str
) -> None:
    fixed = with_usual(facts(), **dish)
    assert fixed["groups"][group] == "possible"
    assert fixed["evidence"][group] == words
    assert verdict(parse(facts()), "vegan").verdict is Verdict.SUITABLE
    assert verdict(parse(fixed), "vegan").rule == "M2"


@pytest.mark.parametrize(
    "dish",
    [
        {"name": "סלט טבעוני", "description": "ללא דבש"},
        {"name": "סלט טבעוני", "description": "ללא חלב, ביצים ודבש"},
        {"name": "סלט טבעוני", "description": "ברוטב דבש תמרים"},
        {"name": "סלט טבעוני", "description": "תחליף דבש וחרדל"},
        {"name": "Vegan salad", "description": "no dairy, eggs or honey"},
        {"name": "Vegan salad", "description": "honey-free dressing"},
        {"name": "Vegan salad", "description": "vegan fish sauce"},
        {"name": "Vegan salad", "description": "mushroom oyster sauce"},
        {"name": "סלט טבעוני", "description": "רוטב צדפות טבעוני"},
        # With no mark the menu's own label is not in doubt: the model says
        # what the honey is.
        {"name": "סלט ברוטב דבש"},
    ],
)
def test_a_vegan_dish_without_one_is_not(dish: dict[str, str]) -> None:
    fixed = with_usual(facts(), **dish)
    assert {fixed["groups"][g] for g in ("honey", "fish_seafood")} == {"none"}


def test_a_stronger_role_is_not_lowered_by_the_question() -> None:
    given = facts(honey="core", added_sugar="core", sugar_kind="honey")
    fixed = with_usual(given, name="טופו בדבש", description="טבעוני")
    assert fixed["groups"]["honey"] == "core"


# --- The words ------------------------------------------------------------------


@pytest.mark.parametrize(
    ("name", "row"),
    [
        ("מוסקה", "moussaka"),
        ("המוסקה שלנו", "moussaka"),
        ("Moussaka", "moussaka"),
        ("סלט קיסר", "caesar"),
        ('סלט "קיסר"', "caesar"),
        ("קיש בצל", "quiche"),
        ("צ'יזקייק פירורים", "set desserts"),
        ("ציזקייק פירורים", "set desserts"),
        ("פאד-תאי טופו", "pad thai"),
        ("Pad Thai", "pad thai"),
        ("דג לבן ופירה", "creamy sides and sauces"),
        ("נתחי עוף בטריאקי", "teriyaki and hoisin"),
        ("מרק היום", "soup"),
        ("פילה בטמפורה", "breaded and battered"),
        ("קובה סלק", "kubbeh"),
        ("קבב טלה", "kebab and falafel"),
        ("קציצות פראסה", "patties and dumplings in broth"),
        ("שייק פירות ומילקשייק", "iced coffee, shakes and chai"),
    ],
)
def test_a_dish_is_found_with_particles_and_spellings(name: str, row: str) -> None:
    assert row in _ids(name)


@pytest.mark.parametrize(
    ("name", "row"),
    [
        ("מוסקט", "moussaka"),
        ("חומוס", "set desserts"),
        ("דאל מקאני", "crab sticks"),
        ("מוסקה", "set desserts"),
        ("סלט פירות", "creamy sides and sauces"),
        ("קישואים צלויים", "quiche"),
        ("קרפצ'יו בקר", "cakes, custards and ice cream"),
        ("קרפיון", "cakes, custards and ice cream"),
        ("דג קיסריה", "caesar"),
        ("פילה דניס", "burekas and Yemenite pastry"),
        ("ירקות מוקפצים", "wok noodles and fried rice"),
        ("פאדל", "Thai stir-fry"),
        ("padron peppers", "Thai stir-fry"),
        ("סטייק טרטר", "mayonnaise sauces"),
        ("עוגת גבינה אפויה", "set desserts"),
        ("דג עטוף בעלי גפן", "stuffed vine leaves"),
        ("גיוזה בדפי אורז", "egg roll and wheat dumplings"),
        ("טאבולה קינואה", "bulgur salads and mujaddara"),
        ("מרק מיסו", "soup"),
        ("עוף ללא רוטב הבית", "sweetened sauces"),
        ("המרקיד", "soup"),
    ],
)
def test_a_near_miss_is_not_found(name: str, row: str) -> None:
    assert row not in _ids(name)


def test_a_description_counts_only_where_the_row_says_so() -> None:
    assert "caesar" in _ids("סלט הבית", "חסה ברוטב קיסר")
    assert "moussaka" not in _ids("צלחת ים תיכונית", "מוגש ליד מוסקה")


# --- The restaurant's own mark --------------------------------------------------


@pytest.mark.parametrize(
    "dish",
    [
        {"name": "מוסקה טבעונית"},
        {"name": "מוסקה (טבעוני)"},
        {"name": "מוסקה - vegan"},
        {"name": "מוסקה", "description": "חצילים ועדשים. טבעוני."},
        {"name": "מוסקה", "description": "עדשים, מנה טבעונית"},
        {"name": "מוסקה", "category": "מנות טבעוניות"},
        {"name": "מוסקה טבעונית", "description": "ניתן להוסיף אורז"},
    ],
)
def test_a_vegan_mark_switches_off_animal_foods_only(dish: dict[str, str]) -> None:
    assert _groups(facts(), **dish) == dict.fromkeys(WHEAT, "possible")


@pytest.mark.parametrize(
    "dish",
    [
        {"name": "מוסקה", "description": "אופציה טבעונית"},
        {"name": "מוסקה (אופציה טבעונית)"},
        {"name": "מוסקה", "description": "ניתן להזמין, טבעוני"},
        {"name": "מוסקה", "description": "אפשר גם טבעוני"},
        {"name": "מוסקה", "description": "קיימת גרסה, טבעונית"},
        {"name": "מוסקה לא טבעונית"},
        {"name": "מוסקה", "description": "לא טבעוני"},
        {"name": "Moussaka, not vegan"},
        {"name": "Moussaka", "description": "vegan option available"},
        {"name": "מוסקה עם גבינה טבעונית"},
        {"name": "מוסקה ברוטב טבעוני"},
        {"name": "מוסקה", "description": "חצילים ברוטב טבעוני"},
        {"name": "מוסקה", "category": "צמחוני וטבעוני"},
        {"name": "מוסקה טבעונאית"},
    ],
)
def test_an_option_a_negation_or_one_part_is_not_a_mark(dish: dict[str, str]) -> None:
    found = _groups(facts(), **dish)
    assert found["dairy"] == found["egg"] == "possible"


@pytest.mark.parametrize(
    ("dish", "asked"),
    [
        ({"name": "מוסקה ללא גלוטן"}, False),
        ({"name": "מוסקה", "description": "gluten-free"}, False),
        ({"name": "מוסקה", "description": "ללא גלוטן וללא סוכר"}, False),
        ({"name": "מוסקה", "description": "ניתן ללא גלוטן"}, True),
        ({"name": "מוסקה", "description": "אפשרות ללא גלוטן"}, True),
        ({"name": "מוסקה בלחם ללא גלוטן"}, True),
    ],
)
def test_a_gluten_free_mark_switches_off_gluten(
    dish: dict[str, str], asked: bool
) -> None:
    found = _groups(facts(), **dish)
    assert ("gluten" in found) is asked
    assert found["dairy"] == "possible"


def test_the_other_marks() -> None:
    assert "meat" not in _groups(facts(), name="מרק כתום צמחוני")
    # Fish sauce is what a "vegetarian" pad thai hides.
    assert "fish_seafood" in _groups(facts(), name="פאד תאי צמחוני")
    assert _groups(facts(), name="פירה ללא חלב") == {}
    assert _groups(facts(), name="סושי", description="ללא סוכר") == {}


# --- It only ever adds caution ----------------------------------------------------

DISHES = [
    {"name": "מוסקה"},
    {"name": "עלי גפן ממולאים"},
    {"name": "אגרול וקציצות", "description": "ברוטב טריאקי, פונזו וקימצ'י"},
    {"name": "דאל מקאני עם נאן"},
    {"name": "מרק מיסו וראמן"},
    {"name": "פאד תאי מוקפץ", "description": "קאני בטמפורה"},
    {"name": "סלט קיסר ללא גלוטן", "description": "טבעוני"},
    {"name": "טירמיסו ומוס שוקולד"},
    {"name": "אייס קפה ומילקשייק"},
    {"name": "ריזוטו, פירה וקרבונרה"},
    {"name": "עוגת שוקולד"},
    {"name": "Cheesecake"},
    {"name": "קובה, מפרום וגפילטע פיש", "description": "רוטב הבית ודמי גלאס"},
]


def _severities(record: dict[str, Any]) -> list[int]:
    dish = parse(record)
    return [
        SEVERITY[verdict(dish, profile, delivery).verdict]
        for profile in Profile
        for delivery in (False, True)
    ]


def _check(given: dict[str, Any], dish: dict[str, str]) -> bool:
    fixed = with_usual(given, **dish)
    assert answer_errors(fixed) == [], (dish, given)
    for group in Group:
        before, now = given["groups"][group], fixed["groups"][group]
        assert ROLE_STRENGTH[now] >= ROLE_STRENGTH[before]
    assert set(given["carb_flags"]) <= set(fixed["carb_flags"])
    assert given.get("option_exists", []) == [
        g for g in fixed.get("option_exists", []) if g in given["option_exists"]
    ]
    assert given.get("evidence", {}).items() <= fixed.get("evidence", {}).items()
    for key in ("item_type", "protein_level", "carb_load", "carb_facts"):
        assert fixed[key] == given[key]
    assert all(
        now >= before
        for before, now in zip(_severities(given), _severities(fixed), strict=True)
    ), (dish, given)
    assert with_usual(fixed, **dish) == fixed
    return fixed != given


def test_no_profile_ever_answers_better() -> None:
    rng = Random(20261223)
    seen = changed = 0
    while seen < 400:
        given = _random_record(rng)
        if answer_errors(given):
            continue
        seen += 1
        for dish in DISHES:
            changed += _check(given, dish)
    assert changed > 2000


def test_every_row_alone_only_adds_caution_and_adds_something() -> None:
    plain = [facts(), facts(item_type="drink"), *(row.record() for row in TABLE)]
    for row in ROWS:
        # The row's first Hebrew spelling is a dish of its own.
        name = row.hebrew.split("|")[0]
        assert row.id in _ids(name), row.id
        assert any([_check(given, {"name": name}) for given in plain]), row.id


# --- The rows of the third check (2026-12-24) --------------------------------------


@pytest.mark.parametrize(
    ("dish", "added"),
    [
        (("פילה מוסר", "על ריזוטו כמהין"), {"dairy": "possible", "meat": "possible"}),
        (("ארנצ'יני תרד",), {"dairy": "possible", "meat": "possible"}),
        (("Spinach arancini",), {"dairy": "possible", "meat": "possible"}),
        (("פרנץ' טוסט",), {"dairy": "core", "egg": "core"}),
        (("French toast", "berries"), {"dairy": "core", "egg": "core"}),
        (("ביצים מקושקשות",), {}),  # Milk only when written (D89).
        (("נקניקיות",), {"gluten": "possible", "added_sugar": "possible"}),
        (("סלט אבוקדו", "עם שברי נאצ'וס"), {"deep_fried": "possible"}),
        (("Avocado salad", "crushed nachos"), {"deep_fried": "possible"}),
        (("סביח בצלחת",), {"egg": "possible"}),
        (("דלעת צלויה", "בקארי אדום"), dict.fromkeys(SEA, "possible")),
        (("Roast pumpkin", "red curry"), dict.fromkeys(SEA, "possible")),
        (("עוגיית אגוזים", "שוקולד"), {"dairy": "possible"}),
        (("Pear", "chocolate"), {"dairy": "possible"}),
    ],
)
def test_a_dish_asks_about_what_it_usually_hides(
    dish: tuple[str, ...], added: dict[str, str]
) -> None:
    fixed = _groups(facts(), **dict(zip(("name", "description"), dish, strict=False)))
    assert added.items() <= fixed.items()


@pytest.mark.parametrize(
    "dish",
    [
        # Milk in an omelette is not flagged (docs/DIET_PROFILES.md 4.1).
        ("חביתת עשבים",),
        ("Herb omelette",),
        ("Pear", "dark chocolate"),
        ("אגס", "שוקולד מריר"),
        ("סלט עגבניות", "טבעות בצל סגול"),
        ("סלט עגבניות עם טבעות בצל סגול",),
        ("Tomato salad with red onion rings",),
        # What only comes beside it is not what the dish is.
        ("סלט ירוק עם פלאפל",),
        ("Green salad with falafel",),
        ("פלאפל דג",),
    ],
)
def test_what_a_dish_does_not_hide_is_not_asked_about(dish: tuple[str, ...]) -> None:
    fixed = _groups(facts(), **dict(zip(("name", "description"), dish, strict=False)))
    assert {"dairy", "deep_fried", "legumes"}.isdisjoint(fixed)


@pytest.mark.parametrize("name", ["פלאפל בפיתה", "Falafel plate"])
def test_falafel_is_legumes(name: str) -> None:
    assert _groups(facts(legumes="possible"), name=name)["legumes"] == "core"


@pytest.mark.parametrize("name", ["סלט פפאיה", "Green papaya salad", "סום טאם"])
def test_a_papaya_salad_is_pounded_with_fish_sauce(name: str) -> None:
    fixed = _groups(facts(fish_seafood="possible"), name=name)
    assert (fixed["fish_seafood"], fixed["shellfish"]) == ("core", "possible")
    marked = _groups(
        facts(), name=f"{name} ({'vegan' if name.isascii() else 'טבעוני'})"
    )
    assert "fish_seafood" not in marked


def test_onion_rings_are_fried_and_may_have_flour() -> None:
    fixed = _groups(facts(), name="טבעות בצל")
    assert fixed["deep_fried"] == "core"
    assert {fixed[group] for group in WHEAT} == {"possible"}
    beside = _groups(facts(meat="core"), name="Steak with onion rings")
    assert beside["deep_fried"] == beside["gluten"] == "possible"


@pytest.mark.parametrize("crumbs", ["בציפוי פירורים זהובים", "מצופה פירורי עשבים"])
def test_a_coating_of_crumbs_may_have_egg(crumbs: str) -> None:
    fixed = _groups(facts(), name="כרובית", description=crumbs)
    assert (fixed.get("egg") == "possible") is ("פירורי " in crumbs)
