"""Which marks of a menu are about the whole dish (D80). Every dish is invented.

A mark that is read answers what the model only guessed, so a wrong one is a
wrong "fits". Where a line is not clear, nothing is read and the app asks.
"""

import pytest

from app.facts.menu_words import (
    MARKS,
    MenuLine,
    anywhere,
    find,
    heard,
    ruled_out,
    sold_as_keto,
)

VEGAN, VEGETARIAN, NO_GLUTEN, NO_DAIRY, NO_SUGAR = (mark.rules_out for mark in MARKS)


@pytest.mark.parametrize(
    "line",
    [
        # A heading of two kinds: some of its dishes are only vegetarian.
        ("ניוקי ערמונים", "", "צמחוני / טבעוני"),
        ("ניוקי ערמונים", "", "צמחוני/טבעוני"),
        ("ניוקי ערמונים", "", "מנות צמחוניות / טבעוניות"),
        ("ניוקי ערמונים", "", "צמחוני וטבעוני"),
        ("Chestnut gnocchi", "", "Vegetarian / Vegan"),
        ("Chestnut gnocchi", "", "Vegetarian & Vegan"),
        ("Chestnut gnocchi", "", "Vegan and Vegetarian"),
        ("ניוקי ערמונים (צמחוני / טבעוני)", "", ""),
        # (V) and (VG) mean vegan on one menu and vegetarian on another.
        ("Chestnut gnocchi (VG)", "", ""),
        ("Chestnut gnocchi (V)", "", ""),
        ("ניוקי ערמונים", "מתאים לצמחונים", ""),
        ("Vegetarian gnocchi", "", ""),
    ],
)
def test_only_what_both_kinds_say(line: tuple[str, str, str]) -> None:
    assert ruled_out(*line) == VEGETARIAN


@pytest.mark.parametrize(
    "line",
    [
        ("ניוקי ערמונים", "", "עיקריות - בשר / דגים / צמחוני"),
        ("Gnocchi", "", "Mains: Meat / Fish / Vegetarian"),
        ("ניוקי ערמונים", "", "בשרי / צמחוני"),
        ("ניוקי ערמונים", "", "טבעוני / ללא גלוטן"),
        ("Gnocchi", "", "Vegan & Gluten Free"),
        ("ניוקי ערמונים", "", "בשר וטבעוני"),
        ("ניוקי ערמונים", "", "בשר - טבעוני"),
        ("Gnocchi", "", "Vegan - Gluten free"),
        # One value of a choice.
        ("קארי אננס עוף / טבעוני", "", ""),
        ("קארי אננס עוף או טבעוני", "", ""),
        ("קארי אננס (עוף, טופו, טבעוני)", "", ""),
        ("קארי אננס (גם טבעוני)", "", ""),
        ("קארי אננס (בקשו טבעוני)", "", ""),
        ("קארי אננס", "עוף 61 / טבעוני 55", ""),
        ("קארי אננס", "עוף 61, טבעוני 55", ""),
        ("קארי אננס", "עוף, בקר, טבעוני", ""),
        ("קציצות (יש גם ללא גלוטן)", "", ""),
        ("קציצות (רגיל / ללא גלוטן)", "", ""),
        ("קציצות (ללא גלוטן +9)", "", ""),
        ("Pineapple curry (chicken, beef, vegan)", "", ""),
        ("Pineapple curry", "Chicken 61 | Vegan 55", ""),
        ("Pineapple curry or vegan", "", ""),
        ("Stew of the day - ask if vegan", "", ""),
        # The mark of one part.
        ("המבורגר (לחמנייה ללא גלוטן)", "", ""),
        ("המבורגר, לחמנייה ללא גלוטן", "", ""),
        ("קציצות עם פסטה ללא גלוטן", "", ""),
        ("קציצות", "ברוטב, מוגש עם לחם (ללא גלוטן)", ""),
        ("קרפ", "תות, קצפת (טבעונית)", ""),
        ("פנקייק, קצפת טבעונית", "", ""),
        ("המבורגר עם צ'דר טבעוני", "", ""),
        ("סלט קיסר (פרמזן טבעוני)", "", ""),
        ("Hot dog (bun gluten free)", "", ""),
        ("Crepe", "Berries, whipped cream (vegan)", ""),
        ("Salmon burger - aioli vegan", "", ""),
        ("Vegan cheese pizza", "", ""),
        ("Vegan bacon, lettuce and tomato", "", ""),
        ("Vegan burger & fries", "", ""),
        ("Vegan and cheese platter", "", ""),
        ("Gluten free pasta bolognese", "", ""),
        # A denial, and a line that explains the marks.
        ("ניוקי (לא צמחוני / טבעוני)", "", ""),
        ("ניוקי (כמעט טבעוני)", "", ""),
        ("ניוקי (איננו טבעוני)", "", ""),
        ("ניוקי", "ללא גלוטן - לא", ""),
        ("ניוקי", "לא מתאים לטבעונים", ""),
        ("Gnocchi (isn’t vegan)", "", ""),
        ("Gnocchi", "Vegan - no, Gluten free - no", ""),
        ("Gnocchi (almost vegan)", "", ""),
        ("ניוקי", "ברוטב. * טבעוני ** ללא גלוטן *** חריף", ""),
        ("ניוקי", "ברוטב. 🌶 חריף | 🌱 טבעוני", ""),
        ("ניוקי", "V - טבעוני, GF - ללא גלוטן", ""),
        ("Gnocchi", "(V) vegetarian (VG) vegan (GF) gluten free", ""),
        ("Gnocchi (GF*)", "", ""),
        ("ניוקי", "לא מכיל גלוטן או חלב", ""),
    ],
)
def test_a_mark_that_may_be_about_something_else_is_none(
    line: tuple[str, str, str],
) -> None:
    assert ruled_out(*line) == frozenset()


@pytest.mark.parametrize(
    ("line", "said"),
    [
        (("Vegan lasagna", "", ""), VEGAN),
        (("Vegan pad thai with tofu", "", ""), VEGAN),
        (("Vegan ice cream", "", ""), VEGAN),
        (("Vegan burger (gluten free)", "", ""), VEGAN | NO_GLUTEN),
        (("Vegan Burger / המבורגר טבעוני", "", ""), VEGAN),
        (("לזניה טבעונית ביתית", "", ""), VEGAN),
        (("מוסקה טבעונית של סבתא", "", ""), VEGAN),
        (("עוגת גבינה טבעונית", "", ""), VEGAN),
        (("גלידה (טבעונית)", "", ""), VEGAN),
        (("ניוקי ברוטב עגבניות (טבעוני)", "", ""), VEGAN),
        (("סלט (חריף, טבעוני)", "", ""), VEGAN),
        (("קציצות עדשים (VE)", "", ""), VEGAN),
        (("קציצות", "", "Vegan mains"), VEGAN),
        (("קציצות", "", "עיקריות - טבעוני"), VEGAN),
        (("קציצות", "מתאים לטבעונים", ""), VEGAN),
        (("קציצות", "מתאים לצמחונים וטבעונים", ""), VEGAN),
        (("Moussaka", "Vegan friendly", ""), VEGAN),
        (("Moussaka", "Suitable for vegans", ""), VEGAN),
        (("קציצות", "מנה טבעונית, ניתן להוסיף אורז", ""), VEGAN),
        (("קציצות", "חסה. *טבעוני*", ""), VEGAN),
        (("קציצות", "חסה, רוטב ויניגרט תפוז (טבעוני)", ""), VEGAN),
        (("קציצות", "טבעוני | ללא גלוטן", ""), VEGAN | NO_GLUTEN),
        (("Meatballs (GF)", "", ""), NO_GLUTEN),
        (("קציצות (V, GF)", "", ""), VEGETARIAN | NO_GLUTEN),
        (("קבב", "לא מכיל גלוטן", ""), NO_GLUTEN),
        (("קבב", "לא מתאים לטבעונים, ללא גלוטן", ""), NO_GLUTEN),
        (("פסטה ללא גלוטן", "", ""), NO_GLUTEN),
        (("סלמון, ללא גלוטן", "", ""), NO_GLUTEN),
        (("Cake, no added sugar, dairy free", "", ""), NO_SUGAR | NO_DAIRY),
    ],
)
def test_a_mark_on_the_whole_dish_is_read(
    line: tuple[str, str, str], said: frozenset[str]
) -> None:
    assert ruled_out(*line) == said


def test_what_the_menu_does_not_offer_is_not_heard() -> None:
    for denied in (
        "אין לחם ללא גלוטן",
        "No vegan option",
        "Vegan option not available",
    ):
        assert "גלוטן" not in heard(denied)
        assert "vegan" not in heard(denied).lower()
    # What stands beside the denial stays.
    assert heard("חסה, אין אופציה טבעונית, שמנת").replace(" ", "") == "חסה,,שמנת"
    assert heard("לא חריף, אפשר טבעוני") == "לא חריף, אפשר טבעוני"


@pytest.mark.parametrize(
    ("line", "keto"),
    [
        (MenuLine("פיצה קטו"), True),
        (MenuLine("פיצה", "", "קטו"), True),
        (MenuLine("פיצה", "", "קטו / דל פחמימה"), True),
        (MenuLine("Pizza", "", "Keto & low carb"), True),
        (MenuLine("כדורי תמרים", "", "קטו / בריאות"), False),
        (MenuLine("Banana pancake", "", "Keto & Paleo"), False),
        (MenuLine("קציצות (קטו / רגיל)"), False),
        (MenuLine("קציצות (יש גם קטו)"), False),
        (MenuLine("Nuggets (non-keto)"), False),
    ],
)
def test_a_heading_shared_with_another_kind_is_not_sold_as_keto(
    line: MenuLine, keto: bool
) -> None:
    assert sold_as_keto(line) is keto


@pytest.mark.parametrize(
    "text", ["milkshake", "milk shake", "milk-shake", "Milkshakes"]
)
def test_a_space_that_may_be_left_out_may_be(text: str) -> None:
    assert find("הוט ?דוג", "milk ?shakes?").search(text)
    assert anywhere("milk ?shakes?").search(text)


def test_a_plain_space_must_be_there() -> None:
    assert find("הוט ?דוג", "x").search("הוטדוג")
    assert find("הוט ?דוג", "x").search("הוט דוג")
    assert find("מרק בצל", "onion soup").search("onion-soup")
    assert find("מרק בצל", "onion soup").search("onionsoup") is None
    assert find("מרק בצל", "onion soup").search("מרקבצל") is None
