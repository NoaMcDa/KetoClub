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
  another dairy word stands anywhere in the dish, or the evidence holds any
  word besides. An almond cream and a butter of almonds or nuts are left to the
  model: the first is a filling of butter and eggs, and a fish in the second is
  fried in butter.

* a tomato sauce and pickles are not asked about sugar
  (:func:`_no_sugar_to_ask_about`), unless another sauce or a sweet word is
  named.

**A name that a model may misread** (:func:`_named_animal`) puts the fish or the
meat in: "דניס" is a sea bream and no Danish pastry, and the pastry's flour goes
(:func:`_no_danish_after_all`).

**What can go and what cannot.** The milk of a coffee has another one behind the
counter (:func:`_milk_of_a_coffee`), and the cheese that a name adds after "with"
lies on top (:func:`_with_cheese`). The cream of a pasta is its sauce
(:func:`_cream_of_a_pasta`).

The others only add a caution, turn "does not fit" into a question or a
change, or set a protein level. A step whose record
:func:`~app.facts.repair.answer_errors` refuses is not taken.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Callable, Iterable, Mapping
from functools import cache
from typing import Any, Final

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
from app.facts.names import ROLE_STRENGTH, Group, Role
from app.facts.repair import answer_errors

LOGIC_VERSION: Final = 3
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
    "|תמר|תמרים|בננה|בננות|תפוח|תפוחים|סלק|אסאי|מנגו|גרנולה|קרמל|צימוקים|ענבים"
    "|טריאקי|potato(?:es)?|fries|rice|corn|pasta|noodles?|bulgur|beans|lentils|hummus"
    "|quinoa|honey|maple|jam|wheat flour|sugar|teriyaki|dates?|bananas?|apples?|beets?"
    "|beetroot|acai|mango|granola|caramel|raisins?|grapes"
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
    r"|פורל|סול|פלמידה|ברבוניה|ברבוניות"
    r"|פירות ים|חציל|חצילים|כרובית|סלרי|כרוב|פורטובלו|פטרי\w+|דלעת|בטטה|קולורבי|סלק"
    r"|קישוא|קישואים|תירס|טופו|טמפה|סייטן|סויה|פולי סויה|טבעונ\w+|צמחונ\w+|צמחי|צמחית"
    r"|צומח|מהצומח|תחליף|גבינה|גבינת|גבינות|חלומי|צפתית|פרמזן|מוצרלה|קממבר|עדשים|קינואה"
    r"|ביונד|אימפוסיבל)(?![א-ת])"
    r"|\b(?:fish|trout|mahi|marlin|hake|grouper|sole|snapper|sea bream"
    r"|tuna|salmon|cod|swordfish|halibut|seabass|sea bass|shrimps?|calamari"
    r"|octopus|cauliflower|eggplant|aubergine|celeriac|cabbage|portobello|mushrooms?"
    r"|pumpkin|squash|beets?|zucchini|tofu|tempeh|seitan|soy|vegan|vegetarian|veggie"
    r"|plant|cheese|halloumi|lentils?|quinoa|beyond|impossible|mock)\b",
    re.IGNORECASE,
)
"""A "steak" of celery, a schnitzel of tofu, a fish shawarma. Read everywhere
in the dish, its heading and its options."""
_VEGETABLE: Final[Words] = (
    'קולרבי|קולורבי|ארטישוק|אבטיח|ברוקולי|לפת|תפו["״]א|תפוחי? אדמה|ירקות|ירקות שורש'
    "|כרישה|שומר|גזר|כרובית|חציל|סלרי|סלק|כרוב|דלעת|בטטה|פטריות|פורטובלו|אננס|תירס"
    "|לב דקל|לבבות דקל|טופו|סייטן|טמפה|סויה|קוקוס|נורי|אצות",
    "kohlrabi|artichoke|watermelon|broccoli|broccolini|turnip|potato|leek|fennel"
    "|carrot|vegetable|root vegetable|cauliflower|eggplant|aubergine|celeriac|beet"
    "|beetroot|cabbage|pumpkin|squash|mushroom|portobello|pineapple|corn|palm heart"
    "|heart of palm|hearts of palm|tofu|seitan|tempeh|soy|coconut|jackfruit|banana"
    "|vegan|vegetarian|veggie|plant based|mock",
)


@cache
def _of_a_vegetable(words: Words) -> re.Pattern[str]:
    """Finds a name of meat or fish that a vegetable is called by: "סטייק
    אבטיח", "שניצל של ברוקולי", "Watermelon steak"."""
    return re.compile(
        rf"(?<![א-ת])[ושהבכלמ]{{0,3}}(?:{words[0]}) (?:של |מ|בסגנון )?"
        rf"(?:{_VEGETABLE[0]})(?![א-ת])"
        rf"|(?<![A-Za-z])(?:{_VEGETABLE[1]})[ \-](?:{words[1]})(?![A-Za-z])",
        re.IGNORECASE,
    )


_NOT_A_PLAIN_CUT: Final = re.compile(
    r"טחון|טחונה|קריספי|פריכ?ה?(?![א-ת])|קראנצ|ציפוי|מצופ|פירורי|פנקו|קמח|בצק|ממולא"
    r"|רוטב|ברוטב|גלייז|טריאקי|סויה|לבבות|מוקפץ|מוקפצת|ווק|המבורגר|קציצ|טבעות בצל"
    r"|צ['’׳]?יפס|(?:סטייק|סינטה|אנטריקוט|בשר|בקר)(?: [א-ת]+)? קצוץ(?![א-ת])"
    r"|crispy|crunchy|coated|crusted|breaded|panko"
    r"|flour|dough|stuffed|ground|minced|sauce|gravy|glaze|teriyaki|soy"
    r"|chopped (?:beef |sirloin )?steak|salisbury|hamburger|patty|patties|fried|frites"
    r"|\bfries\b|chips|onion rings|pepper steak|\bwok\b",
    re.IGNORECASE,
)


_SALAD_OF_MEAT: Final = re.compile(
    rf"\s*סלט (?:{_MEAT[0]})(?![א-ת])|\s*(?:{_MEAT[1]}) salad\b", re.IGNORECASE
)
"""A salad that is called by its meat: without it, only leaves are left."""


def _meat_by_name(record: _Record, line: MenuLine) -> _Record:
    """A dish that is called a steak, a schnitzel or a shawarma is meat, and a
    whole cut with no coating or sauce hides no flour."""
    if (
        record["item_type"] != "dish"
        or not (Use.IS in uses(line.name, _MEAT) or _SALAD_OF_MEAT.match(line.name))
        or _MAY_BE_NO_MEAT.search(line.everything)
        or _of_a_vegetable(_MEAT).search(line.name)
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


_OF_THE_SEA: Final = (Group.FISH_SEAFOOD, Group.SHELLFISH)
_CURED: Final = (Group.MEAT, Group.PROCESSED_MEAT)
_ANIMALS_BY_NAME: Final[tuple[tuple[Words, tuple[Group, ...]], ...]] = (
    (
        (
            "דניס|לברק|מוסר|מוסר ים|אינטיאס|פורל|לוקוס|ברבוניה|ברבוניות|ברבונים|מושט"
            "|(?:דג|פילה) (?:אמנון|סול|בורי|קוד|חרב|מרלין)|בורי|בקלה|פלמידה|לקרדה"
            "|הליבוט|מקרל|סלמון|טונה|סרדין|סרדינים|אנשובי|אנשובים|הרינג|מטיאס|קרפיון"
            "|דורדה|דוראדה|סיגן|סיכן|מליטה|מליטות|נסיכת הנילוס|טילפיה|ברמונדי",
            "sea bream|sea ?bass|branzino|barramundi|grouper|trout|halibut|mackerel"
            "|sardines?|anchovy|anchovies|herring|red snapper|tilapia|red mullet"
            "|amberjack|swordfish|salmon|tuna",
        ),
        (Group.FISH_SEAFOOD,),
    ),
    (
        (
            "שרימפס|שרימפסים|חסילונים|קלמרי|קלאמרי|תמנון|תמנונים|דיונון|לובסטר"
            "|לנגוסטינים|לנגוסטינו|מולים|סקאלופ|סקאלופס",
            "shrimps?|prawns?|calamari|squid|octopus|cuttlefish|lobster|langoustines?"
            "|mussels|scallops?",
        ),
        _OF_THE_SEA,
    ),
    (
        (
            "סינטה|אסאדו|פרגית|פרגיות|אנטריקוט|שפונדרה|אונטריב|שייטל|פיקניה|נתח קצבים"
            "|וואגיו|אוסובוקו|אוסו בוקו|רוסטביף|ברווז|מעורב ירושלמי|קורקבן|קורקבנים"
            "|שקדי (?:עגל|טלה)|מח עצם|לחי (?:בקר|עגל)",
            "sirloin|entrec[oô]te|brisket|picanha|osso ?buco|sweetbreads|oxtail"
            "|bone marrow|short ribs?|tenderloin|roast beef",
        ),
        (Group.MEAT,),
    ),
    (
        (
            "פרושוטו|פנצ'טה|גואנצ'לה|מורטדלה|קורנדביף|פסטרמה",
            "prosciutto|pancetta|guanciale|mortadella|corned beef|pastrami",
        ),
        _CURED,
    ),
)
"""Names of fish, seafood and cuts of meat with no other meaning on a menu.
Left out, for each has one: "קוד" and "סול" alone, "אמנון" (a man), "צדפות"
(also a mushroom), "סרטן", "הודו", "כבד", "צלעות", "לחיים", "פילה"."""
_NAMED_LIKE_IT: Final = re.compile(
    r"בסגנון|כמו|בטעם|דמוי|תחליף|תיבול|תבלין|נקניקי\w*|טבעונ|צמחונ|צמחי|של $"
    r"|\b(?:style|like|flavou?r|mock|vegan|vegetarian|veggie|plant|seasoning|free)",
    re.IGNORECASE,
)
_ADDED: Final = re.compile(
    r"להוסיף|(?<![א-ת])ה?תוספ(?:ת|ות)(?![א-ת])|להמיר|להחליף"
    r"|\+|\b(?:add|extra|additional|optional|swap)\b",
    re.IGNORECASE,
)
"""What makes a food an extra that the dish comes without."""
_OR: Final = re.compile(r"/|(?<![א-ת])או(?![א-ת])|\bor\b", re.IGNORECASE)
_A_DANISH: Final = re.compile(
    r"מאפ|קינוח|מתוק|קינמון|שוקולד|וניל|פטיסייר|ריבת|תפוחים|pastr|dessert",
    re.IGNORECASE,
)
"""A "דניס" that is a Danish pastry after all, written with the wrong letter."""
_ANY_ANIMAL: Final[Words] = tuple(  # type: ignore[assignment]
    "|".join(words[i] for words, _ in _ANIMALS_BY_NAME) for i in (0, 1)
)


def _names_it(phrase: str, words: Words) -> str:
    """The word of ``words`` that ``phrase`` names as a food in the dish."""
    if _NAMED_LIKE_IT.search(phrase) or _of_a_vegetable(words).search(phrase):
        return ""
    hit = find(*words).search(phrase)
    if hit is None or re.search(r"(?<![א-ת])(?:של|ליד)\s+$", phrase[: hit.start()]):
        return ""
    return hit["he"] or hit["en"]


def _named_animal(record: _Record, line: MenuLine) -> _Record:
    """The least that the dish holds when it names a fish, a seafood or a cut of
    meat: the dish itself when that is its name ("דניס צלוי"), and a part of it
    otherwise. A dish that the menu calls vegan names something else."""
    if (
        record["item_type"] not in ("dish", "deal")
        or _NAMED_LIKE_IT.search(line.category)
        and not NOT_THE_DISH.search(line.category)
    ):
        return record
    off, fixed = _off(line), record
    vegan = Group.EGG in off
    for words, groups in _ANIMALS_BY_NAME:
        if vegan or not off.isdisjoint(groups):
            continue
        for field in (line.name, line.description):
            for sentence in re.split(r"[.\n]", field):
                phrases = PHRASES.split(_ADDED.split(sentence)[0])
                word = next(filter(None, (_names_it(p, words) for p in phrases)), "")
                if not word or (word == "דניס" and _A_DANISH.search(line.everything)):
                    continue
                values = _OR.split(field)
                itself = (
                    field is line.name
                    and Use.IS in uses(field, words)
                    and all(find(*_ANY_ANIMAL).search(value) for value in values)
                )
                fixed = _at_least(
                    fixed, groups, Role.CORE if itself else Role.REMOVABLE, word
                )
    return fixed


def _at_least(
    record: _Record, groups: tuple[Group, ...], role: Role, word: str
) -> _Record:
    low = {
        g: role
        for g in groups
        if ROLE_STRENGTH[record["groups"][g]] < ROLE_STRENGTH[role]
        and record["groups"][g] in (Role.NONE, Role.POSSIBLE)
    }
    if not low:
        return record
    fixed = _put(record, low)
    shown = {g.value: word for g in low}
    fixed["evidence"] = {**fixed.get("evidence", {}), **shown}
    return record if answer_errors(fixed) else fixed


_SEA_BREAM: Final[Words] = ("דניס", "denis")
_MORE_THAN_THE_FISH: Final = re.compile(
    r"קריספי|פריך|פריכה|ציפוי|מצופ|מטוגנ?|סויה|סוי(?![א-ת])|מעטפת|עטוף|ממולא|וולינגטון"
    r"|מלט(?![א-ת])|בלינ|קרפ|קרואסון|טוסט|כריך|סנדו|בייגל|פאי|קיש(?![א-ת])|סושי|ברוסקט"
    r"|טארט|פיצ|בורק|מאפ|עלים|קרוט|\bsoy\b|coat|crust|batter|fried|wellington|melt",
    re.IGNORECASE,
)


def _no_danish_after_all(record: _Record, line: MenuLine) -> _Record:
    """A sea bream ("דניס") that the model read as a Danish pastry, which is one
    letter away: the flour that only its name shows is not in the dish, and what
    else came with the pastry is a question. Any word of a flour, a coating or a
    starch keeps the record as it was."""
    groups = record["groups"]
    said = _shown_by(record, Group.GRAINS)
    if (
        record["item_type"] != "dish"
        or Use.IS not in uses(line.name, _SEA_BREAM)
        or Role.CORE not in (groups[Group.GLUTEN], groups[Group.GRAINS])
        or groups[Group.FISH_SEAFOOD] != Role.CORE
        or not said
        or _besides(_SEA_BREAM, said)
        or _has(record, "coated")
        or _WHEAT_WORDS.search(line.everything)
        or _STARCH_OR_SUGAR.search(line.text)
        or _MORE_THAN_THE_FISH.search(line.text)
    ):
        return record
    shown = record.get("evidence", {})
    guessed: dict[Group, Role] = {
        g: Role.NONE if g in _WHEAT else Role.POSSIBLE
        for g in Group
        if g is not Group.FISH_SEAFOOD
        and groups[g] != Role.NONE
        and g in shown
        and not _besides(_SEA_BREAM, shown[g])
    }
    fixed = _facts(
        _put(record, guessed),
        add=("keto_core",),
        drop=("carb_body", "in_bread", "sweet_or_starch_cooked_in"),
    )
    level = record["protein_level"]
    return {
        **fixed,
        "carb_load": "trace",
        "protein_level": "high" if level in ("low", "unknown") else level,
    }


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
    r"|אודון|ראמן|רמן|באו|באן|באנים|גיוזה|וונטון|אגרול|לתת|מאלט"
    r"|שניצל|פנקו|פירור|טמפורה|סייטן|בירה|כוסמין|שעורה|שיפון|טריאקי|הויסין|גלייז"
    r"|wheat|(?<!teff )flour|bread|\bbuns?\b|pita|dough|pasta|couscous|bulgur|noodle"
    r"|schnitzel|panko|crumb|tempura|seitan|\bbeer\b|spelt|barley|\brye\b|teriyaki"
    r"|hoisin|glaze|\budon\b|ramen|\bbaos?\b|gyoza|wonton|egg roll|\bmalt",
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
    r"|(?:חלב|קרם|שמנת|יוגורט|קצפת) (?:ה)?(?:קוקוס|סויה|שיבולת שועל|אורז|קשיו)"
    r"|(?:חלב|יוגורט) (?:ה)?שקדים"
    r"|חמאת (?:ה)?(?:בוטנים|קקאו|קשיו)"
    r"|\b(?:coconut|soy|oat|rice|cashew) (?:milk|cream|yogh?urt)"
    r"|\balmond (?:milk|yogh?urt)"
    r"|\b(?:peanut|cocoa|cashew) butter",
    re.IGNORECASE,
)
"""A pistachio of Aleppo (Halab), and milk and butter of plants. Almond cream is
butter, sugar, eggs and almonds (https://en.wikipedia.org/wiki/Frangipane), and
a trout with almonds is cooked in butter
(https://en.wikipedia.org/wiki/Almondine)."""
_MILK: Final = re.compile(
    r"חלב|שמנת|חמא|גהי|סמנה|יוגורט|לבנה|לאבנה|לבאנה|גבינ|פטה|בולגרית|צפתית|מוצרלה"
    r"|בורטה|פרמז|פרמיג|פקורינו|חלומי|קוטג|קשקבל|רוקפור|גורגונזולה|ברי(?![א-ת])|קממבר"
    r"|גלידה|גלידת(?! (?:ה)?קוקוס)|פניר|ראיטה|צ[א]?זיקי|מילקי|קינדר|גרוי?ייר|סטרצ"
    r"|רוזה|אלפרדו|בשמל|קצפת|מסקרפונה|שנטי|שוקולד|נוטלה|קרמל|טופי|ריקוטה|צ['’׳]?דר"
    r"|גאודה|מוס(?![א-ת])|עוג|קרם|טיקה|מסאלה|קורמה|נאן|לאסי|קפיר|ריבת"
    r"|קרואסון|בריוש|מאפה|פאי(?![א-ת])|טארט"
    r"|cream|cr[eè]me|milk|butter|chees|ghee|yog|feta|mozzarella|parmesan|parmigian"
    r"|pecorino|burrata|stracci|ricotta|mascarpone|labneh|chocolate|caramel|toffee"
    r"|custard|cake|latte|cappuccino|lassi|kefir|tikka|masala|korma|naan|whey|casein"
    r"|paneer|cheddar|gouda|gruy|gelato|raita|t[sz]atziki|halloumi|haloumi|\bbrie\b"
    r"|camembert|roquefort|gorgonzola|emmental|manchego|croissant|brioche|pastry"
    r"|\bpies?\b|\btarts?\b",
    re.IGNORECASE,
)
_JOINS: Final = re.compile(r"(?<![^\W\d_])(?:עם|with|and|of)(?![^\W\d_])|[\W\d_]+")


def _no_dairy_after_all(record: _Record, line: MenuLine) -> _Record:
    """Dairy whose only word is a pistachio or a coconut's milk is none. Any
    other word in the evidence keeps it, also one that no list here knows."""
    said = _shown_by(record, Group.DAIRY)
    left = _JOINS.sub("", _NOT_MILK.sub(" ", said))
    if (
        record["groups"][Group.DAIRY] == Role.NONE
        or not _NOT_MILK.search(said)
        or left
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


# --- Frying, dough and cream -------------------------------------------------------

_FRIES: Final[Words] = ("צ'יפס|ציפס|הום פרייז", "fries|chips")
_NOT_FRIES: Final = anywhere(
    "(?:שוקולד|טורטי?יה|בננה) צ'יפס|(?:tortilla|corn|chocolate|banana) chips"
)
_ONLY_A_COATING: Final = re.compile(
    r"\W*(?:(?:ב?ציפוי|מצופ(?:ה|ים|ות)|קריספי|פריכ?(?:ך|ה|ים|ות)|קראנצ['’׳]?י"
    r"|crispy|crunchy|coated|coating)\W*)+",
    re.IGNORECASE,
)


def _flour_of_fries(record: _Record, line: MenuLine) -> _Record:
    """Fries may be dusted with flour, and a coating that is asked about may be
    of flour (``docs/DIET_PROFILES.md`` 4.2): ask."""
    groups, fried = record["groups"], _shown_by(record, Group.DEEP_FRIED)
    if (
        Group.GLUTEN in _off(line)
        or groups[Group.GLUTEN] != Role.NONE
        or groups[Group.DEEP_FRIED] == Role.NONE
    ):
        return record
    fries = find(*_FRIES).search(fried) and not _NOT_FRIES.search(line.everything)
    if not fries and "check_coating" not in record["carb_flags"]:
        return record
    return _at_least(record, _WHEAT, Role.POSSIBLE, fried)


def _unnamed_coating(record: _Record, line: MenuLine) -> _Record:
    """A coating that the menu calls only crispy may be of flour, or of corn or
    almonds: a question, and no refusal (4.2)."""
    groups = record["groups"]
    if (
        groups[Group.GLUTEN] != Role.CORE
        or not _ONLY_A_COATING.fullmatch(_shown_by(record, Group.GLUTEN))
        or _has(record, "in_bread", "carb_body", "sweet_or_starch_cooked_in")
        or _WHEAT_WORDS.search(line.everything)
    ):
        return record
    core = [g for g in _WHEAT if groups[g] == Role.CORE]
    fixed = _put(record, dict.fromkeys(core, Role.POSSIBLE))
    return {**fixed, "carb_load": "moderate"}


_SEAFOOD: Final = anywhere("פירות ים|seafood")


def _seafood_is_shellfish(record: _Record, line: MenuLine) -> _Record:
    """The word seafood on a menu is shrimp, calamari and the like (4.8)."""
    groups = record["groups"]
    said = _shown_by(record, Group.FISH_SEAFOOD)
    if (
        groups[Group.SHELLFISH] not in (Role.NONE, Role.POSSIBLE)
        or not _SEAFOOD.search(said)
        or _NAMED_LIKE_IT.search(said)
    ):
        return record
    return _at_least(record, (Group.SHELLFISH,), Role(groups[Group.FISH_SEAFOOD]), said)


_CIGAR: Final = anywhere("סיגר|סיגרים|סיגריות|אגרול|אגרולים|cigars?|egg rolls?")
_DUMPLING: Final[Words] = (
    "גיוזה|גיוזות|וונטון|וונטונים|קרפלך|כיסונים|כיסוני|מומו|חינקלי",
    "gyozas?|wontons?|dumplings?|momos?|khinkali|kreplach",
)
_SOUP: Final = anywhere("מרק|מרקים|soups?")


def _one_thin_sheet(record: _Record, line: MenuLine) -> _Record:
    """One thin sheet round a filling of meat, fish or cheese, with no starch in
    the dish beside it, is a moderate load (3.2)."""
    groups = record["groups"]
    if (
        record["item_type"] != "dish"
        or record["carb_load"] != "high"
        or groups[Group.GRAINS] != Role.CORE
        or Role.CORE in (groups[Group.ADDED_SUGAR], groups[Group.HONEY])
        or Role.CORE
        not in (groups[g] for g in (Group.MEAT, Group.FISH_SEAFOOD, Group.DAIRY))
        or not (_CIGAR.search(line.name) or _CIGAR.match(line.description.strip()))
        or _has(record, "in_bread")
        or _STARCH_OR_SUGAR.search(line.text)
        or _ANOTHER_STARCH.search(_SEAFOOD.sub("", line.text))
    ):
        return record
    fixed = _facts(record, add=("coated", "keto_core"), drop=("carb_body",))
    flags = [f for f in record["carb_flags"] if f != "check_coating"]
    return {**fixed, "carb_flags": flags, "carb_load": "moderate"}


def _shell_of_dough(record: _Record, line: MenuLine) -> _Record:
    """A shell of dough that the diner bites through is a high load (3.2)."""
    if (
        record["item_type"] != "dish"
        or record["carb_load"] != "moderate"
        or record["groups"][Group.GRAINS] != Role.CORE
        or Use.IS not in uses(line.name, _DUMPLING)
        or _SOUP.search(line.text)
    ):
        return record
    fixed = _facts(record, add=("carb_body",), drop=("keto_core", "coated"))
    return {**fixed, "carb_load": "high"}


_CREAM: Final = re.compile(
    r"שמנת(?! חמוצה)|אלפרדו|רוזה|(?<!sour )cream(?! cheese)|alfredo", re.IGNORECASE
)
_PASTA: Final[Words] = (
    "פסטה|פסטות|לינגוויני|ספגטי|פטוצ'יני|פנה|רביולי|ניוקי|טורטליני|ריגטוני|פפרדלה"
    "|טליאטלה|ריזוטו",
    "pastas?|linguine|spaghetti|fettuccine|penne|ravioli|gnocchi|tortellini|rigatoni"
    "|pappardelle|tagliatelle|risotto",
)


def _cream_of_a_pasta(record: _Record, line: MenuLine) -> _Record:
    """The cream of a pasta is its sauce, and the pasta is cooked in it
    (section 5), unless the menu gives a choice of sauces."""
    if (
        record["groups"][Group.DAIRY] != Role.REMOVABLE
        or not _has(record, "carb_body")
        or not _CREAM.search(_shown_by(record, Group.DAIRY))
        or not find(*_PASTA).search(f"{line.name}\n{line.category}")
        or line.options
        or _OR.search(line.text)
        or NOT_THE_DISH.search(line.text)
    ):
        return record
    return _put(record, {Group.DAIRY: Role.CORE})


_NEVER_SWEETENED: Final = re.compile(
    r"\W*(?:סלט )?(?:מטבוחה|עגבניות|רוטב עגבניות|שקשוקה|חמוצים|מרינדה|matbucha"
    r"|tomato(?:es| sauce)|shakshuka|pickles|marinade)\W*",
    re.IGNORECASE,
)
_SWEETENED: Final = re.compile(
    r"רוטב(?! עגבניות)|רטבים|גלייז|זיגוג|ויניגרט|מתוק|סוכר|דבש|סילאן|מייפל|ריבת"
    r"|sauce|dressing|glaze|sweet|sugar|honey|syrup|\bjam\b",
    re.IGNORECASE,
)


def _no_sugar_to_ask_about(record: _Record, line: MenuLine) -> _Record:
    """A tomato sauce, pickles and a marinade are never asked about (4.11, the
    owner's decision 10), where no other sauce and no sweet word is."""
    if (
        record["groups"][Group.ADDED_SUGAR] != Role.POSSIBLE
        or not _NEVER_SWEETENED.fullmatch(_shown_by(record, Group.ADDED_SUGAR))
        or _SWEETENED.search(re.sub(r"(?i)tomato sauce", "", line.text))
    ):
        return record
    flags = [f for f in record["carb_flags"] if f != "check_sugar_or_starch"]
    return {**_put(record, {Group.ADDED_SUGAR: Role.NONE}), "carb_flags": flags}


# --- Milk and cheese that can go ---------------------------------------------------

_COFFEE: Final[Words] = (
    "קפה|נס|נס קפה|הפוך|קפוצ'ינו|לאטה|אספרסו|מקיאטו|קורטדו|פלאט וויט|אמריקנו",
    "coffee|cappuccinos?|lattes?|espresso|macchiatos?|cortados?|flat whites?"
    "|americano|nescafe",
)
_MADE_AHEAD: Final = re.compile(
    r"ברד|אייס|מוקה|שייק|צ['’׳]?אי|מאצ['’׳]?ה|מרוכז|אבקת|בקבוק|פחית"
    r"|\bice coffee|frapp|blended|\bshakes?\b|slush|granita|moch?a|chai|matcha"
    r"|condensed|powder|bottle|\bcan\b|affogato|irish",
    re.IGNORECASE,
)
"""A coffee whose milk is mixed in before the order, and drinks that are no
coffee with milk."""
_PLAIN_MILK: Final = re.compile(
    r"(?<![א-ת])[ושהבכלמ]{0,3}חלב(?![א-ת])|\b(?:milk|lattes?|cappuccinos?)\b",
    re.IGNORECASE,
)


def _milk_of_a_coffee(record: _Record, line: MenuLine) -> _Record:
    """Every place that makes coffee has another milk (section 6, question 5)."""
    if (
        record["item_type"] != "drink"
        or record["groups"][Group.DAIRY] != Role.CORE
        or not find(*_COFFEE).search(line.name)
        or _MADE_AHEAD.search(line.text)
        or _MILK.search(
            _PLAIN_MILK.sub("", f"{line.text} {_shown_by(record, Group.DAIRY)}")
        )
    ):
        return record
    return _put(record, {Group.DAIRY: Role.REMOVABLE})


_WITH_CHEESE: Final = re.compile(
    r"^(?P<base>[^,(|/]*?)\s(?:עם|with)\s(?P<tail>[^|/]*)$", re.IGNORECASE
)
_BUILT_ON_CHEESE: Final = re.compile(
    r"פיצ|טוסט|לחם|כריך|סנדו|בייגל|באגט|פיתה|לאפה|פוקצ|טורטי|קסדי|בורק|חצ['’׳]?אפ"
    r"|חצ['’׳]?פור|קיש|פשטיד|פאי|מאפה|לזני|רביולי|טורטל|ניוקי|פסטה|ספגטי|פנה|ריזוטו"
    r"|מק(?:רוני)? |גרטן|קרפ|פנקייק|בלינצ|מלאווח|מלוואח|ג['’׳]?חנון|סמבוס|סיגר|מרק|עוג"
    r"|קינוח|פונדו|ממולא|במילוי|מוקר|מותכ|אפוי|בתנור|רוטב|חביתה|חביתת|אומלט"
    r"|pizza|toast|bread|sandwich|bagel|baguette|pita|laffa|focaccia|tortilla|wrap"
    r"|quesad|burek|bourek|khach|hachap|quiche|\bpies?\b|pastr|lasagn|ravioli"
    r"|tortell|gnocchi|pasta|spaghetti|penne|macaroni|\bmac\b|risotto|gratin|cr[eê]pe"
    r"|pancake|blintz|soup|cake|dessert|fondue|stuffed|filled|baked|melt|sauce"
    r"|casserole|omelet",
    re.IGNORECASE,
)
"""What cheese is baked, melted or cooked into, whatever joins the two words."""


def _with_cheese(record: _Record, line: MenuLine) -> _Record:
    """The cheese that a name adds after "with" lies on top, and can be left
    (section 6): "polenta with cheese". The cheese must be all the dairy there
    is, and the dish no pizza, pastry or pasta, which hold theirs."""
    named = _WITH_CHEESE.match(line.name.strip())
    if (
        record["item_type"] != "dish"
        or record["groups"][Group.DAIRY] != Role.CORE
        or named is None
        or not _CHEESE.search(named["tail"])
        or _BUILT_ON_CHEESE.search(line.text)
        or (_TOMATO.search(named["base"]) and _FRESH.search(named["tail"]))
    ):
        return record
    said = re.findall(r"[^\W\d_]+", _shown_by(record, Group.DAIRY))
    rest = _CHEESE_WORD.sub("", f"{line.text} {' '.join(said)}")
    if not said or _MILK.search(rest) or any(w not in named["tail"] for w in said):
        return record
    return _put(record, {Group.DAIRY: Role.REMOVABLE})


_TOMATO: Final = re.compile(r"עגבני|tomato", re.IGNORECASE)
_FRESH: Final = re.compile(r"מוצרלה|בורטה|mozzarella|burrata", re.IGNORECASE)
"""A caprese: without its cheese no dish is left (section 6)."""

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
_CHEESE_WORD: Final = re.compile(
    rf"[ושהבכלמ]{{0,3}}(?:{_CHEESE.pattern})(?:\w*)", re.IGNORECASE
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
        level == "low"
        and groups[Group.EGG] != Role.NONE
        and Use.IS in uses(line.name, ("סביח", "sabich"))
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
    r"|קיים|קיימת|זמין|יש(?= גם))"
    r"(?:\s+(?:גם|להכין|להכנה|הכנה|לקבל|להזמין|להפוך|את|המנה|מנה|למנה|כמנה|כ|ב"
    r"|אותה|אותו|[בל]?גרס[הת]|באופן|לאופציה))*"
    r"\s+[בלכ]?ה?טבעוני(?:ת)?(?![א-ת])(?!\s+(?:ל|של|ב))"
    r"|\bvegan (?:option|version)(?: is)? (?:available|possible|on request)"
    r"|\bvegan (?:option|version)\b(?!\s+of the)|\bvegan (?:up)?on request\b"
    r"|\b(?:can be (?:made |served )?|available )(?:as )?vegan\b",
    re.IGNORECASE,
)
"""An offer of the whole dish vegan, not of a vegan cheese or sauce in it."""
_OF_ANOTHER_COURSE: Final = re.compile(
    r"(?<![א-ת])ל?(?:קינוח|תוספת|תוספות)(?![א-ת])|\b(?:for|as) (?:the |a )?(?:dessert"
    r"|side|sides|starter|kids)|\bdessert\s*:",
    re.IGNORECASE,
)
"""A sentence that offers a vegan dessert or side, and not this dish."""


def _is_made_vegan_too(text: str) -> bool:
    return any(
        _VEGAN_OFFER.search(sentence) and not _OF_ANOTHER_COURSE.search(sentence)
        for sentence in re.split(r"[.\n]", text)
    )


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
    if _is_made_vegan_too(line.text):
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
    fixed, line = dict(record), line.heard()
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
            _named_animal,
            _no_danish_after_all,
            _no_sugar_to_ask_about,
            _seafood_is_shellfish,
            _flour_of_fries,
            _unnamed_coating,
            _one_thin_sheet,
            _shell_of_dough,
            _cream_of_a_pasta,
            _milk_of_a_coffee,
            _with_cheese,
            _wheat_is_a_question,
            _no_dairy_after_all,
            _starch_agrees,
        ),
    )


def after_the_table(record: Mapping[str, Any], line: MenuLine) -> _Record:
    """The same for what the table added, and for what rests on the whole
    record."""
    return _taken(record, line, (_trust_keto, _protein, _vegan_version, _mark_answers))
