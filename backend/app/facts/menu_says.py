"""What the menu's own words settle in a model's record (D80).

A model reads the words of a dish and at times forgets some of them. Each step
here takes one thing that the words say for certain and makes the record agree
with it. :func:`before_the_table` runs on the mended record, before
:func:`app.facts.dish_table.with_usual` adds what such a dish usually hides;
:func:`after_the_table` runs last, on what is in the dish either way.

**Some steps take a caution away**, and each of those is held back by a list of
words that make it unsure:

* the restaurant's mark on the whole dish answers the model's own guesses
  (:func:`_trust_the_mark`), but not a food that the dish names;
* a dish sold as keto hides no flour, starch or sugar
  (:func:`_trust_keto`), unless it names one. Its gluten stays a question:
  wheat gluten is a usual keto flour;
* a steak is meat, and a whole cut hides no flour (:func:`_meat_by_name`),
  unless any word says fish, vegetable, cheese or plant;
* the milk of a coconut is no dairy (:func:`_no_dairy_after_all`), unless
  another dairy word stands anywhere in the dish.

The others only add a caution, turn "does not fit" into a question or a
change, or set a protein level. A step whose record
:func:`~app.facts.repair.answer_errors` refuses is not taken.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Callable, Iterable, Mapping
from typing import Any, Final

from app.facts.menu_words import (
    MenuLine,
    Use,
    Words,
    anywhere,
    find,
    ruled_out,
    sold_as_keto,
    uses,
)
from app.facts.names import Group, Role
from app.facts.repair import answer_errors

LOGIC_VERSION: Final = 1
"""Raise it when the code here says something else of the same dish with the
same word lists (:data:`app.facts.reading.READING_FINGERPRINT`)."""

_Record = dict[str, Any]

_WHEAT: Final = (Group.GLUTEN, Group.GRAINS, Group.REFINED_GRAIN)
_ANIMAL: Final = (
    Group.MEAT,
    Group.PROCESSED_MEAT,
    Group.FISH_SEAFOOD,
    Group.SHELLFISH,
    Group.EGG,
    Group.DAIRY,
    Group.HONEY,
    Group.GELATIN,
)
_RED: Final = ("carb_body", "coated", "sweet_or_starch_cooked_in")


def _put(record: _Record, roles: Mapping[Group, Role]) -> _Record:
    """``record`` with these roles, and with the evidence, options and kinds
    that go with them."""
    fixed = {
        **record,
        "groups": {**record["groups"], **{g.value: r.value for g, r in roles.items()}},
    }
    none = {g for g, role in roles.items() if role is Role.NONE}
    kept = {g for g, role in roles.items() if role is not Role.REMOVABLE}
    if "evidence" in record:
        fixed["evidence"] = {
            g: words for g, words in record["evidence"].items() if g not in none
        }
    if "option_exists" in record:
        fixed["option_exists"] = [g for g in record["option_exists"] if g not in kept]
    if Group.DAIRY in none:
        fixed["dairy_kind"] = "none"
    if Group.ADDED_SUGAR in none:
        fixed["sugar_kind"] = "none"
    return fixed


def _facts(
    record: _Record, *, add: Iterable[str] = (), drop: Iterable[str] = ()
) -> _Record:
    added, gone = tuple(add), {*drop, *add}
    kept = [fact for fact in record["carb_facts"] if fact not in gone]
    return {**record, "carb_facts": [*kept, *added]}


def _has(record: _Record, *facts: str) -> bool:
    return not set(facts).isdisjoint(record["carb_facts"])


def _guessed(record: _Record, groups: Iterable[Group]) -> dict[Group, Role]:
    """The groups of ``groups`` that the record only asks about, at none."""
    return {g: Role.NONE for g in groups if record["groups"][g] == Role.POSSIBLE}


def _shown_by(record: _Record, group: Group) -> str:
    words: str = record.get("evidence", {}).get(group, "")
    return words


# --- The restaurant's own word --------------------------------------------------

_ANIMAL_CHEESE: Final = anywhere(
    "גבינ[הת] ?ה?(?:עיזים|עזים|כבשים|בקר|פטה)|פטה|חלומי|goat'?s? cheese|feta|halloumi"
)


def _off(line: MenuLine) -> frozenset[Group]:
    return ruled_out(line.name, line.description, line.category)


def _trust_the_mark(record: _Record, line: MenuLine) -> _Record:
    """A dish marked vegan is not asked about the fish sauce that such a dish
    usually has. A cheese that is an animal's by its name still is; honey and
    fish sauce that are named are put back by the table (D78)."""
    named = {
        group
        for group in (Group.DAIRY,)
        if _ANIMAL_CHEESE.search(_shown_by(record, group))
    }
    return _put(record, _guessed(record, _off(line) - named))


_STARCH_OR_SUGAR: Final = anywhere(
    "תפוח אדמה|תפוחי אדמה|תפו\"א|פירה|צ'יפס|בטטה|אורז|תירס|פסטה|אטריות|נודלס|בורגול"
    "|קוסקוס|פתיתים|שעועית|עדשים|חומוס|קינואה|דבש|סילאן|מייפל|ריבה|קמח חיטה|סוכר"
    "|טריאקי|potato(?:es)?|fries|rice|corn|pasta|noodles?|bulgur|beans|lentils|hummus"
    "|quinoa|honey|maple|jam|wheat flour|sugar|teriyaki"
)
_WITHOUT_SUGAR: Final = anywhere(
    "(?:ללא|בלי|אפס|דל)(?: תוספת)? סוכר|(?:no(?: added)?|without|zero|low) sugar"
    "|sugar free"
)


def _trust_keto(record: _Record, line: MenuLine) -> _Record:
    """A dish sold as keto and naming no starch hides none."""
    groups = record["groups"]
    if (
        not sold_as_keto(line)
        or record["item_type"] not in ("dish", "deal", "dip")
        or Role.CORE
        in (groups[g] for g in (Group.GRAINS, Group.ADDED_SUGAR, Group.HONEY))
        or groups[Group.LEGUMES] == Role.CORE
        or _has(record, "missing_info")
        or _STARCH_OR_SUGAR.search(_WITHOUT_SUGAR.sub("", line.everything))
    ):
        return record
    guesses = (Group.GRAINS, Group.REFINED_GRAIN, Group.ADDED_SUGAR)
    fixed = _put(record, _guessed(record, guesses))
    fixed = _facts(fixed, add=("keto_core",), drop=_RED)
    flags = [f for f in record["carb_flags"] if not f.startswith("check_")]
    return {**fixed, "carb_flags": flags, "carb_load": "trace"}


# --- A name that is meat ----------------------------------------------------------

_CUT: Final[Words] = (
    "סטייק|סטייקים|אנטריקוט|סינטה|פילה בקר|שווארמה|שוארמה|אסאדו|צלי בקר",
    "steaks?|entrec[oô]te|sirloin|rib eye|ribeye|shawarma|roast beef|asado",
)
"""Whole cuts, and meat that is sliced off a whole cut: nothing binds them."""
_MEAT: Final[Words] = (
    _CUT[0] + "|שניצל|שניצלים|שניצלונים|פרגית|פרגיות",
    _CUT[1] + "|schnitzels?",
)
_MAY_BE_NO_MEAT: Final = re.compile(
    r"(?<![א-ת])[ושהבכלמ]{0,3}(?:דג|דגים|דגי|טונה|סלמון|לברק|דניס|אמנון|מושט|בורי"
    r"|מוסר|מקרל|קוד|בקלה|דג חרב|לוקוס|הליבוט|אינטיאס|שרימפס|שרימפסים|קלמרי|תמנון"
    r"|פירות ים|חציל|חצילים|כרובית|סלרי|כרוב|פורטובלו|פטרי\w+|דלעת|בטטה|קולורבי|סלק"
    r"|קישוא|קישואים|תירס|טופו|טמפה|סייטן|סויה|פולי סויה|טבעונ\w+|צמחונ\w+|צמחי|צמחית"
    r"|צומח|מהצומח|תחליף|גבינה|גבינת|גבינות|חלומי|צפתית|פרמזן|מוצרלה|קממבר|עדשים|קינואה"
    r"|ביונד|אימפוסיבל)(?![א-ת])"
    r"|\b(?:fish|tuna|salmon|cod|swordfish|halibut|seabass|sea bass|shrimps?|calamari"
    r"|octopus|cauliflower|eggplant|aubergine|celeriac|cabbage|portobello|mushrooms?"
    r"|pumpkin|squash|beets?|zucchini|tofu|tempeh|seitan|soy|vegan|vegetarian|veggie"
    r"|plant|cheese|halloumi|lentils?|quinoa|beyond|impossible|mock)\b",
    re.IGNORECASE,
)
"""A "steak" of celery, a schnitzel of tofu, a fish shawarma. Read everywhere
in the dish, its heading and its options."""
_NOT_A_PLAIN_CUT: Final = re.compile(
    r"טחון|טחונה|קריספי|פריכ?ה?(?![א-ת])|קראנצ|ציפוי|מצופ|פירורי|פנקו|קמח|בצק|ממולא"
    r"|רוטב|ברוטב|גלייז|טריאקי|סויה|לבבות|crispy|crunchy|coated|crusted|breaded|panko"
    r"|flour|dough|stuffed|ground|minced|sauce|gravy|glaze|teriyaki|soy",
    re.IGNORECASE,
)


def _meat_by_name(record: _Record, line: MenuLine) -> _Record:
    """A dish that is called a steak, a schnitzel or a shawarma is meat, and a
    whole cut with no coating or sauce hides no flour."""
    if (
        record["item_type"] != "dish"
        or Use.IS not in uses(line.name, _MEAT)
        or _MAY_BE_NO_MEAT.search(line.everything)
        or Group.MEAT in _off(line)
    ):
        return record
    hit = find(*_MEAT).search(line.name)
    word = (hit["he"] or hit["en"]) if hit else ""
    fixed = record
    if record["groups"][Group.MEAT] in (Role.NONE, Role.POSSIBLE):
        fish = _guessed(record, (Group.FISH_SEAFOOD, Group.SHELLFISH))
        fixed = _put(record, {**fish, Group.MEAT: Role.CORE})
        fixed["evidence"] = {**fixed.get("evidence", {}), Group.MEAT.value: word}
        fixed["protein_level"] = "high"
    if Use.IS not in uses(line.name, _CUT) or _NOT_A_PLAIN_CUT.search(line.text):
        return fixed
    if _has(fixed, "missing_info"):
        fixed = _facts(fixed, add=("keto_core",), drop=("missing_info",))
        if fixed["carb_load"] == "unknown":
            fixed["carb_load"] = "trace"
    said = _shown_by(fixed, Group.GLUTEN)
    if said and not _has(fixed, "coated") and not _besides(_CUT, said):
        fixed = _put(fixed, _guessed(fixed, _WHEAT))
    return fixed


def _besides(words: Words, said: str) -> str:
    """The letters of ``said`` that are not in one of ``words``."""
    return re.sub(r"[\W\d_]+", "", find(*words).sub("", said))


# --- Words that are taken for another food ----------------------------------------

_MAYBE_WHEAT: Final[Words] = (
    "אינג'?י?רה|טף|שיבולת שועל|גרנולה|קוואקר|רוטב|סויה|סוי|ג'ינג'ר|צ'ילי",
    "injera|teff|oats?|oatmeal|granola|soy|sauce|ginger|chill?i",
)
_WHEAT_WORDS: Final = re.compile(
    r"חיטה|קמח(?! טף)|לחם|לחמני|פיתה|לאפה|בצק|פסטה|קוסקוס|בורגול|פתיתים|נודלס|אטריות"
    r"|שניצל|פנקו|פירור|טמפורה|סייטן|בירה|כוסמין|שעורה|שיפון|טריאקי|הויסין|גלייז"
    r"|wheat|(?<!teff )flour|bread|\bbuns?\b|pita|dough|pasta|couscous|bulgur|noodle"
    r"|schnitzel|panko|crumb|tempura|seitan|\bbeer\b|spelt|barley|\brye\b|teriyaki"
    r"|hoisin|glaze",
    re.IGNORECASE,
)


def _wheat_is_a_question(record: _Record, line: MenuLine) -> _Record:
    """Teff bread, oats and a soy sauce that seasons may hold wheat or barley:
    the answer is to ask (``docs/DIET_PROFILES.md`` 4.2). A teriyaki or a glaze
    is the dish itself, and refused."""
    if record["groups"][Group.GLUTEN] not in (Role.CORE, Role.REMOVABLE):
        return record
    said = _shown_by(record, Group.GLUTEN)
    if (
        not find(*_MAYBE_WHEAT).search(said)
        or _besides(_MAYBE_WHEAT, said)
        or _WHEAT_WORDS.search(line.everything)
        or Use.IN in uses(line.name, ("רוטב סויה|סויה|סוי", "soy"))
    ):
        return record
    return _put(record, {Group.GLUTEN: Role.POSSIBLE})


_NOT_MILK: Final = re.compile(
    r"פיסטוק(?:ים)? חלבי(?:ים)?(?![א-ת])"
    r"|(?:חלב|קרם|שמנת|יוגורט|קצפת) (?:ה)?(?:קוקוס|שקדים|סויה|שיבולת שועל|אורז|קשיו)"
    r"|חמאת (?:ה)?(?:בוטנים|שקדים|קקאו|קשיו|אגוזים|אגוזי לוז)"
    r"|(?:coconut|almond|soy|oat|rice|cashew) (?:milk|cream|yogh?urt)"
    r"|(?:peanut|almond|cocoa|cashew|nut) butter",
    re.IGNORECASE,
)
"""A pistachio of Aleppo (Halab), and milk and butter of plants."""
_MILK: Final = re.compile(
    r"חלב|שמנת|חמא|גהי|סמנה|יוגורט|לבנה|לאבנה|לבאנה|גבינ|פטה|בולגרית|צפתית|מוצרלה"
    r"|בורטה|פרמז|פקורינו|חלומי|קוטג|קשקבל|רוקפור|גורגונזולה|ברי(?![א-ת])|קממבר|גלידה"
    r"|רוזה|אלפרדו|בשמל|קצפת|מסקרפונה|שנטי|שוקולד|נוטלה|קרמל|טופי|ריקוטה|צ['׳]?דר"
    r"|גאודה|מוס(?![א-ת])|עוג|קרם|טיקה|מסאלה|קורמה|נאן|לאסי|קפיר|ריבת"
    r"|cream|milk|butter|chees|ghee|yog|feta|mozzarella|parmesan|burrata|ricotta"
    r"|mascarpone|labneh|chocolate|caramel|toffee|custard|cake|latte|cappuccino|lassi"
    r"|kefir|tikka|masala|korma|naan|whey|casein",
    re.IGNORECASE,
)


def _no_dairy_after_all(record: _Record, line: MenuLine) -> _Record:
    """Dairy whose only word is a pistachio or a coconut's milk is none."""
    said = _shown_by(record, Group.DAIRY)
    if (
        record["groups"][Group.DAIRY] == Role.NONE
        or not _NOT_MILK.search(said)
        or _MILK.search(_NOT_MILK.sub("", said))
        or _MILK.search(_NOT_MILK.sub("", line.everything))
    ):
        return record
    return _put(record, {Group.DAIRY: Role.NONE})


# --- Facts that contradict each other ---------------------------------------------

_ANOTHER_STARCH: Final = re.compile(
    r"תפוח|תפו[\"״']|בטטה|צ['׳]?יפס|פוטטו|פירה|שורש|סלק|דלעת|פרי(?![א-ת])|פירות|בננה"
    r"|תמר|טפיוקה|קסאווה|חומוס|עדש|שעועית|פול(?![א-ת])|קטני"
    r"|potato|fries|chips|root|beet|pumpkin|fruit|banana|dates?\b|tapioca|cassava"
    r"|hummus|lentil|bean",
    re.IGNORECASE,
)
_THIN_SHEET: Final = anywhere(
    "סיגר|סיגרים|סיגריות|אגרול|אגרולים|ספרינג רול|רול פריך|דף אורז|דפי אורז|פילו"
    "|cigars?|egg rolls?|spring rolls?|summer rolls?|rice paper|filo|phyllo"
)


def _starch_agrees(record: _Record, line: MenuLine) -> _Record:
    """A body that is starch, where only a grain can be the starch, is that
    grain; and a body of grain is a high load, but for one thin sheet of it."""
    if not _has(record, "carb_body"):
        return record
    groups, fixed = record["groups"], record
    if (
        record["carb_load"] == "high"
        and groups[Group.GRAINS] == Role.POSSIBLE
        and groups[Group.LEGUMES] == Role.NONE
        and groups[Group.ADDED_SUGAR] != Role.CORE
        and groups[Group.HONEY] != Role.CORE
        and not _ANOTHER_STARCH.search(line.text)
    ):
        fixed = _put(
            fixed,
            {
                g: Role.CORE
                for g in (Group.GRAINS, Group.REFINED_GRAIN)
                if groups[g] == Role.POSSIBLE
            },
        )
    if (
        record["carb_load"] == "moderate"
        and record["item_type"] == "dish"
        and groups[Group.GRAINS] == Role.CORE
        and groups[Group.LEGUMES] in (Role.NONE, Role.POSSIBLE)
        and not _has(record, "coated")
        and not _THIN_SHEET.search(line.text)
    ):
        fixed = {**fixed, "carb_load": "high"}
    return fixed


# --- Protein ----------------------------------------------------------------------

_SWEET: Final[Words] = (
    "עוגה|עוגת|עוגות|עוגיה|עוגייה|עוגיות|פאי|טארט|טארטלט|קינוח|קינוחים|קנולי|טירמיסו"
    "|קרם ברולה|וופל|פנקייק|פנקייקס|כנאפה|מלבי|מוס שוקולד|סופלה",
    "(?:cheese)?cakes?|pies?|tarts?|cookies?|tiramisu|waffles?|pancakes?"
    "|cr[eè]me br[uû]l[eé]e|cannoli|dessert|brownies?|knafeh",
)
_SWEET_HEADING: Final = anywhere(
    "קינוח|קינוחים|מתוקים|דולצ'ה|desserts?|dolci|dolce|sweets"
)
_SAVOURY: Final = anywhere(
    "רועים|פאי בשר|פאי עוף|פשטידה|תפוחי אדמה|עוגת בשר|אורז|דג|דגים|סרטן|fish|crab|rice"
    "|potato(?:es)?|shepherd'?s|meat|chicken|savou?ry"
)
_CHEESE: Final = re.compile(
    r"גבינ(?!\w* טבעוני)|פטה|בולגרית|חלומי|מוצרלה|בורטה|צפתית|מנצ['׳]?גו|רוקפור"
    r"|ברי(?![א-ת])|קממבר|לאבנה|feta|chees|halloumi|mozzarella|burrata|manchego|brie",
    re.IGNORECASE,
)
_SALAD: Final[Words] = ("סלט|סלטים|אנטיפסטי|אנטי פסטי", "salads?|antipasti")
_HUMMUS_PLATE: Final[Words] = ("חומוס|מסבחה|משאוושה|פול", "hummus|masabacha|ful")


def _protein(record: _Record, line: MenuLine) -> _Record:
    """A dessert is low in protein, a cheesecake too. Cheese on a salad makes
    it medium. A plate of hummus is a dish and not a dip."""
    groups, level = record["groups"], record["protein_level"]
    fixed = record
    if (
        level == "medium"
        and record["item_type"] == "dish"
        and _has(record, "carb_body")
        and groups[Group.MEAT] == groups[Group.FISH_SEAFOOD] == Role.NONE
        and groups[Group.LEGUMES] != Role.CORE
        and not _SAVOURY.search(line.text)
        and (
            _SWEET_HEADING.search(line.category)
            or Use.IS in uses(line.name, _SWEET)
            or groups[Group.ADDED_SUGAR] == Role.CORE
        )
    ):
        fixed = {**fixed, "protein_level": "low"}
    if (
        level == "low"
        and record["item_type"] == "dish"
        and groups[Group.DAIRY] == Role.REMOVABLE
        and not _has(record, "carb_body")
        and _CHEESE.search(_shown_by(record, Group.DAIRY))
        and find(*_SALAD).search(f"{line.name} {line.category}")
    ):
        fixed = {**fixed, "protein_level": "medium"}
    if (
        record["item_type"] == "dip"
        and level == "medium"
        and _has(record, "carb_body")
        and find(*_HUMMUS_PLATE).search(line.name)
    ):
        fixed = {**fixed, "item_type": "dish"}
    return fixed


# --- A vegan version --------------------------------------------------------------

_VEGAN_OFFER: Final = re.compile(
    r"(?<![א-ת])(?:יש |קיימת |ישנה )?(?:אופצי[הת]|אפשרות|אפשר\w*|ניתן|גרס[הא]"
    r"|קיים|קיימת|זמין)"
    r"(?:\s+(?:גם|להכין|להכנה|הכנה|לקבל|להזמין|להפוך|את|המנה|מנה|למנה|כמנה|כ|ב"
    r"|אותה|אותו|[בל]?גרס[הת]|באופן|לאופציה))*"
    r"\s+[בלכ]?ה?טבעוני(?:ת)?(?![א-ת])(?!\s+(?:ל|של|ב))"
    r"|\bvegan (?:option|version)(?: is)? (?:available|possible|on request)"
    r"|\bvegan (?:option|version)\b(?!\s+of the)"
    r"|\b(?:can be (?:made |served )?|available )(?:as )?vegan\b",
    re.IGNORECASE,
)
"""An offer of the whole dish vegan, not of a vegan cheese or sauce in it."""
_VEGAN_SAUCE: Final = re.compile(
    r"(?<![א-ת])ב?רוטב (?:\w+ )?טבעוני(?![א-ת])|\bvegan (?:\w+ )?sauce\b", re.IGNORECASE
)
_RICE_PAPER_ROLL: Final = anywhere(
    "דף אורז|דפי אורז|ספרינג רול|סאמר רול|סמר רול"
    "|rice paper|summer rolls?|spring rolls?"
)


def _vegan_version(record: _Record, line: MenuLine) -> _Record:
    """A dish that the menu also makes vegan can lose every animal food. A rice
    paper roll whose sauce can be vegan has one that is not."""
    groups = record["groups"]
    if Group.EGG in _off(line):
        return record
    if _VEGAN_OFFER.search(line.text):
        built_in = [g for g in _ANIMAL if groups[g] == Role.CORE]
        for given in (built_in, [g for g in built_in if g is not Group.HONEY]):
            if not given:
                continue
            fixed = _put(record, dict.fromkeys(given, Role.REMOVABLE))
            options = [*record.get("option_exists", []), *(g.value for g in given)]
            fixed["option_exists"] = options
            if not answer_errors(fixed):
                return fixed
        return record
    if (
        _VEGAN_SAUCE.search(line.text)
        and _RICE_PAPER_ROLL.search(line.text)
        and all(groups[g] == Role.NONE for g in _ANIMAL)
    ):
        fish = (Group.FISH_SEAFOOD, Group.SHELLFISH)
        fixed = _put(record, dict.fromkeys(fish, Role.POSSIBLE))
        hit = _VEGAN_SAUCE.search(line.text)
        words = hit[0].strip() if hit else ""
        shown = {g.value: words for g in fish}
        return {**fixed, "evidence": {**record.get("evidence", {}), **shown}}
    return record


# --- A dish the menu says little about ---------------------------------------------


def _mark_answers(record: _Record, line: MenuLine) -> _Record:
    """The soup of the day of a vegan restaurant: what is in it is unknown, and
    that it holds no milk is not."""
    if not _has(record, "missing_info"):
        return record
    off = _off(line)
    groups = [g.value for g in Group if g in off and record["groups"][g] == Role.NONE]
    return {**record, "ruled_out": groups} if groups else record


_Step = Callable[[_Record, MenuLine], _Record]


def _taken(
    record: Mapping[str, Any], line: MenuLine, steps: Iterable[_Step]
) -> _Record:
    fixed = dict(record)
    if answer_errors(fixed) or fixed["item_type"] == "not_a_dish":
        return fixed
    for step in steps:
        changed = step(fixed, line)
        if not answer_errors(changed):
            fixed = changed
    return fixed


def before_the_table(record: Mapping[str, Any], line: MenuLine) -> _Record:
    """``record``, already mended, corrected where the menu's words settle it
    (module docstring). A new object; ``record`` is not changed."""
    return _taken(
        record,
        line,
        (
            _trust_the_mark,
            _trust_keto,
            _meat_by_name,
            _wheat_is_a_question,
            _no_dairy_after_all,
            _starch_agrees,
        ),
    )


def after_the_table(record: Mapping[str, Any], line: MenuLine) -> _Record:
    """The same for what the table added, and for what rests on the whole
    record."""
    return _taken(record, line, (_trust_keto, _protein, _vegan_version, _mark_answers))
