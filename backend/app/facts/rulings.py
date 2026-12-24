"""The rulings on dishes that a menu describes only in part (D89).

The owner answered nine questions on 2026-12-24, and seventeen smaller gaps were
settled with them (``docs/decisions/D89.md`` lists both). What a ruling says
of a kind of dish and an ingredient is a row of :mod:`app.facts.dish_table`.
The steps here are for the rulings that a row cannot say: they lower a role,
read where a food lies, or touch the carbohydrate facts and the protein level.

:func:`before_the_table` runs after :mod:`app.facts.menu_says` and before
:mod:`app.facts.bread`; :func:`after_the_table` runs last. A step whose record
is not valid is not taken (:func:`app.facts.edits.taken`).

**The steps that take a caution away** are :func:`_milk_of_eggs`,
:func:`_fried_potatoes`, :func:`_plain_ice_cream`, :func:`_bun_has_no_milk`,
:func:`_plain_sausage`, :func:`_no_flour_beside_the_rice` and
:func:`_white_sauce_is_a_question`. Each needs the menu to name nothing else that
could hold the food.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Mapping
from typing import Any, Final

from app.facts.bread import CORN, INJERA, NOT_ALL_WHOLE, ROLL, WHOLE
from app.facts.edits import (
    Record,
    change_facts,
    guessed,
    has,
    put,
    shown_by,
    taken,
)
from app.facts.menu_says import (
    CHEESE,
    MILK,
    OR,
    SWEETENED,
    WHEAT_WORDS,
)
from app.facts.menu_words import (
    NOT_THE_DISH,
    PHRASES,
    MenuLine,
    Use,
    Words,
    anywhere,
    find,
    ruled_out,
    sold_as_keto,
    uses,
)
from app.facts.names import ROLE_STRENGTH, SEPARABLE_STARCH, Bread, Group, Role
from app.facts.repair import answer_errors

LOGIC_VERSION: Final = 4
"""Raise it when the code here says something else of the same dish with the
same word lists (:data:`app.facts.reading.READING_FINGERPRINT`)."""

_WHEAT: Final = (Group.GLUTEN, Group.GRAINS, Group.REFINED_GRAIN)
_FLESH: Final = (
    Group.MEAT,
    Group.PROCESSED_MEAT,
    Group.FISH_SEAFOOD,
    Group.SHELLFISH,
)


def _off(line: MenuLine) -> frozenset[Group]:
    return ruled_out(line.name, line.description, line.category)


def _flagged(record: Record, flag: str) -> Record:
    """``record`` with the asking flag, when Keton's rules allow it there."""
    if flag in record["carb_flags"]:
        return record
    asked = {**record, "carb_flags": [*record["carb_flags"], flag]}
    return record if answer_errors(asked) else asked


def _raised(
    record: Record, groups: tuple[Group, ...], role: Role, word: str, line: MenuLine
) -> Record:
    """``record`` with each of ``groups`` at ``role`` or stronger, but for what
    the menu marks as not in the dish and what it already offers a way round."""
    kept = _off(line) | {Group(g) for g in record.get("option_exists", [])}
    low = tuple(
        g
        for g in groups
        if g not in kept and ROLE_STRENGTH[record["groups"][g]] < ROLE_STRENGTH[role]
    )
    if not low:
        return record
    fixed = put(record, dict.fromkeys(low, role))
    shown = {g.value: word for g in low if not shown_by(record, g)}
    fixed["evidence"] = {**fixed.get("evidence", {}), **shown}
    for group, key in ((Group.DAIRY, "dairy_kind"), (Group.ADDED_SUGAR, "sugar_kind")):
        if group in low and record.get(key, "none") == "none":
            fixed[key] = "other"
    return fixed


# --- Eggs, ice cream, buns and sausages --------------------------------------------

_EGG_DISH: Final[Words] = (
    "חביתה|חביתת|חביתות|אומלט|ביצים מקושקשות|ביצה מקושקשת|מקושקשת|ביצת עין|ביצי עין"
    "|ביצים|ביצה|2 ביצים|שתי ביצים|שלוש ביצים",
    "omelet(?:te)?s?|scrambled eggs?|fried eggs?|sunny side up|eggs?",
)


_BUTTER_SAUCE: Final = anywhere(
    "הולנדז|בארנז|בשמל|מורניי|בנדיקט|hollandaise|b[eé]arnaise|b[eé]chamel|mornay"
    "|benedict"
)


def _milk_of_eggs(record: Record, line: MenuLine) -> Record:
    """The milk of an omelette, and of scrambled or fried eggs, counts only when
    the menu writes it (B1)."""
    if (
        record["groups"][Group.DAIRY] != Role.POSSIBLE
        or Use.IS not in uses(line.name, _EGG_DISH)
        or MILK.search(line.everything)
        or _BUTTER_SAUCE.search(line.everything)
    ):
        return record
    return put(record, {Group.DAIRY: Role.NONE})


_ICE_CREAM: Final[Words] = (
    "גלידה|גלידת|גלידות|סורבה|ג'לטו|כדור גלידה|כדורי גלידה",
    "ice creams?|gelatos?|sorbets?",
)
_WITH_ICE_CREAM: Final = anywhere(
    "עוגיה|עוגייה|עוגיות|עוגית|עוגיית|עוגה|עוגת|גביע|גביעי|קונוס|וופל|ופל|וופלים"
    "|ביסקוויט"
    "|ביסקוויטים|בראוני|בראוניז|קראמבל|פירורי|קרנצ'|טוויל|אוראו|לוטוס|סנדוויץ'|קרפ"
    "|פאי|פנקייק"
    "|גרנולה|מאלט|לתת|בצק|טירמיסו|צ'יזקייק|כנאפה|בקלאווה|קדאיף"
    "|cookies?|cones?|cakes?|waffles?|wafers?|biscuits?|brownies?|crumbles?|crumbs?"
    "|crunch|tuile|oreo|lotus|sandwich|crepes?|pie|pancakes?|granola|malt|dough"
    "|cheesecake|tiramisu|knafeh|baklava|kadaif"
    "|ביסקוטי|שטרודל|צ'ורוס|סופגניה|סופגנייה|פרלין"
    "|biscotti|strudel|churros?|doughnuts?|donuts?|pralines?"
)


def _plain_ice_cream(record: Record, line: MenuLine) -> Record:
    """Ice cream alone is not asked about flour (B16)."""
    if (
        Use.IS not in uses(line.name, _ICE_CREAM)
        or _WITH_ICE_CREAM.search(line.everything)
        or WHEAT_WORDS.search(line.everything)
    ):
        return record
    return put(record, guessed(record, _WHEAT))


_BUN: Final[Words] = (
    "לחמני?יה|לחמני?ית|לחמניות|בריוש|חלה|חלת",
    "buns?|rolls?|brioche|challah",
)
_JOINED: Final = re.compile(r"[\W\d_]+|(?<![^\W\d_])(?:a|on|in)(?![^\W\d_])")


def _bun_has_no_milk(record: Record, line: MenuLine) -> Record:
    """A plain bun round a dish is no question of milk or egg, and a challah none
    of milk (B13). A brioche still asks about both, as unit row 95 says."""
    fixed = record
    if not has(record, "in_bread"):
        return record
    for group in (Group.DAIRY, Group.EGG):
        said = shown_by(record, group)
        if (
            record["groups"][group] == Role.POSSIBLE
            and said
            and not _JOINED.sub("", find(*_BUN).sub("", said))
            and not any(w.search(line.everything) for w in _MAY_HOLD[group])
        ):
            fixed = put(fixed, {group: Role.NONE})
    return fixed


_BRIOCHE: Final = anywhere("בריוש|brioche")
_RICH_BUN: Final = anywhere("בריוש|חלה|חלת|brioche|challah")
_EGG_ON_IT: Final = anywhere(
    "ביצה|ביצים|ביצת|חביתה|חביתת|מיונז|איולי|eggs?|omelet(?:te)?|mayo|mayonnaise|aioli"
)
_MAY_HOLD: Final = {
    Group.DAIRY: (_BRIOCHE, MILK, _BUTTER_SAUCE),
    Group.EGG: (_RICH_BUN, _EGG_ON_IT),
}
"""Words that keep the question although the bun is the only evidence for it."""

_SAUSAGE: Final[Words] = (
    "נקניקיה|נקניקייה|נקניקיות|נקניקיית|נקניק|נקניקים|נקניקי|מרגז|צ'וריסו|צ'וריסוס"
    "|קבנוס|קבנוסים|סלמי",
    "sausages?|frankfurters?|merguez|chorizos?|salami|bratwursts?|kabanos",
)
_MINCED: Final = anywhere(
    "קבב|קבבים|קבבוני|קציצה|קציצות|קציצת|המבורגר|בורגר|כדורי בשר|kebabs?|meatballs?"
    "|patty|patties|burgers?"
)


def _plain_sausage(record: Record, line: MenuLine) -> Record:
    """A sausage fits keto as it comes: its filler is little, and only gluten and
    sugar are asked about (A9)."""
    if (
        Use.IS not in uses(line.name, _SAUSAGE)
        or record["groups"][Group.MEAT] != Role.CORE
        or _MINCED.search(line.text)
    ):
        return record
    gone = {"check_binder"}
    if not SWEETENED.search(line.text):
        gone.add("check_sugar_or_starch")
    flags = [f for f in record["carb_flags"] if f not in gone]
    return {**record, "carb_flags": flags}


# --- Foods that do not exist without an ingredient ------------------------------------

_SOUFFLE: Final[Words] = ("סופלה|סופלא", "souffl[eé]s?")
_CHOCOLATE: Final = anywhere("שוקולד|chocolate")
_NO_EGG: Final = re.compile(
    r"(?:ללא|בלי) ביצ|\begg(?:less|[ \-]free)|\b(?:no|without) eggs?\b", re.IGNORECASE
)


def _egg_of_a_souffle(record: Record, line: MenuLine) -> Record:
    """A soufflé of chocolate or of cheese is raised by its egg (B2)."""
    hit = find(*_SOUFFLE).search(line.name)
    if (
        hit is None
        or record["item_type"] != "dish"
        or Use.IS not in uses(line.name, _SOUFFLE)
        or not (_CHOCOLATE.search(line.text) or CHEESE.search(line.text))
        or _NO_EGG.search(line.text)
    ):
        return record
    return _raised(record, (Group.EGG,), Role.CORE, hit["he"] or hit["en"], line)


_CHALLAH: Final[Words] = ("חלה|חלות|חלת (?:ה)?(?:שבת|בית)", "challahs?|hallah|challot")
_ONLY_A_CHALLAH: Final = re.compile(
    r"\W*(?:(?:פרוסת|פרוסות|ה?בית|ביתית|ביתיות|קלועה|קלועות|טרייה|טריה|טריות|חמה|חמות"
    r"|מתוקה|מתוקות|קטנה|גדולה|שבת|לשבת|אפויה|רכה|שלמה|של|a|the|of|our|fresh|freshly"
    r"|baked|braided|homemade|house|home|made|warm|sweet|small|large|whole|sliced?"
    r"|loaf|bread|shabbat|sabbath)\W+)*",
    re.IGNORECASE,
)
_WATER_CHALLAH: Final = anywhere(
    "חלת מים|חלות מים|חלה על בסיס מים|water challah|challah of water"
)


def _a_challah_alone(record: Record, line: MenuLine) -> Record:
    """A challah that is itself the dish has egg and sugar in its dough, and perhaps
    honey (unit row 67). One round a dish or beside it is only asked about its egg."""
    name = PHRASES.split(line.name.strip())[0]
    own = re.split(r"\s(?:עם|with|and|&)\s|\s\+|\sו(?=[א-ת])", name)[0]
    hit = find(*_CHALLAH).search(own)
    if (
        hit is None
        or record["item_type"] != "dish"
        or has(record, "in_bread", "keto_core", "missing_info")
        or not has(record, "carb_body")
        or any(record["groups"][g] in (Role.CORE, Role.REMOVABLE) for g in _FLESH)
        or _ONLY_A_CHALLAH.fullmatch(find(*_CHALLAH).sub(" ", own) + " ") is None
    ):
        return record
    word = hit["he"] or hit["en"]
    eggs = _WATER_CHALLAH.search(line.text) or _NO_EGG.search(line.text)
    sure = (Group.ADDED_SUGAR,) if eggs else (Group.EGG, Group.ADDED_SUGAR)
    fixed = _raised(record, sure, Role.CORE, word, line)
    return _raised(fixed, (Group.HONEY,), Role.POSSIBLE, word, line)


# --- Fried potatoes -----------------------------------------------------------------

_POTATO: Final[Words] = (
    'תפוח אדמה|תפוחי אדמה|תפו["״]א|פלחי תפו["״]א|פוטטוס|קוביות תפו["״]א',
    "potato(?:es)?|potato wedges|hash browns?",
)
_CHIPS: Final[Words] = (
    "צ'יפס|ציפס|צ'יפסים|הום פרייז|פרנץ' פרייז",
    "fries|chips|french fries|home fries",
)
_DEEP: Final = re.compile(
    r"שמן עמוק|בטיגון עמוק|ציפוי|מצופ|קריספי|טמפורה|פנקו|שניצל|פלאפל|נאגטס|טבעות בצל"
    r"|deep[ \-]fr|batter|coated|crispy|tempura|panko|schnitzel|falafel|nuggets"
    r"|onion rings"
    r"|fried (?!potato)|(?<!אדמה )(?<!תפו\"א )(?<!תפו״א )מטוג",
    re.IGNORECASE,
)
_FRIED: Final = re.compile(r"מטוגנ|\bfried\b", re.IGNORECASE)


def _fried_potatoes(record: Record, line: MenuLine) -> Record:
    """Fried potatoes that are not called chips may be of a pan: ask (B10).
    Chips beside a dish are a side, and can be left."""
    groups, said = record["groups"], shown_by(record, Group.DEEP_FRIED)
    text = line.text
    chips = find(*_CHIPS)
    if _DEEP.search(text) or has(record, "coated"):
        return record
    if chips.search(text):
        beside = Use.IS not in uses(line.name, _CHIPS)
        if groups[Group.DEEP_FRIED] == Role.CORE and beside and chips.search(said):
            return put(record, {Group.DEEP_FRIED: Role.REMOVABLE})
        return record
    hit = find(*_POTATO).search(text)
    if hit is None or not _FRIED.search(text):
        return record
    if groups[Group.DEEP_FRIED] == Role.NONE:
        word = hit["he"] or hit["en"]
        return _raised(record, (Group.DEEP_FRIED,), Role.POSSIBLE, word, line)
    return put(record, {Group.DEEP_FRIED: Role.POSSIBLE})


# --- The cheese of a pizza ----------------------------------------------------------

_PIZZA: Final[Words] = ("פיצה|פיצת|פיצות|פיצטה", "pizzas?|pizzettas?")
_NOT_A_PIZZA: Final = anywhere(
    "פוקצ'ה|פוקאצ'ה|לחם|סלט|פסטה|לחמעג'ון|לחמג'ון|מרינרה|מרגריטה|קינוח|נוטלה|שוקולד"
    "|תוספת"
    "|תוספות"
    "|focaccia|bread|salad|pasta|lahma[cj]un|marinara|margherita|margarita|dessert"
    "|nutella|chocolate|dip"
    "|dips"
)
_WORDS: Final = re.compile(r"[^\W\d_]{2,}")


def _cheese_of_a_pizza(record: Record, line: MenuLine) -> Record:
    """A pizza has cheese although no word says so. One whose whole list of
    toppings names none is asked about (B11)."""
    named = Use.IS in uses(line.name, _PIZZA)
    listed = (
        find(*_PIZZA).search(line.category) is not None
        and has(record, "carb_body")
        and record["groups"][Group.GRAINS] == Role.CORE
    )
    if (
        record["item_type"] not in ("dish", "deal")
        or not (named or listed)
        or _NOT_A_PIZZA.search(line.text)
        or CHEESE.search(line.everything)
        or Group.DAIRY in record.get("option_exists", [])
        or sold_as_keto(line)
    ):
        return record
    toppings = [p for p in PHRASES.split(line.description) if _WORDS.search(p)]
    known = MILK.search(line.everything) is not None
    role = Role.CORE if len(toppings) < 2 or known else Role.POSSIBLE
    if (
        role is Role.POSSIBLE
        and record["groups"][Group.DAIRY] == Role.CORE
        and record["item_type"] == "dish"
    ):
        return put(record, {Group.DAIRY: Role.POSSIBLE})
    hit = find(*_PIZZA).search(line.everything)
    word = (hit["he"] or hit["en"]) if hit else ""
    return _raised(record, (Group.DAIRY,), role, word, line)


_PIZZA_BY_NAME: Final[Words] = (
    f"{_PIZZA[0]}|מרגריטה|קלצונה",
    f"{_PIZZA[1]}|margh?erita|calzones?",
)
_NAMED_CHEESE: Final = re.compile(
    r"מוצרל|פרמז|פרמיג|פרמג|צהובה|צ['׳]?דר|גאודה|אמנטל|גרוייר|פקורינו|פרובולונה"
    r"|גבינת (?:ה)?עמק|קשקבל|גרנה|אדם(?![א-ת])|לקטוז|פיור די לאטה"
    r"|mozz|parm|yellow cheese|cheddar|gouda|emment|gruy|pecorino|provolone|kashkaval"
    r"|grana|edam(?!\w)|lactose|fior di latte",
    re.IGNORECASE,
)
"""Cheeses with little lactose, by name. "Cheese" and "a mix of cheeses" are no
name."""


def _which_cheese_on_a_pizza(record: Record, line: MenuLine) -> Record:
    """A pizza whose cheese the menu does not name does not fit lactose free (the
    owner, 2026-12-24, D92). A cheese that is only offered as an extra names
    nothing. Mozzarella by name still fits, with its note."""
    where = line.text if record["item_type"] == "deal" else line.name
    in_name = Use.IS in uses(where, _PIZZA_BY_NAME)
    under_it = find(*_PIZZA_BY_NAME).search(line.category) is not None and has(
        record, "carb_body"
    )
    if (
        record["item_type"] not in ("dish", "deal")
        or not (in_name or under_it)
        or _NAMED_CHEESE.search(line.text)
        or record.get("dairy_kind") != "low_lactose"
    ):
        return record
    return {**record, "dairy_kind": "other"}


_WHITE_SAUCE_BAKE: Final[Words] = (
    "לזניה|לזניות|לזניית|קנלוני|פסטיציו|מוסקה|מוסאקה|גרטן|(?:פסטה|פנה|זיטי|מקרוני) "
    "(?:אפויה|אפוי|בתנור)",
    "lasagn[ae]s?|cannelloni|pastitsio|moussaka|gratins?|baked (?:pasta|penne|ziti"
    "|macaroni)|(?:pasta|penne) al forno",
)
_LITTLE_LACTOSE: Final = re.compile(
    r"(?:[ושהבכלמ]{0,3}(?:גבינה|גבינת|גבינות)\s+)?[ושהבכלמ]{0,3}(?:"
    + _NAMED_CHEESE.pattern
    + r")[א-תa-zé'’׳]*(?:\s+cheese)?",
    re.IGNORECASE,
)
_WHITE_SAUCE: Final = re.compile(
    r"רוטב לבן|קרמי|בשמל|מורניי|לקטוז|white sauce|b[eé]chamel|mornay|lactose",
    re.IGNORECASE,
)


def _white_sauce_is_a_question(record: Record, line: MenuLine) -> Record:
    """An oven bake whose only written dairy is a cheese with little lactose: its kind
    is that cheese's, and the white sauce that nobody wrote may hide under it. So
    lactose-free asks (unit row 90)."""
    said = shown_by(record, Group.DAIRY)
    text = "\n".join((line.text, *line.options, said))
    if (
        record["groups"][Group.DAIRY] not in (Role.CORE, Role.REMOVABLE)
        or record["item_type"] not in ("dish", "deal")
        or Use.IS not in uses(line.name, _WHITE_SAUCE_BAKE)
        or not _NAMED_CHEESE.search(line.text)
        or _WHITE_SAUCE.search(text)
        or MILK.search(_LITTLE_LACTOSE.sub(" ", text))
        or Group.DAIRY in record.get("option_exists", [])
    ):
        return record
    also = {*record.get("also_possible", []), Group.DAIRY.value}
    return {
        **record,
        "dairy_kind": "low_lactose",
        "also_possible": [g.value for g in Group if g in also],
        "also_dairy_kind": "other",
    }


# --- White flour --------------------------------------------------------------------

_FLAT: Final[Words] = (
    f"{INJERA[0]}|אנג'?רה|אנגרה|טורטי?יה|טורטי?יות|טורטי?ית",
    f"{INJERA[1]}|tortillas?",
)
_TEFF: Final = anywhere("טף|teff")
_POLENTA: Final[Words] = ("פולנטה|ממליגה", "polenta|mamaliga|grits")


def _flour_is_refined(record: Record, line: MenuLine) -> Record:
    """An injera and a tortilla are of white flour, unless the menu says whole,
    teff or corn; polenta is not (B4). An injera that is itself the plate, under
    stews of vegetables, stays as it was read (unit row 81)."""
    groups = record["groups"]
    said = shown_by(record, Group.REFINED_GRAIN)
    if (
        groups[Group.REFINED_GRAIN] != Role.NONE
        and find(*_POLENTA).search(said)
        and not re.sub(r"[\W\d_]+", "", find(*_POLENTA).sub("", said))
    ):
        return put(record, {Group.REFINED_GRAIN: Role.NONE})
    grain = Role(groups[Group.GRAINS])
    whole = WHOLE.search(line.everything) and not NOT_ALL_WHOLE.search(line.everything)
    a_plate = (
        Use.IS in uses(line.text, INJERA)
        and not find(*ROLL).search(line.name)
        and all(groups[g] == Role.NONE for g in _FLESH)
    )
    hit = find(*_FLAT).search(line.text)
    if (
        hit is None
        or a_plate
        or whole
        or CORN.search(line.everything)
        or _TEFF.search(line.everything)
        or not find(*_FLAT).search(shown_by(record, Group.GRAINS) or hit[0])
    ):
        return record
    return _raised(record, (Group.REFINED_GRAIN,), grain, hit["he"] or hit["en"], line)


# --- Stuffed leaves and vegetables ----------------------------------------------------

_VINE_LEAVES: Final[Words] = (
    "עלי גפן|עלה גפן ממולא|דולמה|דולמות|דולמדס|יברק",
    "(?:stuffed )?(?:vine|grape) leaves|dolmas?|dolmades",
)
_ONLY_THE_LEAF: Final = anywhere(
    "עטוף|עטופה|עטופים|עטופות|כבוש|כבושים|מוחמצים|wrapped|pickled|quinoa|קינואה"
)
_STUFFED: Final[Words] = (
    "ממולאים|ממולא|ממולאת|ממולאות|עלי כרוב|עלי מנגולד|סרמה|סרמלה",
    "stuffed (?:peppers?|cabbage|zucchini|eggplants?|onions?|vegetables|chard"
    "|courgettes?|artichokes?|beets?)|cabbage rolls?|sarmale?",
)
_A_FILLING: Final = re.compile(
    r"אורז|בשר|בקר|טלה|כבש|עוף|הודו|גבינ|קינואה|בורגול|פריקה|קוסקוס|עדש|פטרי|ירק|תרד"
    r"|אגוז"
    r"|קצוץ|טחון|במילוי|דג|סלמון|rice|meat|beef|lamb|chicken|turkey|chees|quinoa|bulgur"
    r"|freekeh|couscous|lentil|mushroom|spinach|nuts|minced|filled with|stuffed with"
    r"|fish",
    re.IGNORECASE,
)
_COOKED_IN: Final = ("carb_body", "sweet_or_starch_cooked_in")


def _rice_in_the_leaves(record: Record, line: MenuLine) -> Record:
    """There is rice in stuffed vine leaves. What is in a stuffed cabbage, chard
    or vegetable, when the menu does not say, is a question (B12)."""
    groups = record["groups"]
    grain = (Group.GRAINS, Group.REFINED_GRAIN)
    if record["item_type"] != "dish" or _off(line) & set(grain):
        return record
    if Use.IS in uses(line.name, _VINE_LEAVES):
        if _ONLY_THE_LEAF.search(line.text) or has(record, "missing_info", *_COOKED_IN):
            return record
        hit = find(*_VINE_LEAVES).search(line.name)
        word = (hit["he"] or hit["en"]) if hit else ""
        fixed = _raised(record, grain, Role.CORE, word, line)
        fixed = change_facts(fixed, add=("sweet_or_starch_cooked_in",))
        return {**fixed, "carb_load": "high"}
    if (
        Use.IS not in uses(line.name, _STUFFED)
        or _A_FILLING.search(line.everything)
        or not (
            groups[Group.GRAINS] == Role.CORE
            or groups[Group.GRAINS] == Role.POSSIBLE
            and has(record, *_COOKED_IN)
        )
        or has(record, "in_bread", "coated")
    ):
        return record
    guess = {
        g: Role.POSSIBLE
        for g in (*_WHEAT, *_FLESH)
        if groups[g] in (Role.CORE, Role.REMOVABLE)
    }
    fixed = change_facts(put(record, guess), add=("keto_core",), drop=_COOKED_IN)
    fixed = {**fixed, "carb_load": "moderate", "protein_level": "unknown"}
    return _flagged(fixed, "check_sugar_or_starch")


_RICE_STUFFED: Final[Words] = (
    f"{_VINE_LEAVES[0]}|כרוב ממולא|עלי כרוב|גלילות כרוב|סרמה|סרמלה"
    "|פלפל ממולא|פלפלים ממולאים|(?:פלפל|פלפלים|כרוב) במילוי",
    f"{_VINE_LEAVES[1]}|stuffed (?:(?:red|green|bell|sweet) )?(?:peppers?|cabbage"
    "(?: (?:leaves|rolls?))?)|cabbage rolls?|(?:peppers?|cabbage) stuffed|sarmale?",
)
_RICE: Final = anywhere("אורז|rice")
_OF_THE_FILLING: Final = re.compile(
    r"(?<![א-ת])[ושהבכלמ]{0,3}(?:בשר|בקר|טלה|כבש|עוף|הודו|טחון|טחונה|קצוץ|קציצה"
    r"|קציצות|אורז|מילוי|ממולא|ממולאים|ממולאת|ממולאות|כרוב|פלפל|פלפלים|עלי|גפן|עם|של)"
    r"(?![א-ת])"
    r"|\b(?:minced|ground|meat|beef|lamb|chicken|turkey|rice|stuffed|stuffing|filling"
    r"|filled|cabbage|peppers?|leaves|rolls?|vine|grape|with|and|of)\b|[\W\d_]+",
    re.IGNORECASE,
)
"""The words that show no more than the filling and what holds it."""
_MORE_WHEAT: Final = anywhere(
    "פריקה|פריקי|גריסים|סולת|סויה|לחם|קמח|freekeh|farro|semolina|soy|bread|flour"
)


def _no_flour_beside_the_rice(record: Record, line: MenuLine) -> Record:
    """Rice holds the filling of a stuffed cabbage, pepper or vine leaf together, so
    its minced meat is no question of flour (unit row 79). Any word of wheat keeps
    the question."""
    text, said = line.everything, shown_by(record, Group.GLUTEN)
    if (
        record["item_type"] != "dish"
        or record["groups"][Group.GLUTEN] != Role.POSSIBLE
        or not find(*_RICE_STUFFED).search(line.name)
        or not _RICE.search(line.text)
        or WHEAT_WORDS.search(text)
        or _MORE_WHEAT.search(text)
        or _OF_THE_FILLING.sub("", find(*_RICE_STUFFED).sub(" ", said))
    ):
        return record
    flags = [f for f in record["carb_flags"] if f != "check_binder"]
    return {**put(record, {Group.GLUTEN: Role.NONE}), "carb_flags": flags}


# --- A sweet spoon on top -----------------------------------------------------------

_SWEET_SPOON: Final[Words] = (
    "צמצום בלסמי|רדוקציית בלסמי|בלסמי מצומצם|בלסמיק מצומצם|קרם בלסמי|גלייז בלסמי"
    "|ריבת [א-ת]+|קונפיטורת [א-ת]+|צ'אטני|צ'טני|צ'אטני [א-ת]+|סילאן|ויניגרט סילאן"
    "|רוטב סילאן",
    "balsamic (?:reduction|glaze|cream|syrup)|reduced balsamic|(?:[a-z]+ )?chutney"
    "|(?:[a-z]+ )?(?:jam|marmalade)|date (?:syrup|honey)(?: (?:dressing|vinaigrette))?"
    "|silan(?: (?:dressing|vinaigrette))?",
)
_COOKED_WITH_IT: Final = re.compile(
    r"מזוגג|מקורמל|מבושל|צלוי ב|צלויה ב|צלויים ב|בגלייז|בציפוי|ממולא|במילוי|מושרה"
    r"|כבוש ב"
    r"|glazed|cooked in|braised|marinated|coated|stuffed|filled|roasted (?:in|with)"
    r"|caramelized in",
    re.IGNORECASE,
)


def _sweet_spoon(record: Record, line: MenuLine) -> Record:
    """A balsamic reduction, an onion jam, a chutney or a date syrup that lies on
    top can be left off. Cooked in, it is in the dish (B15)."""
    groups = record["groups"]
    hit = find(*_SWEET_SPOON).search(line.text)
    if (
        hit is None
        or record["item_type"] != "dish"
        or has(record, "carb_body", "missing_info")
        or (OR.search(line.text) or line.options)
        and Group.ADDED_SUGAR in record.get("option_exists", [])
    ):
        return record
    said = shown_by(record, Group.ADDED_SUGAR)
    left = find(*_SWEET_SPOON).sub("", f"{line.text} {said}")
    if SWEETENED.search(
        re.sub(r"רוטב|רטבים|ויניגרט|גלייז|מזוגג|sauce|dressing|glazed?", "", left)
    ):
        return record  # Another sweet food, which the model placed.
    inside = _COOKED_WITH_IT.search(line.text) or any(
        use is Use.IN for use in uses(line.name, _SWEET_SPOON)
    )
    word = hit["he"] or hit["en"]
    fixed = record
    if not said and (find(*_SYRUP).search(word)):
        fixed = {**record, "sugar_kind": "syrup"}
    if inside:
        fixed = _raised(fixed, (Group.ADDED_SUGAR,), Role.CORE, word, line)
        return change_facts(
            fixed, add=("sweet_or_starch_cooked_in",), drop=("sweet_sauce_separable",)
        )
    if groups[Group.ADDED_SUGAR] == Role.CORE:
        fixed = put(record, {Group.ADDED_SUGAR: Role.REMOVABLE})
    else:
        fixed = _raised(fixed, (Group.ADDED_SUGAR,), Role.REMOVABLE, word, line)
    drop = ("sweet_or_starch_cooked_in",) if _only_sugar(record, said) else ()
    return change_facts(fixed, add=("sweet_sauce_separable",), drop=drop)


_SYRUP: Final[Words] = ("סילאן|[א-ת]+ סילאן", "silan[a-z ]*|date [a-z ]+")


def _only_sugar(record: Record, said: str) -> bool:
    """Whether nothing but the sweet spoon can be what was cooked in."""
    return (
        record["groups"][Group.HONEY] == Role.NONE
        and find(*_SWEET_SPOON).search(said) is not None
    )


# --- Cocktails ----------------------------------------------------------------------

_LIQUEUR: Final[Words] = (
    "ליקר|ליקרים|קמפרי|אפרול|טריפל סק|קואנטרו|גרנד מרנייה|קאלואה|בייליס|אמרטו|סמבוקה"
    "|לימונצ'לו|מרסקינו|סנט ז'רמן|קרם דה [א-ת]+|ורמוט מתוק|ורמוט אדום|וורמוט מתוק"
    "|וורמוט אדום|פימס|מידורי|נגרוני|אפרול שפריץ|קוסמופוליטן|מוחיטו|אספרסו מרטיני"
    "|וויסקי סאוור|ויסקי סאוור|דאיקירי|קאיפיריניה|פינה קולדה|מאי טאי|אולד פאשן",
    "liqueurs?|campari|aperol|triple sec|cointreau|grand marnier|kahl[uú]a|baileys"
    "|amaretto|sambuca|limoncello|maraschino|st\\.? germain|cr[eè]me de [a-z]+"
    "|sweet vermouth|red vermouth|vermouth rosso|pimm'?s|midori|negronis?|cosmopolitan"
    "|mojitos?|espresso martinis?|whisk[e]?y sour|daiquiris?|caipirinhas?"
    "|pi[nñ]a coladas?|mai tai|old fashioned",
)
"""Liqueurs and sweet vermouths, and well-known cocktails that do not exist
without one or without a syrup (kitchen knowledge: no page was opened)."""
_NO_ALCOHOL_SUGAR: Final = anywhere(
    "(?:ללא|בלי)(?: תוספת)? סוכר|sugar free|(?:no|without)(?: added)? sugar|skinny"
)


def _sugar_of_a_cocktail(record: Record, line: MenuLine) -> Record:
    """A liqueur or a sweet vermouth is a sweetened drink (A7)."""
    hit = find(*_LIQUEUR).search(line.text)
    if (
        hit is None
        or record["item_type"] != "drink"
        or _NO_ALCOHOL_SUGAR.search(line.everything)
        or Group.ADDED_SUGAR in _off(line)
        or OR.search(line.text)
        or NOT_THE_DISH.search(line.text)
    ):
        return record
    word = hit["he"] or hit["en"]
    fixed = _raised(record, (Group.ADDED_SUGAR,), Role.CORE, word, line)
    fixed["sugar_kind"] = "other"
    fixed = change_facts(
        fixed, add=("carb_body",), drop=("keto_core", "adjustable_drink")
    )
    return {**fixed, "carb_load": "high"}


# --- Egg and meat in noodles ---------------------------------------------------------

_WOK: Final[Words] = (
    "נודלס|אטריות|פאד תאי|פד תאי|פאדתאי|פאד סי יו|פאד סי או|יאקיסובה|נאסי גורנג"
    "|אורז מטוגן|צ'או מיין|מוקפץ|מוקפצת",
    "noodles?|pad thai|pad see ?ew|yakisoba|nasi goreng|fried rice|chow mein"
    "|stir fr(?:y|ied)",
)
_EGG_WORDS: Final[Words] = ("ביצה|ביצים|חביתה|ביצת עין", "eggs?|omelet(?:te)?")
_EGG_NOODLES: Final = anywhere("אטריות ביצים|נודלס ביצים|egg noodles?")


def _egg_of_a_wok(record: Record, line: MenuLine) -> Record:
    """The egg of noodles or rice cooked to order can be left out. The meat or
    the fish that the dish is named for cannot (B8)."""
    groups = record["groups"]
    if (
        record["item_type"] != "dish"
        or not find(*_WOK).search(line.name)
        or find(*_SALAD_OR_SOUP).search(line.name)
    ):
        return record
    fixed = record
    if (
        groups[Group.EGG] == Role.CORE
        and find(*_EGG_WORDS).search(line.description)
        and not find(*_EGG_WORDS).search(line.name)
        and not _EGG_NOODLES.search(line.text)
    ):
        fixed = put(fixed, {Group.EGG: Role.REMOVABLE})
    if OR.search(line.name) or line.options:
        return fixed
    named = {
        g: Role.CORE
        for g in _FLESH
        if groups[g] == Role.REMOVABLE
        and g.value not in record.get("option_exists", [])
        and shown_by(record, g)
        and shown_by(record, g) in line.name
    }
    return put(fixed, named) if named else fixed


_SALAD_OR_SOUP: Final[Words] = ("סלט|סלטים|מרק|מרקים", "salads?|soups?")

# --- A choice of sauces ---------------------------------------------------------------

_DAIRY_VALUE: Final = re.compile(
    r"שמנת|רוזה|אלפרדו|חמאה|גבינ|בשמל|יוגורט|פרמזן|cream|ros[eé]|alfredo|butter|chees"
    r"|yogh?urt|parmesan|b[eé]chamel",
    re.IGNORECASE,
)
_SAUCE: Final = anywhere("רוטב|רטבים|ברוטב|רטב|תוספת|תוספות|sauces?|sides?|dressings?")
_LISTED: Final = re.compile(
    r"[^,.;:()\n]*(?:/|(?<![א-ת])או(?![א-ת])|\bor\b)[^.;:()\n]*", re.IGNORECASE
)


_BAKED_WITH_DAIRY: Final = anywhere(
    "קיש|קישים|פשטידה|פשטידת|לזניה|פאי|מוסקה|קנלוני|גרטן|פירה|פולנטה"
    "|quiches?|lasagn[ae]|pies?|moussaka|cannelloni|gratin|mash|polenta"
)
"""Dishes whose own dairy no choice of a side takes away."""


def _choice_of_sauce(record: Record, line: MenuLine) -> Record:
    """A sauce or a side to choose, of which one has no dairy: the dish fits with
    the right one (A2). Where every one has it, it is in the dish."""
    if record["groups"][Group.DAIRY] not in (Role.CORE, Role.REMOVABLE, Role.NONE):
        return record
    text, said = line.text, shown_by(record, Group.DAIRY)
    listed = _LISTED.search(text) if _SAUCE.search(text) else None
    values = list(line.options) if len(line.options) > 1 else []
    rest = text
    if not values and listed:
        values = [v for v in re.split(r"[/,]|\bor\b|(?<![א-ת])או(?![א-ת])", listed[0])]
        rest = text.replace(listed[0], " ")
    values = [v for v in values if _WORDS.search(v)]
    with_it = [v for v in values if _DAIRY_VALUE.search(v)]
    if (
        len(values) < 2
        or not with_it
        or len(with_it) == len(values)
        or MILK.search(rest)
        or _BAKED_WITH_DAIRY.search(line.name)
        or Group.DAIRY in _off(line)
        or (said and not any(said in value for value in with_it))
    ):
        return record
    fixed = put(record, {Group.DAIRY: Role.REMOVABLE})
    if record.get("dairy_kind", "none") == "none":
        fixed["dairy_kind"] = "other"
    fixed["evidence"] = {
        **fixed.get("evidence", {}),
        Group.DAIRY.value: with_it[0].strip()[:60],
    }
    options = [g for g in fixed.get("option_exists", []) if g != Group.DAIRY]
    return {**fixed, "option_exists": [*options, Group.DAIRY.value]}


_ANY_SAUCE: Final = re.compile(
    r"(?<![א-ת])[ובה]?(?:רוטב|רטבים|רוטבים) (?:ל)?בחיר(?:ה|תך|תכם)(?!\s*[:(\-–])"
    r"|\b(?:sauce of (?:your )?choice|choice of sauces?|your choice of sauces?)\b"
    r"(?!\s*[:(\-–])",
    re.IGNORECASE,
)
_ANY_SIDE: Final = re.compile(
    r"(?<![א-ת])(?<!ללא )(?<!בלי )(?:(?:שתי|שני|2|3|שלוש)\s+)?(?:ו|ב|ה|ל)?תוספ(?:ת|ות)"
    r"(?:\s+(?:אחת|חמה|חמות|קרה|ביתית|יומית|טבעוניות?|צמחוניות?|של היום|היום|משתנה"
    r"|משתנות"
    r"|ל?בחיר(?:ה|תך|תכם)|לפי בחירה))*\s*(?=$|[.,;)\n]|\sו[א-ת]|\sעם\s)"
    r"|\b(?:with|and|plus|\+|two|2|choice of|your choice of|includes)\s*(?:an?\s|one\s"
    r"|two\s|the\s|your\s)?(?:hot\s|warm\s|daily\s|seasonal\s|vegan\s)?(?:side|sides"
    r"|side dish|side dishes)\b(?!\s*(?:of (?!(?:the day|your choice|choice)\b)|salad"
    r"|[:(]))"
    r"|\bsides? of (?:your )?choice\b(?!\s*[:(])",
    re.IGNORECASE,
)
_EXTRA: Final = re.compile(
    r"בתוספת (?:תשלום|מחיר)|תוספת (?:תשלום|מחיר)|₪|ש[\"״]ח|extra charge|\$",
    re.IGNORECASE,
)
_BOWL_OF_A_NAME: Final = re.compile(r"תוספות|sides|extras", re.IGNORECASE)


def _side_with_no_name(record: Record, line: MenuLine) -> Record:
    """A side that the menu does not name is usually a starch, and a sauce to
    choose is often sweet: ask (A1, A2)."""
    if (
        record["item_type"] not in ("dish", "deal")
        or line.options
        or sold_as_keto(line)
        or _EXTRA.search(line.text)
    ):
        return record
    fixed = record
    side = _ANY_SIDE.search(line.description) or re.search(
        r"(?:עם|\+)\s*תוספת\s*$|with (?:a )?side\s*$", line.name, re.IGNORECASE
    )
    if side and not _BOWL_OF_A_NAME.fullmatch(line.category.strip()):
        word = "תוספת" if re.search("[א-ת]", side[0]) else "side"
        fixed = _raised(
            fixed, (Group.GRAINS, Group.REFINED_GRAIN), Role.POSSIBLE, word, line
        )
        if not (SEPARABLE_STARCH | {"carb_body", "missing_info"}) & {
            *record["carb_facts"]
        }:
            chosen = change_facts(fixed, add=("carb_choice",))
            fixed = fixed if answer_errors(chosen) else chosen
    if _ANY_SAUCE.search(line.text):
        word = "רוטב" if re.search("[א-ת]", line.text) else "sauce"
        fixed = _raised(fixed, (Group.ADDED_SUGAR,), Role.POSSIBLE, word, line)
        fixed = _flagged(fixed, "check_sugar_or_starch")
    return fixed


# --- The filling of a sandwich -------------------------------------------------------

_A_FOOD: Final = re.compile(
    r"גבינ|ביצ|חבית|אבוקדו|חציל|ירק|ירוק|פטרי|טופו|פלאפל|סביח|חומוס|שקשוק|קפרז|מוצרל"
    r"|חלומי|פטה"
    r"|בולגרית|כרובית|טבעונ|צמחונ|עוף|בשר|בקר|שניצל|פרגי|הודו|קבב|נקניק|פסטרמ|רוסטביף"
    r"|סטייק"
    r"|אסאדו|שווארמ|המבורג|בורגר|דג|סלמון|טונה|סביצ|שרימפס|אנשוב|מטיאס|בייקון|האם"
    r"|סלמי|אווז"
    r"|cheese|egg|omelet|avocado|eggplant|aubergine|vegg|vegetable|green|mushroom|tofu"
    r"|falafel|sabich|hummus|caprese|mozzarella|halloumi|feta|cauliflower|vegan"
    r"|vegetarian"
    r"|chicken|meat|beef|schnitzel|turkey|kebab|sausage|pastrami|steak|shawarma|burger"
    r"|fish|salmon|tuna|shrimp|anchov|herring|bacon|\bham\b|salami|\bblt\b|club|reuben"
    r"|lox|duck|pork|brisket|corned",
    re.IGNORECASE,
)


def _filling_in_the_description(record: Record, line: MenuLine) -> Record:
    """A sandwich whose name says no food is made of what its description puts
    in it: without its main filling no dish is left (A3)."""
    if (
        record.get("bread") not in (Bread.IS_THE_DISH, Bread.ASK_FOR_PLATE)
        or _A_FOOD.search(line.name)
        or line.options
        or OR.search(line.description)
    ):
        return record
    groups, offered = record["groups"], record.get("option_exists", [])
    flesh = [g for g in _FLESH if groups[g] == Role.REMOVABLE and g not in offered]
    if any(groups[g] == Role.CORE for g in _FLESH):
        return record
    if flesh:
        return put(record, dict.fromkeys(flesh, Role.CORE))
    if groups[Group.LEGUMES] == Role.CORE:
        return record
    where = {
        g: line.description.find(shown_by(record, g))
        for g in (Group.EGG, Group.DAIRY)
        if groups[g] == Role.REMOVABLE and g not in offered and shown_by(record, g)
    }
    body = {
        g: at
        for g, at in where.items()
        if at >= 0 and not _SPREAD.search(shown_by(record, g))
    }
    if not body:
        return record
    main = min(body, key=lambda g: body[g])
    before = [
        p
        for p in PHRASES.split(line.description[: body[main]])
        if p.strip() and not _BREAD_FIRST.search(p)
    ]
    return put(record, {main: Role.CORE}) if not before else record


_BREAD_FIRST: Final = re.compile(
    r"לחם|לחמני|באגט|ג'בטה|פוקצ|bread|bun|ciabatta|baguette", re.IGNORECASE
)
_SPREAD: Final = re.compile(
    r"מיונז|איולי|חמאה|חמאת|קרם|שמנת|פרמזן|mayo|aioli|butter|cream|parmesan",
    re.IGNORECASE,
)

# --- Protein -----------------------------------------------------------------------

_ON_STARCH: Final[Words] = (
    "נודלס|אטריות|פאד תאי|פד תאי|פסטה|ספגטי|פנה|לזניה|רביולי|ריזוטו|אורז|מוקפץ|מוקפצת"
    "|מרק"
    "|ראמן|רמן|פו|סושי|מאקי|רול|ניגירי|פיצה|קוסקוס|סיגר|סיגרים|אגרול|גיוזה|פוקי|פוקה"
    "|קובה|מפרום|פאי|קיש|בורקס|דאמפלינג|אמפנדה|קערת",
    "noodles?|pad thai|pasta|spaghetti|penne|lasagn[ae]|ravioli|risotto|rice"
    "|stir fr(?:y"
    "|ied)|soup|ramen|pho|sushi|maki|rolls?|nigiri|pizzas?|couscous|cigars?|gyozas?"
    "|dumplings?|poke|kubb?eh|pies?|quiche|bourekas|empanadas?|bowls?",
)
_IN_PIECES: Final[Words] = (
    "נודלס|אטריות|פאד תאי|פד תאי|אורז|מרק|ראמן|רמן|פו|סלט|סלטים|נאסי גורנג|יאקיסובה",
    "noodles?|pad thai|rice|soups?|ramen|pho|salads?|nasi goreng|yakisoba",
)
_FLESH_NAMED: Final[Words] = (
    "עוף|חזה עוף|פרגית|פרגיות|הודו|בקר|רוסטביף|פסטרמה|סטייק|שניצל|שווארמה|אסאדו|קבב|כבד"
    "|אנטריקוט|סינטה|נקניק|סלמי|בייקון|האם|ברווז|טלה|כבש|בשר|סלמון|טונה|דג|לברק|דניס"
    "|מוסר|סשימי|סביצ'ה"
    "|שרימפס|קלמרי|תמנון|פירות ים",
    "chicken|turkey|beef|roast beef|pastrami|steak|schnitzel|shawarma|brisket|kebab"
    "|liver"
    "|sashimi|ceviche"
    "|sausage|salami|bacon|ham|duck|lamb|meat|pork|salmon|tuna|fish|sea ?bass|sea bream"
    "|cod|trout|shrimps?|prawns?|calamari|octopus|seafood",
)
_SMOKED_FISH: Final = re.compile(
    r"סלמון מעושן|לקס|מעושן|smoked (?:salmon|fish|trout)|\blox\b", re.IGNORECASE
)
_MOCK: Final = re.compile(
    r"טבעונ|צמחונ|צמחי|צומח|תחליף|vegan|vegetarian|plant|mock|veggie", re.IGNORECASE
)


def _protein_of_the_name(record: Record, line: MenuLine) -> Record:
    """High when the name says that the dish is a meat, a poultry or a fish, also
    in a sandwich or on a salad. Medium when they are only pieces, named in the
    description, in noodles, rice, a soup or a salad (B3)."""
    groups, level = record["groups"], record["protein_level"]
    if record["item_type"] != "dish" or _MOCK.search(line.everything):
        return record
    here = any(
        groups[g] in (Role.CORE, Role.REMOVABLE)
        for g in (Group.MEAT, Group.FISH_SEAFOOD)
    )
    named = find(*_FLESH_NAMED).search(line.name) is not None
    if not here:
        return record
    if (
        level != "high"
        and named
        and not find(*_ON_STARCH).search(line.name)
        and not _SMOKED_FISH.search(line.text)
        and (
            record.get("bread") in (Bread.IS_THE_DISH, Bread.ASK_FOR_PLATE)
            or find("סלט|קיסר|סיזר|חסה", "salads?|caesar").search(line.name)
        )
    ):
        return {**record, "protein_level": "high"}
    if (
        level == "high"
        and not named
        and find(*_FLESH_NAMED).search(line.description)
        and find(*_IN_PIECES).search(line.name)
        and not re.search(r"ניסואז|קצבים|ni[cç]oise|butcher", line.name, re.IGNORECASE)
    ):
        return {**record, "protein_level": "medium"}
    return record


STARTER: Final[Words] = (
    "זיתים|זיתי|מיקס זיתים|צלוחית זיתים|אגוזים|פיצוחים|שקדים|בוטנים|קשיו|ממרח|ממרחים"
    "|מטבל"
    "|מטבלים|מטבוחה|טחינה|איקרה|איקרת|טרמוסלטה|טרמה|פסטו|צזיקי|צ'זיקי|גוואקמולי|חמוצים"
    "|סחוג|עמבה|איולי",
    "olives|mixed nuts|nuts|almonds|cashews|peanuts|spreads?|dips?|matbucha|tahini|ikra"
    "|taramasalata|pesto|tzatziki|guacamole|pickles|aioli",
)


def _starter_is_a_dip(record: Record, line: MenuLine) -> Record:
    """Olives, nuts, a dip or a spread before the meal is not judged for its
    protein (B3)."""
    if (
        record["item_type"] != "dish"
        or record["protein_level"] == "high"
        or has(record, "in_bread", "missing_info", "fixed_carb_side", "carb_choice")
        or any(use is not Use.IS for use in uses(line.name, STARTER))
        or not _is_only(line.name)
        or any(record["groups"][g] == Role.CORE for g in (Group.MEAT, Group.EGG))
    ):
        return record
    return {**record, "item_type": "dip"}


_STARTER_EXTRA: Final = re.compile(
    r"(?<![^\W\d_])(?:סלט|קערית|צלוחית|מיקס|ביתי|ביתית|מרוקאית|חריף|חריפה|ירוקים|ירוק"
    r"|שחורים"
    r"|מעורבים|מתובלים|כבושים|סורים|סורי|קלויים|קלמטה|דפוקים|גולמית|לבנה|של|הבית|a|of"
    r"|bowl"
    r"|mixed|marinated|green|black|kalamata|roasted|spiced|house|the|homemade|salted"
    r"|side"
    r"|warm|and|raw)(?![^\W\d_])",
    re.IGNORECASE,
)


def _is_only(name: str) -> bool:
    """Whether ``name`` is one of the starters and nothing else."""
    found = find(*STARTER)
    left = _STARTER_EXTRA.sub("", found.sub("", name))
    return found.search(name) is not None and not re.search(r"[^\W\d_]", left)


# --- Order -------------------------------------------------------------------------


def before_the_table(record: Mapping[str, Any], line: MenuLine) -> Record:
    """``record`` corrected where a ruling settles it, before the bread rule and
    the table are read. A new object; ``record`` is not changed."""
    return taken(
        record,
        line,
        (
            _milk_of_eggs,
            _plain_ice_cream,
            _bun_has_no_milk,
            _egg_of_a_souffle,
            _a_challah_alone,
            _fried_potatoes,
            _cheese_of_a_pizza,
            _flour_is_refined,
            _rice_in_the_leaves,
            _no_flour_beside_the_rice,
            _sweet_spoon,
            _sugar_of_a_cocktail,
            _egg_of_a_wok,
            _choice_of_sauce,
        ),
    )


def after_the_table(record: Mapping[str, Any], line: MenuLine) -> Record:
    """The same for what rests on the bread and on what the table added."""
    return taken(
        record,
        line,
        (
            _plain_sausage,
            _which_cheese_on_a_pizza,
            _white_sauce_is_a_question,
            _side_with_no_name,
            _filling_in_the_description,
            _starter_is_a_dip,
            _protein_of_the_name,
        ),
    )
