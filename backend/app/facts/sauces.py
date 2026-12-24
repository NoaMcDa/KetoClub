"""Which sauces are asked about sugar (D97).

One idea carries the lists. **A sauce that is sour or salty needs something sweet for
balance, so it is asked about. A sauce of fat, milk, egg, herbs or ground seeds does
not.** A sauce that is sweet by nature (:data:`app.facts.dish_table.SWEETER`) counts as
written, as before.

A mixed Asian sauce, coleslaw and a red wine sauce are rows of
:mod:`app.facts.dish_table`. The steps here are for what one row cannot say:

* **A sour dressing on a leaf salad** (:func:`_dressing_of_a_leaf_salad`): it needs both
  the dressing and the leaves. Lemon and oil on chopped vegetables is not one.
* **Beef cooked slowly in a sauce, or in red wine** (:func:`_beef_in_a_sauce`): it needs
  the cut and how it is cooked. An asado from the grill is not one.
* **A question that is taken back** (:func:`_needs_no_sugar`): one that rests only on a
  sauce of the second kind. It needs the reader's own words for the sugar to name such
  a food and nothing else, and the rest of the menu line to name no sauce or sweet
  food that could hold it. Only a question goes: sugar that the reader found stays.

**These questions are about a spoon in a pan.** They raise no carb flag, no carb fact
and no carb load, so keto and low carb answer as before. Honey is never guessed.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Mapping
from typing import Any, Final

from app.facts.by_kind import is_a_dessert
from app.facts.dish_table import SWEETER
from app.facts.edits import Record, has, put, shown_by, taken
from app.facts.menu_words import (
    PHRASES,
    MenuLine,
    Words,
    anywhere,
    find,
    ruled_out,
    sold_as_keto,
)
from app.facts.names import Group, Role

LOGIC_VERSION: Final = 1
"""Raise it when the code here says something else of the same dish with the
same word lists (:data:`app.facts.reading.READING_FINGERPRINT`)."""

_FOOD: Final = ("dish", "deal", "dip")
_SWEETER: Final = anywhere(SWEETER)


def _asked(record: Record, line: MenuLine, word: str) -> Record:
    """``record`` with a question about sugar, shown by ``word``."""
    if (
        Group.ADDED_SUGAR in ruled_out(line.name, line.description, line.category)
        or _SWEETER.search(line.text)
        or sold_as_keto(line)
    ):
        return record
    fixed = {**put(record, {Group.ADDED_SUGAR: Role.POSSIBLE}), "sugar_kind": "other"}
    fixed["evidence"] = {**fixed.get("evidence", {}), Group.ADDED_SUGAR.value: word}
    return fixed


def _open(record: Record) -> bool:
    """Whether nothing is known yet of sugar in this food."""
    groups = record["groups"]
    return (
        record["item_type"] in _FOOD
        and groups[Group.ADDED_SUGAR] == Role.NONE
        and groups[Group.HONEY] in (Role.NONE, Role.POSSIBLE)
    )


def _word(hit: re.Match[str]) -> str:
    return re.sub(r"\s+", " ", hit[0]).strip()[:60]


# --- A sour dressing on a leaf salad ------------------------------------------------

_SALAD: Final[Words] = (
    "סלט|סלטים|סלטי|סלטון|אינסלטה",
    "salads?|insalat[ae]|ensaladas?",
)
_LEAVES: Final[Words] = (
    "חסה|חסות|לבבות חסה|עלים|עלי (?:בייבי|חסה|רוקט|תרד|קייל|ארוגולה)|בייבי עלים"
    "|סלט ירוק|מיקס ירוקים|סלט ירוקים|רוקט|ארוגולה|אורוגולה|קייל|אנדיב|רדיקיו"
    "|לאליק|סלנובה",
    "lettuces?|greens|green salads?|leaf salads?|leaves|arugula|rocket|kale|endives?"
    "|radicchio|romaine|mesclun|frisee|little gem",
)
_NOT_LEAVES: Final = re.compile(
    r"\b(?:vine|grape|mint|basil|bay|lime|curry|coriander|cilantro|parsley|aromatic"
    r"|herb|banana|cabbage) leaves\b|\b(?:collard|micro)[ \-]?greens\b"
    r"|(?<![א-ת])עלים (?:ארומטיים|מטוגנים)",
    re.IGNORECASE,
)
"""Herbs and wrappers. "עלי בזיליקום" is no leaf of :data:`_LEAVES` as it is."""
_VINAIGRETTE: Final = r"וו?יי?ני?י?גרי?י?ט"
_SOUR: Final = (
    "(?:לימון|לימוני|ליים|הדרים|תפוזים|תפוז|אשכולית|יוזו|חרדל|חומץ|בלסמי|בלסמיק"
    "|שמפניה|שרי)",
    "(?:lemon|lime|citrus|orange|grapefruit|yuzu|mustard|dijon|vinegar|balsamic"
    "|sherry|champagne)",
)
_OIL: Final = ("שמן(?: ה)?(?: ?זית)", "olive oil")
_SOUR_DRESSING: Final = re.compile(
    rf"(?<![א-ת])[ובה]{{0,2}}(?:{_VINAIGRETTE})(?![א-ת])|\bvinaigrette"
    rf"|(?<![א-ת])[ובה]{{0,2}}(?:רוטב|תיבול|תחמיץ) (?:[א-ת'׳]+ )?ו?{_SOUR[0]}(?![א-ת])"
    rf"|(?<![א-ת])[ובה]{{0,2}}חומץ(?![א-ת])"
    rf"|\b{_SOUR[1]}(?: (?:and|&|[a-z]+))? (?:[a-z]+ )?dressing\b"
    rf"|\bdressing of (?:[a-z]+ )?{_SOUR[1]}\b|\b(?:wine|cider|sherry|rice) vinegar\b"
    rf"|(?<![א-ת])[ובה]{{0,2}}{_OIL[0]} ו?ה?בלסמי|\b{_OIL[1]} (?:and|&) balsamic\b",
    re.IGNORECASE,
)
_LEMON_AND_OIL: Final = re.compile(
    rf"{_OIL[0]}(?:,? ו|, | )?(?:מיץ )?לימו(?:ן|ני)(?![א-ת])"
    rf"|(?<![א-ת])[ובה]{{0,2}}(?:מיץ )?לימון(?: ו|, ?ו?){_OIL[0]}"
    rf"|\b{_OIL[1]}(?:,? (?:and|&)|,)? (?:fresh )?lemon\b(?! dressing)"
    rf"|\blemon(?: juice)?(?:,? (?:and|&)|,)? {_OIL[1]}\b",
    re.IGNORECASE,
)
_CHOPPED: Final = anywhere(
    "קצוץ|קצוצים|קצוצות|ישראלי|ערבי|שקרוף|שירזי|יווני|chopped|israeli|arab|shirazi"
    "|greek"
)
_FATTY: Final = anywhere(
    "קיסר|סיזר|שמנת|קרמי|קרמית|מיונז|איולי|טחינה|יוגורט|לבנה|ראנץ'|פסטו|גבינה|גבינות"
    "|caesar|cream|creamy|mayo|mayonnaise|aioli|tahini|yogh?urt|ranch|pesto|cheese"
)
"""A dressing of fat, milk, egg or seeds. Its lemon or mustard is only a taste."""


def _has_leaves(text: str) -> bool:
    return find(*_LEAVES).search(_NOT_LEAVES.sub(" ", text)) is not None


def _is_a_leaf_salad(record: Record, line: MenuLine) -> bool:
    """Whether the dish itself is a salad that has leaves in it."""
    if has(record, "in_bread", "carb_body") or not _has_leaves(line.text):
        return False
    first = PHRASES.split(line.description.strip())[0]
    return (
        find(*_SALAD).search(f"{line.name}\n{line.category}") is not None
        or _has_leaves(line.name)
        or _has_leaves(first)
    )


def _dressing_in(phrase: str) -> re.Match[str] | None:
    """The sour dressing that a phrase names, and that is not a creamy one."""
    hit = _SOUR_DRESSING.search(phrase)
    if hit is None or re.search(rf"{_VINAIGRETTE}|vinaigrette", hit[0], re.IGNORECASE):
        return hit
    return None if _FATTY.search(phrase) else hit


def _dressing_of_a_leaf_salad(record: Record, line: MenuLine) -> Record:
    """A vinaigrette, or another dressing of vinegar, lemon, citrus or mustard, on a
    salad of leaves: the dish itself, or one beside it that the same words name."""
    if not _open(record):
        return record
    phrases = [p for p in PHRASES.split(line.text) if p.strip()]
    itself = _is_a_leaf_salad(record, line)
    for phrase in phrases:
        hit = _dressing_in(phrase)
        beside = find(*_SALAD).search(phrase) and _has_leaves(phrase)
        if hit and (itself or beside):
            return _asked(record, line, _word(hit))
    hit = _LEMON_AND_OIL.search(line.text)
    if hit and itself and not _CHOPPED.search(line.text):
        return _asked(record, line, _word(hit))
    return record


# --- Beef in a sauce ----------------------------------------------------------------

_BRAISED_CUT: Final[Words] = (
    "בריסקט|שורט ריבס|שורט ריב|שפונדרה|פוט רוסט|צלי (?:בקר|כתף|עגל|של סבתא)",
    "briskets?|short ribs?|pot roast",
)
"""Cuts and dishes that a kitchen always cooks for hours."""
_ASADO: Final[Words] = ("אסאדו|אסדו", "asado")
_BEEF: Final[Words] = (
    f"{_BRAISED_CUT[0]}|{_ASADO[0]}|בקר|שריר|אוסובוקו|אוסו בוקו|עגל|לחי|לחיים|לחיי"
    "|סינטה|פילה בקר|אנטריקוט|אנטרקוט|סטייק",
    f"{_BRAISED_CUT[1]}|{_ASADO[1]}|beef|veal|osso ?buco|ox ?tail|chuck|steak|sirloin"
    "|entrec[oô]te|cheeks?",
)
_MEAT: Final[Words] = ("בשר", "meat")
_ANOTHER_ANIMAL: Final = anywhere(
    "כבש|טלה|עוף|פרגית|פרגיות|הודו|ברווז|חזיר|דג|דגים|lamb|mutton|chicken|turkey|duck"
    "|pork|fish"
)
_SLOWLY: Final = re.compile(
    r"בישול (?:ארוך|איטי)|מבושלת? (?:לאט|ארוכות)|בבישול של"
    r"|(?:תבשיל|קדר[הת]|קדיר[הת]|נזיד) (?:של )?ה?(?:בשר|בקר|שריר|לחי)"
    r"|\bslow(?:ly)?[ \-](?:cooked|braised|roasted)|\bbrais|\b(?:beef|meat) stew\b"
    r"|\bstewed\b",
    re.IGNORECASE,
)
_FOR_HOURS: Final = re.compile(
    r"מפורק|מפורקות|פולד|נימוח|מתפרק|(?:במשך|של|כמה|\d+) שעות|כל הלילה|לילה שלם"
    r"|בתנור|\bpulled\b|\bshredded\b|\b(?:\d+|for|many)[ \-]?hours?\b|\bovernight\b"
    r"|\bfall(?:s|ing)?[ \-](?:apart|off)|\boven\b",
    re.IGNORECASE,
)
_IN_SAUCE: Final = re.compile(
    r"(?<![א-ת])ב(?:רוטב|ציר)(?![א-ת])"
    r"|\bin (?:[a-z]+ ){0,4}(?:sauce|gravy|jus|stock|broth)\b",
    re.IGNORECASE,
)
_SMOKED_OR_CURED: Final = re.compile(
    r"מעושנ|מעושן|עישון|כבוש|פסטרמ|קורנדביף|smok|corned|cured|pastrami", re.IGNORECASE
)
_GRILLED_OR_MINCED: Final = re.compile(
    r"על האש|גריל|פחמים|גחלים|ג['’׳]וספר|צרוב|שיפוד|המבורגר|בורגר|קציצ|קבב|טחון"
    r"|grill|charcoal|embers|josper|seared|skewer|burger|patt(?:y|ies)|meatball|kebab"
    r"|minced|ground|blend",
    re.IGNORECASE,
)
_IN_RED_WINE: Final = re.compile(
    r"(?<![א-ת])(?:ביין|ב?רוטב יין)(?: אדום|(?! לבן))(?![א-ת])"
    r"|\bin (?:a )?(?:red )?wine\b(?! vinegar)",
    re.IGNORECASE,
)
_RED_WINE: Final = re.compile(
    r"(?<![א-ת])יין אדום(?![א-ת])|\bred wine\b(?! vin)", re.IGNORECASE
)
_A_GLASS: Final = re.compile(
    r"כוס|בקבוק|קראף|מומלץ עם|glass|bottle|carafe|pair", re.IGNORECASE
)
_IN_A_PASTA: Final = anywhere(
    "עגבניות|בולונז|פסטה|ספגטי|לזניה|פפרדלה|tomato(?:es)?|bolognes[ea]|ragu|pasta"
    "|spaghetti|lasagn[ae]|pappardelle"
)
"""A little wine in a tomato sauce is no wine sauce."""


def _near(line: MenuLine, words: Words) -> str:
    """The phrases that name one of ``words``. When the dish is named for it, also
    the one that opens the description."""
    named = [p for p in PHRASES.split(line.text) if find(*words).search(p)]
    if find(*words).search(line.name):
        named.append(PHRASES.split(line.description.strip())[0])
    return "\n".join(named)


def _cooked_slowly(line: MenuLine) -> re.Match[str] | None:
    """The cut, when the words say that it is cooked slowly, or when the cut has no
    other way. The word for slow cooking, when the beef is of no such cut."""
    text = line.text
    slowly = _SLOWLY.search(text)
    for words in (_BRAISED_CUT, _ASADO):
        hit = find(*words).search(text)
        if hit is None:
            continue
        near = _near(line, words)
        for_hours = _FOR_HOURS.search(text)
        if _SMOKED_OR_CURED.search(near):
            told = slowly or _IN_SAUCE.search(near)
        elif _GRILLED_OR_MINCED.search(near):
            told = slowly or for_hours
        else:
            told = slowly or for_hours or _IN_SAUCE.search(near)
            if words is _BRAISED_CUT:
                told = told or hit
        if told:
            return hit
    if slowly is None or _GRILLED_OR_MINCED.search(line.name):
        return None
    beef = find(*_BEEF).search(text)
    meat = find(*_MEAT).search(text)
    return slowly if beef or (meat and not _ANOTHER_ANIMAL.search(text)) else None


def _in_red_wine(line: MenuLine, *, alone: bool) -> re.Match[str] | None:
    """The red wine that the beef is cooked in. ``alone``: the description may also
    list it among the ingredients."""
    hit = _IN_RED_WINE.search(line.text)
    if hit is None and alone:
        hit = _RED_WINE.search(line.description)
    if (
        hit is None
        or not find(*_BEEF).search(line.name)
        or _A_GLASS.search(line.text)
        or _GRILLED_OR_MINCED.search(line.name)
        or _IN_A_PASTA.search(line.text)
    ):
        return None
    return hit


def _beef_in_a_sauce(record: Record, line: MenuLine) -> Record:
    """Beef that is cooked slowly, or cooked in red wine."""
    meat = record["groups"][Group.MEAT] in (Role.CORE, Role.REMOVABLE)
    if not meat or not _open(record):
        return record
    hit = _cooked_slowly(line) or _in_red_wine(
        line, alone=record["item_type"] == "dish"
    )
    return _asked(record, line, _word(hit)) if hit else record


# --- Sauces that need no sugar ------------------------------------------------------

_NEVER: Final[Words] = (
    "שמנת|שמנת חמוצה|פטריות|שמפיניון|פטריות יער|כמהין|(?<=רוטב\\s)פלפל(?: שחור| ירוק)?"
    "|חמאה|חמאת (?:שום|לימון|מרווה|עשבים|עשבי תיבול)|גבינה|גבינות|גבינת [א-ת]+|פרמזן"
    "|מוצרלה|פטה|רוקפור|גורגונזולה|צ'דר|בשמל|אלפרדו|רוזה|הולנדז|הולנדייז|בארנז|ברנז"
    "|בר בלאן|מיונז|איולי|קיסר|סיזר|פסטו|טחינה|יוגורט|צזיקי|צ'זיקי|לבנה|לאבנה"
    "|גוואקמולי|צ'ימיצ'ורי|יין לבן|בצל מקורמל|בצלים מקורמלים"
    "|(?:בצלי )?שאלוט מקורמל(?:ים)?|רוטב עגבניות|עגבניות|פומודורו|מרינרה|ארביאטה"
    "|שקשוקה|מטבוחה|חריימה|מרינדה|סויה|לחם|לחמים|לחמניה|לחמנייה|לחמניות|פיתה|פיתות"
    "|באגט|טוסט|פוקצ'ה|פוקאצ'ה|ג'בטה|חמוצים|מלפפון חמוץ|מלפפונים חמוצים|בצל כבוש"
    "|כרוב כבוש|קורנישונים",
    "(?<!ice\\s)(?<!ice-)(?<!whipped\\s)(?<!pastry\\s)cream|creamy|mushrooms?"
    "|truffles?|peppercorns?|pepper(?= sauce)"
    "|(?<!peanut\\s)(?<!almond\\s)(?<!nut\\s)butter"
    "|cheeses?|parmesan|mozzarella|feta|cheddar|gorgonzola|roquefort|b[eé]chamel"
    "|alfredo|ros[eé](?= sauce)|hollandaise|b[eé]arnaise|beurre blanc|mayo|mayonnaise"
    "|aioli|caesar|pesto|tahini|yogh?urt|tzatziki|labneh|guacamole|chimichurri"
    "|white wine|caramelis?z?ed (?:red )?(?:onions?|shallots?)|tomato(?:es)?"
    "|pomodoro|marinara|arr?abb?iata|shakshou?ka|matbucha|chrai?me|hraime|marinade|marinated|soy|bread"
    "|buns?|pitas?|baguette|toast|focaccia|ciabatta|pickles?|pickled [a-z]+|gherkins?",
)
"""Foods of fat, milk, egg, herbs or seeds; a tomato sauce, a marinade, plain soy sauce,
bread and pickles (the owner's decision 10)."""
_PLAIN: Final[Words] = (
    "שום|בצל|עשבי תיבול|עשבים|עירית|שמיר|פטרוזיליה|בזיליקום|לבן|לבנה|שחור|ירוק|ביתי"
    "|ביתית|טרי|טרייה|קלאסי|חריף|חריפה|פיקנטי|פיקנטית|עשיר|של|עם|על|קצת|סלט",
    "garlic|herbs?|herbed|chives|dill|parsley|basil|white|black|green|homemade|fresh"
    "|classic|spicy|rich|house made|salads?|with|and|a|the|of|our|in",
)
"""What may stand beside such a food in the name of its sauce."""
_LETTER: Final = "[א-תA-Za-z]"


def _joined(words: str) -> str:
    return words.replace("'", "['’׳]?").replace(" ", r"[\s\-]+")


_A_NEVER: Final = (
    rf"(?<!{_LETTER})(?:[ושהבכלמ]{{0,2}}(?:{_joined(_NEVER[0])})"
    rf"|(?:{_joined(_NEVER[1])}))(?!{_LETTER})"
)
_A_PLAIN: Final = (
    rf"(?<!{_LETTER})(?:[ושהבכלמ]{{0,2}}(?:{_joined(_PLAIN[0])})"
    rf"|(?:{_joined(_PLAIN[1])}))(?!{_LETTER})"
)
_NEEDS_NO_SUGAR: Final = re.compile(
    rf"(?:(?<![א-ת])[ובה]{{0,2}}(?:רוטב|קרם)\s+)?(?:{_A_PLAIN}\s+)*{_A_NEVER}"
    rf"(?:(?:\s+|\s*&\s*)(?:{_A_NEVER}|{_A_PLAIN}))*"
    r"(?:\s+(?:sauce|dressing|dip|spread)(?![A-Za-z]))?",
    re.IGNORECASE,
)
"""Such a food with the words of its sauce: "ברוטב שמנת ופטריות", "creamy garlic
sauce"."""
_COULD_HOLD_IT: Final = re.compile(
    r"רוטב|רטבים|רוטבי|מטבל|ויניגרט|וינגרט|וינייגרט|גלייז|זיגוג|מזוגג|מתוק|מתקתק|סוכר"
    r"|דבש|סילאן|מייפל|סירופ|ריבה|ריבת|קרמל|מקורמל|צ['’׳]?אטני|טריאקי|הויסין|ברביקיו"
    r"|קטשופ|תמרים|חמוציות|רימונים|צימוקים|שוקולד|בננה|קולסלאו|אסיי?את|תאילנד|קוריא"
    r"|יפני|סיני|מוקפץ|סושי|פונזו|צדפות|מירין|יין אדום|בלסמי|נקניק|גרנולה|חלה(?![א-ת])"
    r"|בריוש|sauce|dressing|\bdips?\b|vinaigrette|glaze|sweet|sugar|honey|silan|maple"
    r"|syrup|\bjam\b|caramel|candied|chutney|teriyaki|hoisin|barbecue|bbq|ketchup"
    r"|\bdates?\b|cranberr|pomegranate|raisin|chocolate|banana|ginger|slaw|asian|thai"
    r"|korean|japanese|chinese|stir[ \-]fr|sushi|ponzu|oyster|mirin|red wine|balsamic"
    r"|sausage|granola|challah|brioche|relish|sriracha",
    re.IGNORECASE,
)
"""What is left in the menu line, once those foods are read out of it, and could be
where the sugar is."""
_NOT_SUGAR: Final = re.compile(
    r"פלפל(?:ים)? (?:אדום |אדומים )?מתוק(?:ים)?|פפריקה מתוקה|תפוחי? אדמה מתוק(?:ים)?"
    r"|תירס מתוק|sweet (?:red )?(?:peppers?|paprika|potato(?:es)?|corn|onions?)"
    r"|(?:ללא|בלי)(?: תוספת)? סוכר|(?:no|without)(?: added)? sugar|sugar[ \-]free",
    re.IGNORECASE,
)
_COOKED_IN_SOY: Final = re.compile(
    r"(?<![א-ת])ו?ברוטב ה?סויה|\bin (?:a |our )?(?:[a-z]+ )?soy sauce\b", re.IGNORECASE
)
"""Soy sauce that food is cooked in is most often a mixed one. Beside the food it is
plain."""
_WORDS: Final = re.compile(r"[^\W\d_]{2,}")


def _needs_no_sugar(record: Record, line: MenuLine) -> Record:
    """A question about sugar that only a sauce of fat, milk, egg, herbs or seeds
    raised, or another food of :data:`_NEVER`."""
    said = shown_by(record, Group.ADDED_SUGAR).replace("\n", " ")
    if (
        record["item_type"] not in _FOOD
        or record["groups"][Group.ADDED_SUGAR] != Role.POSSIBLE
        or not said
        or is_a_dessert(record, line)
        or _COOKED_IN_SOY.search(line.text)
    ):
        return record
    leaves = _is_a_leaf_salad(record, line) and not _CHOPPED.search(line.text)

    def less(text: str) -> str:
        """``text`` without the foods that need no sugar."""
        if not leaves:
            text = _LEMON_AND_OIL.sub(" ", text)
        return _NEEDS_NO_SUGAR.sub(" ", _NOT_SUGAR.sub(" ", text))

    everything = "\n".join((line.text, *line.options))
    left = less(everything)
    if left == everything or _COULD_HOLD_IT.search(f"{left}\n{line.category}"):
        return record
    meant = _WORDS.findall(re.sub(_A_PLAIN, " ", less(said), flags=re.IGNORECASE))
    # A word of the evidence may be half of such a food: "מקורמל" of the onion.
    if any(word in left or word not in everything for word in meant):
        return record
    return put(record, {Group.ADDED_SUGAR: Role.NONE})


# --- Order --------------------------------------------------------------------------


def before_the_table(record: Mapping[str, Any], line: MenuLine) -> Record:
    """``record`` without the questions about sugar that a rich sauce raised, and with
    those of a sour or a slowly cooked one. A new object; ``record`` is not changed."""
    return taken(
        record, line, (_needs_no_sugar, _dressing_of_a_leaf_salad, _beef_in_a_sauce)
    )
