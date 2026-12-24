"""What the kind of a dish settles, by four answers of the owner (D96).

A model reads a dish and at times weighs its parts another way than she does.
What a dish usually hides is a row of :mod:`app.facts.dish_table`. The steps
here are for what a row cannot say:

* **Cheese and egg are protein when they are a main part**
  (:func:`_cheese_or_egg`): a cheese toast, a quiche, an egg salad. Some Parmesan
  over a salad is not. A level is only raised, and a dessert stays low.
* **A starter that is not judged for protein** (:func:`_not_judged`): a dip, olives,
  nuts, cooked vegetables and a plain hummus under a heading of starters become a
  ``dip``. The same hummus under another heading, or with a topping, is a dish.
* **Milk that is usual and not written** (:func:`_only_a_guess`,
  :func:`_usual_milk`): a malabi, a hot chocolate, an iced coffee and a chocolate
  dessert are a question about milk. A model that is sure of it, and shows no word
  for it, is asked too.
* **A pizza named for its meat or its fish** (:func:`_named_for_its_meat`) does not
  exist without it.
* **Dips beside bread that the menu does not name** (:func:`_dips_with_bread`) are a
  question about milk, and none about sugar.
* **A patty of plants in a bun** (:func:`_plant_patty_in_a_bun`) does not fit keto: what
  the patty is made of is not written (unit row 53).

**Four steps take a caution away.** A guessed ``core`` milk becomes a question only
when no word of dairy stands anywhere in the dish. A question about milk goes when
the dish is made with a plant's milk, or is a black coffee. A question about sugar
goes from a black iced coffee and from unnamed dips beside bread, when no other word
of the menu is sweet.

:func:`before_the_table` runs first of all the steps, so that the offer of a vegan
version is still read after it. :func:`after_the_table` runs last. A step whose
record is not valid is not taken (:func:`app.facts.edits.taken`). No page was opened
for the lists: they are kitchen knowledge.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Mapping
from typing import Any, Final

from app.facts.edits import Record, has, put, shown_by, taken
from app.facts.menu_says import MILK, OR, SPRINKLED, SWEETENED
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
from app.facts.names import Bread, Group, Role
from app.facts.rulings import STARTER

LOGIC_VERSION: Final = 2
"""Raise it when the code here says something else of the same dish with the
same word lists (:data:`app.facts.reading.READING_FINGERPRINT`)."""

_WRITTEN: Final = (Role.CORE, Role.REMOVABLE)
_PIZZA: Final[Words] = ("פיצה|פיצת|פיצות|פיצטה", "pizzas?|pizzettas?")


def _word(words: Words, text: str) -> str:
    """The first of ``words`` that ``text`` has, or nothing."""
    hit = find(*words).search(text)
    return (hit["he"] or hit["en"]) if hit else ""


def _off(line: MenuLine) -> frozenset[Group]:
    return ruled_out(line.name, line.description, line.category)


# --- Cheese and egg as a main part ---------------------------------------------------

_CHEESES: Final[Words] = (
    "גבינה|גבינת|גבינות|פטה(?! כבד)|בולגרית|צפתית|חלומי|מוצרלה|בורטה|סטרצ'טלה"
    "|סטראצ'טלה|קממבר|ברי|רוקפור|גורגונזולה|צ'דר|גאודה|קשקבל|אמנטל|גרוייר"
    "|פרובולונה|ריקוטה|קוטג'|פניר|מנצ'גו|לאבנה|לבנה|צהובה|צ'יז",
    "chees(?:e|es|y)|feta|halloumi|haloumi|mozzarella|burrata|stracciatella"
    "|camembert|brie|roquefort|gorgonzola|cheddar|gouda|kashkaval|emmental|gruy[eè]re"
    "|provolone|ricotta|cottage|paneer|manchego|labneh?|labaneh?",
)
"""Cheeses that a dish is built on. Parmesan and pecorino are left out: they are
grated over it."""
_FIRM_CHEESE: Final[Words] = (
    "חלומי|מוצרלה|בורטה|קממבר|ברי|(?:פלטת|מגש|מבחר) (?:ה)?גבינות|סגנקי|סאגאנקי",
    "halloumi|haloumi|mozzarella|burrata|camembert|brie|saganaki"
    "|cheese (?:plate|platter|board|selection)",
)
"""Cheese that is eaten with a fork, and is no dip."""
_ON_ITS_CHEESE: Final[Words] = (
    "טוסט|טוסטים|כריך|סנדוויץ'|בייגל|באגט|פוקצ'ה|פוקאצ'ה|לחם|קסדייה|קסדיה|קאסדייה"
    "|בורקס|בורקסים|בורקיטס|חצ'פורי|חאצ'פורי|קיש|פשטידה|פשטידת|לזניה|לזניית|רביולי"
    "|טורטליני|טורטלוני|קנלוני|קלצונה|מאפה|סמבוסק|מלאווח|מלוואח|פיצה|פיצת|פיצות",
    "toast(?:s|ies?)?|sandwich(?:es)?|paninis?|melt|bagels?|baguettes?|focaccia"
    "|quesadillas?|bure[ck]as|bourekas|k?hachapuri|quiches?|lasagn[ae]|ravioli"
    "|tortell(?:ini|oni)|cannelloni|calzones?|pastry|pies?|tarts?|pizzas?|flatbreads?",
)
"""Dishes that hold the cheese which only their description names."""
_QUICHE: Final[Words] = ("קיש|קישים|חצ'פורי|חאצ'פורי", "quiches?|k?hachapuri")
_EGGS: Final[Words] = (
    "ביצה|ביצים|ביצת עין|ביצי עין|ביצי חופש|חביתה|חביתת|חביתות|אומלט|אומלטים"
    "|שקשוקה|שקשוקת|מקושקשת|פריטטה",
    "eggs?(?![\\s\\-]*(?:rolls?|noodles?|pasta|drop|free|wash|plants?))"
    "|omelet(?:te)?s?|shakshou?kas?|frittatas?",
)
_EGG_DOUGH: Final = anywhere("(?:נודלס|אטריות|פסטה|פסטת) ביצים")
_IN_A_SAUCE: Final = re.compile(
    r"(?<![א-ת])[ובה]{0,2}(?:רוטב|קרם|קציפת)(?![א-ת])[^\n]*"
    r"|(?:[^\W\d_]+\s+){1,3}(?:sauces?|cream|dressing)(?![A-Za-z])"
    r"|\b(?:sauce|cream) of\b[^\n]*",
    re.IGNORECASE,
)
"""A sauce, to the end of its phrase: its cheese is no part one bites on."""
_CREAM_CHEESE: Final = re.compile(r"גבינת (?:ה)?שמנת|cream cheese", re.IGNORECASE)
_FAT: Final = re.compile(r"שמנת|חמא|רוטב|cream|butter|sauce", re.IGNORECASE)
_DESSERT: Final[Words] = (
    "עוגה|עוגת|עוגות|עוגיה|עוגייה|עוגיות|צ'יזקייק|קינוח|קנולי|טירמיסו|קרם ברולה"
    "|וופל|פנקייק|פנקייקס|כנאפה|קנאפה|מלבי|סופלה שוקולד|בראוני|בראוניז"
    "|פרנץ' טוסט|קרואסון שוקולד",
    "cheesecakes?|cakes?|cookies?|tiramisu|waffles?|pancakes?|cr[eè]me br[uû]l[eé]e"
    "|cannoli|dessert|brownies?|knafeh|french toast",
)
_DESSERTS: Final = anywhere(
    "קינוח|קינוחים|מתוקים|עוגות|דולצ'ה|desserts?|dolci|dolce|sweets|cakes"
)


def is_a_dessert(record: Record, line: MenuLine) -> bool:
    return (
        Role.CORE in (record["groups"][g] for g in (Group.ADDED_SUGAR, Group.HONEY))
        or _DESSERTS.search(line.category) is not None
        or find(*_DESSERT).search(line.name) is not None
    )


def _solid(text: str) -> str:
    """``text`` without its sauces and what is only sprinkled on."""
    phrases = PHRASES.split(_CREAM_CHEESE.sub("cheese", text))
    kept = (p for p in phrases if not SPRINKLED.search(p))
    return "\n".join(_IN_A_SAUCE.sub(" ", p) for p in kept)


def _names(words: Words, name: str) -> bool:
    """Whether the name of the dish says one of ``words``, and does not only
    offer it beside another food ("גבינה / תפוח אדמה"). After a comma a name lists
    what is on the dish, as a description does."""
    first = PHRASES.split(name.strip())[0]
    return all(find(*words).search(value) for value in OR.split(_solid(first)))


def _on_bread(record: Record) -> bool:
    return record.get("bread") in (Bread.IS_THE_DISH, Bread.ASK_FOR_PLATE)


def _cheese_is_a_main_part(record: Record, line: MenuLine) -> bool:
    """The cheese that the name says, unless it lies on a starch; and the cheese
    inside a toast, a pastry or a pizza, where only the description names it."""
    role = record["groups"][Group.DAIRY]
    if role not in _WRITTEN:
        return False
    if _names(_CHEESES, line.name):
        return role == Role.CORE or not has(record, "carb_body")
    a_choice = OR.search(line.name) and find(*_CHEESES).search(line.name)
    light = record.get("dairy_kind") in ("butter", "clarified")
    if role != Role.CORE or light or a_choice:
        return False
    if find(*_QUICHE).search(line.name):
        return True
    if (
        find(*_PIZZA).search(line.category)
        and has(record, "carb_body")
        and record["groups"][Group.GRAINS] == Role.CORE
        and not find(*_NO_PIZZA).search(line.name)
    ):
        return True
    said = _CREAM_CHEESE.sub("cheese", shown_by(record, Group.DAIRY))
    return (
        (_on_bread(record) or find(*_ON_ITS_CHEESE).search(line.name) is not None)
        and find(*_CHEESES).search(said) is not None
        and _FAT.search(said) is None
        and find(*_CHEESES).search(_solid(f"{line.description}\n{said}")) is not None
    )


def _egg_is_a_main_part(record: Record, line: MenuLine) -> bool:
    """The egg that the name says, unless it lies on a starch, and the egg that
    fills a sandwich. The egg of a dough or of a patty is no part of its own."""
    role = record["groups"][Group.EGG]
    if role not in _WRITTEN or _EGG_DOUGH.search(line.text):
        return False
    if _names(_EGGS, line.name):
        return role == Role.CORE or not has(record, "carb_body")
    if role != Role.CORE:
        return False
    if find(*_QUICHE).search(line.name):
        return True
    said = shown_by(record, Group.EGG)
    return (
        _on_bread(record)
        and not has(record, "coated")
        and find(*_EGGS).search(said) is not None
    )


def _cheese_or_egg(record: Record, line: MenuLine) -> Record:
    """At least medium when a cheese or an egg is a main part of the dish. One
    that the model took for a dip, such as an egg salad, is a dish."""
    if is_a_dessert(record, line):
        return record
    kind = record["item_type"]
    if kind == "dip":
        firm = record["groups"][Group.DAIRY] == Role.CORE and (
            Use.IS in uses(line.name, _FIRM_CHEESE)
            and not find(*STARTER).search(line.name)
        )
        egg = record["groups"][Group.EGG] == Role.CORE and _names(_EGGS, line.name)
        if not (firm or egg):
            return record
    elif kind not in ("dish", "deal") or not (
        _cheese_is_a_main_part(record, line) or _egg_is_a_main_part(record, line)
    ):
        return record
    level = record["protein_level"]
    if level == "low" or (level == "unknown" and not has(record, "missing_info")):
        level = "medium"
    kind = "dish" if kind == "dip" else kind
    return {**record, "item_type": kind, "protein_level": level}


# --- Starters that are not judged ----------------------------------------------------

_STARTERS: Final = anywhere(
    "ראשונות|ראשונה|פתיחה|לפתיחה|פתיחים|פותחים|מתחילים|להתחלה|מתאבנים|מתאבן|מזטים"
    "|מאזטים|מזאטים|טאפאס|צלוחיות|סלטים קטנים"
    "|starters?|appeti[sz]ers?|mezz?es?|first courses?|small plates|to start|openers"
    "|tapas"
)
_SALADS: Final = anywhere("סלטים|salads")
_BIG_SALAD: Final = anywhere(
    "חסה|עלים|עלי בייבי|רוקט|קייל|תרד|קינואה|בורגול|lettuce|leaves|greens|arugula"
    "|rocket|kale|spinach|quinoa|bulgur"
)
_FEW: Final = 3
"""The most foods that the description of a small salad lists."""


def _among_starters(line: MenuLine) -> bool:
    """Whether the heading is one of small plates. "Salads" alone is one only for
    a dish with no leaves and a few foods."""
    if _STARTERS.search(line.category):
        return True
    foods = [p for p in PHRASES.split(line.description) if p.strip()]
    return (
        _SALADS.search(line.category) is not None
        and len(foods) <= _FEW
        and not _BIG_SALAD.search(line.text)
    )


_COOKED_BY_KIND: Final[Words] = (
    "חציל|חצילים|חצילי|כרובית|כרוביות|ארטישוק|ארטישוקים|סלק|סלקים|כרישה|כרישות"
    "|אספרגוס|במיה|ברוקולי|כרוב ניצנים|אנטיפסטי|אנטי פסטי|בבא גנוש|קפונטה",
    "eggplants?|aubergines?|cauliflower|artichokes?|beets?|beetroots?|leeks?"
    "|asparagus|okra|broccoli|broccolini|brussels? sprouts?|antipasti|caponata"
    "|baba gh?anou?[sj]h?",
)
_VEGETABLE: Final[Words] = (
    "ירקות|פלפל|פלפלים|פטריה|פטרייה|פטריית|פטריות|גזר|גזרים|קישוא|קישואים|זוקיני"
    "|שומר|קולורבי|כרוב|בצל|בצלים|עגבניות|עגבנייה|עגבניה|דלעת|דלורית|לפת|סלרי"
    "|שעועית ירוקה|מנגולד|תרד|צ'ילי",
    "vegetables?|veggies|peppers?|mushrooms?|carrots?|zucchinis?|courgettes?|fennel"
    "|kohlrabi|cabbage|onions?|tomato(?:es)?|pumpkin|squash|turnips?|celeriac"
    "|green beans|chard|spinach|shishito",
)
_COOKED: Final = re.compile(
    r"צלוי|שרופ|שרוף|קלוי|אפוי|מבושל|מאודה|מאודים|מטוגנ|מטוגן|מוקפצ|מוקפץ|מפולט"
    r"|קונפי|מקורמל|חרוכ|חרוך|על האש|בגריל|על הגריל|בתנור|בטאבון|על הפחמים|מרוקאי"
    r"|roast|charred|burn(?:t|ed)|baked|grilled|steamed|saut[eé]ed|braised|fried"
    r"|stewed|confit|blistered|caramelized|smoked|cooked",
    re.IGNORECASE,
)
_ANOTHER_DISH: Final = re.compile(
    r"קציצ|לביב|קרוקט|טמפורה|פנקו|פריכ|פריך|קריספי|שניצל|ציפוי|מצופ|ממולא|במילוי"
    r"|טארט|קיש(?![א-ת])|פשטיד|פיצ|פסטה|ריזוטו|מרק|כריך|טוסט|ברוסקט|טאקו|רביולי"
    r"|ניוקי|גיוז|אורז|תפוחי? אדמה|תפו[\"״]א|בטטה|צ['’׳]יפס|פירה|קינואה|בורגול|קוסקוס"
    r"|croquette|fritter|patt(?:y|ies)|tempura|panko|crisp|crunchy|schnitzel|coated"
    r"|batter|stuffed|filled|\btarts?\b|quiche|pizza|pasta|risotto|soup|sandwich"
    r"|toast|bruschetta|taco|ravioli|gnocchi|gyoza|\brice\b|potato|fries|chips|mash"
    r"|quinoa|bulgur|couscous",
    re.IGNORECASE,
)
"""Names of dishes that are more than a cooked vegetable."""
_SALAD_OF: Final = re.compile(
    r"^\s*סלט\s+(?:ה)?|\s+salad\s*$|^\s*(?:צלוחית|קערית|מנת)\s+", re.IGNORECASE
)
_FLESH_OR_EGG: Final = (Group.MEAT, Group.FISH_SEAFOOD, Group.EGG)
_PART_OF_A_MEAL: Final = ("carb_body", "coated", "in_bread", "missing_info")


def _cooked_vegetable(name: str, text: str) -> bool:
    name = _SALAD_OF.sub("", name)
    if _ANOTHER_DISH.search(name):
        return False
    return Use.IS in uses(name, _COOKED_BY_KIND) or (
        Use.IS in uses(name, _VEGETABLE) and _COOKED.search(text) is not None
    )


def _dip_by_name(name: str) -> bool:
    """Whether the name opens or ends with a dip, olives or nuts."""
    phrase = PHRASES.split(_SALAD_OF.sub("", name))[0].strip()
    return any(
        hit.start() == 0 or (hit["en"] and hit.end() == len(phrase))
        for hit in find(*STARTER).finditer(phrase)
    )


_HUMMUS: Final[Words] = ("חומוס|מסבחה|משאוושה", "hummus|houmous|humus|masabacha")
_HUMMUS_TOPPING: Final = re.compile(
    r"בשר|בקר|עוף|פרגי|אסאדו|שווארמה|שוארמה|קבב|טלה|כבש|כבד|סינטה|נקניק|טונה|דג"
    r"|ביצ|שקשוקה|סביח|פטרי|פלאפל|חציל|כרובית|גבינ|פטה|חלומי|(?<![א-ת])[ובה]?פול(?![א-ת])"
    r"|meat|beef|chicken|lamb|asado|shawarma|kebab|liver|sausage|tuna|fish|\beggs?\b"
    r"|shakshuka|sabich|mushroom|falafel|eggplant|aubergine|cauliflower|chees|feta"
    r"|halloumi|\bful\b|fava",
    re.IGNORECASE,
)
_WITH_MORE: Final = re.compile(
    r"\+\s*\D|שתי[יה]|לימונד|סלט|צ['’׳]?יפס|drink|salad|fries|chips", re.IGNORECASE
)
"""What makes a deal more than a hummus with its pitas."""


def _plain_hummus(record: Record, line: MenuLine) -> bool:
    return (
        Use.IS in uses(line.name, _HUMMUS)
        and has(record, "carb_body")
        and not _HUMMUS_TOPPING.search(line.text)
        and not (record["item_type"] == "deal" and _WITH_MORE.search(line.text))
        and all(record["groups"][g] not in _WRITTEN for g in _FLESH_OR_EGG)
    )


def _not_judged(record: Record, line: MenuLine) -> Record:
    """A dip, olives, nuts, cooked vegetables and a plain hummus among the
    starters are not judged for their protein. A hummus that is a dish is at least
    medium. What is meat, fish, egg, cheese, dough or potato stays as it is."""
    groups, level = record["groups"], record["protein_level"]
    if record["item_type"] not in ("dish", "deal", "dip") or level == "high":
        return record
    among = _among_starters(line)
    if among and _plain_hummus(record, line):
        return {**record, "item_type": "dip"}
    if record["item_type"] != "dish":
        return record
    if (
        level == "low"
        and groups[Group.LEGUMES] == Role.CORE
        and has(record, "carb_body")
        and Use.IS in uses(line.name, _HUMMUS)
    ):
        return {**record, "protein_level": "medium"}
    if (
        not among
        or level != "low"
        or has(record, *_PART_OF_A_MEAL)
        or any(groups[g] in _WRITTEN for g in _FLESH_OR_EGG)
        or Role.CORE in (groups[g] for g in (Group.LEGUMES, Group.GRAINS, Group.DAIRY))
        or not (
            _dip_by_name(line.name)
            or _cooked_vegetable(PHRASES.split(line.name)[0], line.text)
        )
    ):
        return record
    return {**record, "item_type": "dip"}


# --- Milk that is usual and not written ----------------------------------------------

_SET_WITH_MILK: Final[Words] = (
    "מלבי|מלאבי|מוהלביה|מוהלבייה|קרם (?:של )?(?:ה)?חלבה",
    "malabi|muhallebi|muhalabia|hal[vw]ah? creams?|creams? of hal[vw]ah?",
)
_HOT_CHOCOLATE: Final[Words] = (
    "שוקו|שוקו חם|שוקולד חם|שוקולטה",
    "hot (?:dark |belgian )?chocolates?|hot cocoa",
)
_BLACK_ICED: Final[Words] = (
    "אמריקנו קר|אייס אמריקנו|קפה שחור קר|קפה קר שחור",
    "iced? (?:americano|black coffee)|black iced? coffee|americano on ice",
)
"""Coffee and water over ice: no milk, and no sugar that anyone adds."""
_BLACK_COFFEE: Final[Words] = (
    f"קולד ברו|אספרסו קר|אייס אספרסו|{_BLACK_ICED[0]}",
    f"cold brew|iced? (?:espresso|long black)|espresso on ice|{_BLACK_ICED[1]}",
)
_ICED_COFFEE: Final[Words] = (
    f"אייס קפה|קפה קר|קפה קפוא|ברד קפה|קפה ברד|פראפה|פרפוצ'ינו|{_BLACK_COFFEE[0]}",
    "iced? coffees?|cold coffees?|frozen coffees?|frapp[eé]s?|frapp?uccinos?"
    f"|{_BLACK_COFFEE[1]}",
)
_CHOCOLATE_SWEET: Final[Words] = (
    "בראוני|בראוניז|פאדג'|(?:עוגת|עוגות|קאפקייק|מאפין|טארט|פאי|מוס|פונדנט|סופלה"
    "|נמסיס|קרמו|פרפה|טראפל|טראפלס) (?:ה)?שוקולד|שוקולד נמס",
    "brownies?|fudge|chocolate (?:[a-z]+ )?(?:cakes?|mousse|fondants?|souffl[eé]s?"
    "|brownies?|fudge|tarts?|pies?|tortes?|nemesis|cr[eé]meux|truffles?|muffins?"
    "|cupcakes?)|(?:chocolate|molten) lava cakes?",
)
_OF_CHOCOLATE: Final[Words] = (
    "מוס|פונדנט|סופלה|סופלא|עוגה חמה",
    "mousse|fondants?|souffl[eé]s?|lava cakes?",
)
"""Desserts that are of chocolate only when the menu says so: there is a mousse
of salmon and a soufflé of cheese."""
_CHOCOLATE: Final = anywhere("שוקולד|chocolate")
_SWEET_MILK: Final = re.compile(
    r"שוקולד (?:ה)?(?:לבן|חלב)|(?:white|milk) chocolate|לאטה|קפוצ|הפוך|מקיאטו", re.I
)
"""Words that name a milk and are not in :data:`app.facts.menu_says.MILK`, or are
taken out with the chocolate."""
_OF_THE_KIND: Final = re.compile(
    r"קרם (?:של )?ה?חלבה|hal[vw]ah? creams?|creams? of hal[vw]ah?"
    r"|שוקולד|שוקו|עוג(?:ה|ת|ות)|מוס(?![א-ת])|פאי(?![א-ת])|טארט|קרמו|chocolate"
    r"|(?:cup)?cakes?|\bpies?\b|\btarts?\b|fondant|mousse|souffl[eé]|frapp?uccino",
    re.IGNORECASE,
)
_NO_FOOD_WORD: Final = re.compile(
    r"[\W\d_]+|(?<![^\W\d_])(?:חם|חמה|קר|קרה|עשיר|עשירה|מריר|ביתי|ביתית|של|עם|הבית"
    r"|hot|iced?|cold|warm|dark|rich|the|of|a|with|and)(?![^\W\d_])",
    re.IGNORECASE,
)
_PLANT: Final = (
    r"(?:קוקוס|סויה|שיבולת שועל|אורז|קשיו|שקדים)",
    r"(?:coconut|soya?|oat|rice|cashew|almond)",
)
_PLANT_MILK: Final = re.compile(
    rf"חלב (?:ה)?{_PLANT[0]}|(?:חלב|משקה) (?:ה)?צמחי|\b{_PLANT[1]} milk"
    r"|\bplant(?:[ \-]based)? milk",
    re.IGNORECASE,
)
_PLANT_CREAM: Final = re.compile(
    r"(?:קרם|שמנת) (?:ה)?(?:קוקוס|סויה|קשיו)|\b(?:coconut|soya?|cashew) cream",
    re.IGNORECASE,
)
"""What a malabi or a mousse may be made of. Under a cake it is only its cream. An
almond cream is butter and eggs (D80)."""


def _milk_words(line: MenuLine) -> str:
    """The word of the menu that says the dish is usually made with milk."""
    of_chocolate = _OF_CHOCOLATE if _CHOCOLATE.search(line.text) else None
    kinds = (_SET_WITH_MILK, _HOT_CHOCOLATE, _ICED_COFFEE, _CHOCOLATE_SWEET)
    for words in (*kinds, *([of_chocolate] if of_chocolate else [])):
        if Use.IS in uses(line.name, words):
            return _word(words, line.name)
    return ""


_NO_MILK: Final = re.compile(
    r"(?:ללא|בלי|without|\bno|\bnon)[\s\-]+(?:מוצרי )?(?:חלב|dairy|milk)"
    r"|\b(?:dairy|milk)[\s\-]free",
    re.IGNORECASE,
)
_DAIRY_HEADING: Final = re.compile(r"חלבי|\bdairy\b(?![\s\-]free)", re.IGNORECASE)


def _names_milk(line: MenuLine, said: str = "") -> bool:
    """Whether a word of the menu, or of the evidence, is a dairy and not only
    the name of the dish."""
    text = _NO_MILK.sub(" ", "\n".join((line.text, *line.options, said)))
    if _SWEET_MILK.search(text) or _DAIRY_HEADING.search(line.category):
        return True
    return MILK.search(_OF_THE_KIND.sub(" ", _less_plants(text))) is not None


def _less_plants(text: str) -> str:
    return _PLANT_CREAM.sub(" ", _PLANT_MILK.sub(" ", text))


def _tokens(text: str) -> set[str]:
    """The words of ``text`` that may be a food's."""
    return {*_NO_FOOD_WORD.sub(" ", text).lower().split()}


def _only_a_guess(record: Record, line: MenuLine) -> Record:
    """A malabi, a hot chocolate, an iced coffee or a chocolate dessert whose milk
    no word shows, where the model was sure of it: a question."""
    said = shown_by(record, Group.DAIRY)
    word = _milk_words(line)
    itself = _tokens(word)
    if said and _tokens(said) <= itself:
        said = word  # "קרם" alone, of a "קרם חלבה", names no other food.
    if (
        record["groups"][Group.DAIRY] != Role.CORE
        or not word
        or _names_milk(line, said)
        or _tokens(_OF_THE_KIND.sub(" ", said)) - itself
    ):
        return record
    return {**put(record, {Group.DAIRY: Role.POSSIBLE}), "dairy_kind": "other"}


def _made_of_a_plant(line: MenuLine) -> bool:
    """Whether the milk that the menu names is a plant's, and no offer of one."""
    if NOT_THE_DISH.search(line.text) or OR.search(line.text):
        return False
    whole = (*_SET_WITH_MILK, *_OF_CHOCOLATE)
    cream = find(f"{whole[0]}|{whole[2]}", f"{whole[1]}|{whole[3]}").search(line.name)
    return _PLANT_MILK.search(line.text) is not None or (
        cream is not None and _PLANT_CREAM.search(line.text) is not None
    )


def _usual_milk(record: Record, line: MenuLine) -> Record:
    """The question about the milk of such a dish: asked where the table has no
    row for it, and taken back where a plant's milk or a black coffee answers."""
    word, role = _milk_words(line), record["groups"][Group.DAIRY]
    if not word or role not in (Role.NONE, Role.POSSIBLE):
        return record
    black = find(*_BLACK_COFFEE).search(line.name) is not None
    if (black or _made_of_a_plant(line)) and not _names_milk(line):
        return put(record, {Group.DAIRY: Role.NONE}) if role != Role.NONE else record
    if Group.DAIRY in _off(line) or black:
        return record
    fixed = {**put(record, {Group.DAIRY: Role.POSSIBLE}), "dairy_kind": "other"}
    if not shown_by(record, Group.DAIRY):
        fixed["evidence"] = {**fixed.get("evidence", {}), Group.DAIRY.value: word}
    return fixed


_SWEET_IN_COFFEE: Final = re.compile(
    rf"{SWEETENED.pattern}|סירופ|וניל|קרמל|שוקולד|מוקה|טוניק|ליקר|מרוכז|גלידה"
    r"|vanilla|caramel|chocolate|moch?a|tonic|liqueur|condensed|ice cream",
    re.IGNORECASE,
)


def _no_sugar_in_black_coffee(record: Record, line: MenuLine) -> Record:
    """A black iced coffee is not asked about sugar, unless a sweet word is there."""
    said = shown_by(record, Group.ADDED_SUGAR)
    word = _word(_BLACK_ICED, line.name)
    if (
        record["item_type"] != "drink"
        or record["groups"][Group.ADDED_SUGAR] != Role.POSSIBLE
        or Use.IS not in uses(line.name, _BLACK_ICED)
        or _tokens(said) - _tokens(word)
        or _SWEET_IN_COFFEE.search("\n".join((line.text, *line.options)))
    ):
        return record
    flags = [f for f in record["carb_flags"] if f != "check_sugar_or_starch"]
    return {**put(record, {Group.ADDED_SUGAR: Role.NONE}), "carb_flags": flags}


# --- Dips beside bread ---------------------------------------------------------------

_BREAD: Final[Words] = (
    "לחם|לחמים|לחמי|לחמני?יה|לחמניות|פוקצ'ה|פוקאצ'ה|פוקצ'ות|פיתה|פיתות|לאפה|חלה|חלות"
    "|באגט|ג'בטה|פרנה|בייגלה|קרוסטיני",
    "breads?|focaccias?|pitas?|laffas?|challahs?|baguettes?|ciabattas?|sourdough"
    "|flatbreads?|(?:bread )?rolls|toasts?|crostinis?",
)
_DIPS: Final[Words] = ("מטבל|מטבלים|מטבלי", "dips?")
_NAMED_DIP: Final = anywhere(
    "טחינה|שמן(?: ה)?(?: ?זית)?|סלסה|חומוס|מטבוחה|איולי|מיונז|פסטו|יוגורט|לאבנה|לבנה"
    "|צזיקי|צ'זיקי|סחוג|זחוג|אריסה|הריסה|טפנד|גוואקמולי|צ'ימיצ'ורי|עמבה|בלסמי|חציל"
    "|חצילים|סקורדליה|מוחמרה|איקרה"
    "|tahini|olive oil|salsa|hummus|matbucha|aioli|mayo|mayonnaise|pesto|yogh?urt"
    "|labneh?|labaneh?|tzatziki|zhu?g|schug|harissa|tapenade|guacamole|chimichurri"
    "|amba|balsamic|eggplant|aubergine|baba ghanoush|muhammara"
)
"""Dips by name, whatever words join them to the bread."""
_NO_KIND: Final = re.compile(
    r"(?:ו.*|ה?(?:בית|יום|שף|מסעדה|מקום)|(?:ביתי|שונ|מגוונ|משתנ|מתחלפ|טרי|נבחר|מיוחד"
    r"|קטנ|טעימ|חמ|קר)(?:ים|ות|י|ה)?|של|עם|ליד|לצד|על|או|מבחר|לבחירה|היום|ללא|חם|קר"
    r"|a|an|the|our|and|with|or|of|plus|in|for|to|house|homemade|home|made|assorted"
    r"|various|different|selected|selection|daily|seasonal|chef['’]?s?|fresh|special"
    r"|signature|some|side|mixed|two|three|four|five|warm|cold|small|day|your|choice"
    r"|breads?|bread|focaccia|pita|challah|served)",
    re.IGNORECASE,
)
"""A word beside "dips" that does not say of what they are."""
_LETTERS: Final = re.compile(r"[^\W\d_]+(?:['’׳][^\W\d_]+)*")
_A_LIST_OF_THEM: Final = re.compile(r"\s*[:(–—-]\s*(?P<first>[^\W\d_]+)")


def _says_which(line: MenuLine) -> bool:
    """Whether the menu says of what the dips are: a dip by its name anywhere,
    a word of a food joined to "dip", or a list right after it."""
    if _NAMED_DIP.search("\n".join((line.text, *line.options))):
        return True
    for field in (line.name, line.description):
        for hit in find(*_DIPS).finditer(field):
            near = PHRASES.split(field[hit.end() :])[0]
            if hit["en"]:
                near = PHRASES.split(field[: hit.start()])[-1]
            words = _LETTERS.findall(near)
            after = re.match(r"\s*(?:של|of)\s", field[hit.end() :])
            if after:
                words = _LETTERS.findall(field[hit.end() + after.end() :])
            beside = words[-1:] if hit["en"] and not after else words[:1]
            if any(_NO_KIND.fullmatch(word) is None for word in beside):
                return True
            listed = _A_LIST_OF_THEM.match(field[hit.end() :])
            if listed and _NO_KIND.fullmatch(listed["first"]) is None:
                return True
    return False


def _dips_with_bread(record: Record, line: MenuLine) -> Record:
    """Dips that the menu only calls dips, beside bread: some are of yogurt or of
    cheese, so ask about milk. Bread and a dip are not asked about sugar."""
    word = _word(_DIPS, line.text)
    if (
        not word
        or record["item_type"] not in ("dish", "deal", "dip")
        or not find(*_BREAD).search(line.text)
        or _says_which(line)
    ):
        return record
    fixed, groups = record, record["groups"]
    left = find(*_DIPS).sub(" ", find(*_BREAD).sub(" ", line.text))
    said = find(*_DIPS).sub(" ", shown_by(record, Group.ADDED_SUGAR))
    said = find(*_BREAD).sub(" ", said)
    if (
        groups[Group.ADDED_SUGAR] == Role.POSSIBLE
        and all(_NO_KIND.fullmatch(each) for each in _LETTERS.findall(said))
        and not SWEETENED.search("\n".join((left, *line.options)))
    ):
        fixed = put(fixed, {Group.ADDED_SUGAR: Role.NONE})
    if groups[Group.DAIRY] not in (Role.NONE, Role.POSSIBLE) or Group.DAIRY in _off(
        line
    ):
        return fixed
    fixed = {**put(fixed, {Group.DAIRY: Role.POSSIBLE}), "dairy_kind": "other"}
    if not shown_by(record, Group.DAIRY):
        fixed["evidence"] = {**fixed.get("evidence", {}), Group.DAIRY.value: word}
    return fixed


# --- A patty of plants ---------------------------------------------------------------

_PATTY: Final[Words] = (
    "המבורגר|המבורגרים|בורגר|בורגרים|[א-ת]{2,}בורגר|קציצה|קציצת|קציצות",
    "[a-z]*burgers?|sliders?|patty|patties",
)
_PLANT_MEAT: Final = re.compile(
    r"ביונד|אימפוסיבל|(?:בשר|קציצה|חלבון) (?:מה|מן ה)?(?:צומח|צמחית?|טבעונית?|אפונה)"
    r"|\bbeyond (?:meat|burger|patty)|\bimpossible\b|\bpea protein\b"
    r"|\bplant[ \-]based (?:meat|patty|protein)",
    re.IGNORECASE,
)
"""The patty when the phrase that says so does not call it a burger."""
_A_WHOLE_VEGETABLE: Final = anywhere(
    "פורטובלו|פטריה|פטרייה|פטריית|פטריות|חציל|חלומי|portobello|mushrooms?|eggplant"
    "|aubergine|halloumi"
)


def _plant_patty_in_a_bun(record: Record, line: MenuLine) -> Record:
    """A patty that stands in for meat, in a bun: the bun can go, and what stays is not
    known to be low in carbohydrate. A mushroom in a bun is a vegetable, and a patty
    on a plate, or one that the menu also sells on a plate, stays as it was read."""
    groups = record["groups"]
    if (
        record["item_type"] not in ("dish", "deal")
        or not has(record, "in_bread")
        or not has(record, "keto_core")
        or has(record, "keto_option_exists")
        or record.get("bread") == Bread.ASK_FOR_PLATE
        or any(groups[g] in _WRITTEN for g in (Group.MEAT, Group.FISH_SEAFOOD))
        or not find(*_PATTY).search(f"{line.text}\n{line.category}")
        or not (of_plants(_PATTY, line.text) or _PLANT_MEAT.search(line.text))
        or (
            _A_WHOLE_VEGETABLE.search(line.name)
            and "check_binder" not in record["carb_flags"]
        )
        or sold_as_keto(line)
    ):
        return record
    facts = [f for f in record["carb_facts"] if f != "keto_core"]
    load = record["carb_load"]
    return {
        **record,
        "carb_facts": facts,
        "carb_load": load if load == "high" else "unknown",
    }


# --- A pizza that is named for its meat ----------------------------------------------

_CURED: Final[Words] = (
    "פפרוני|נקניק|נקניקים|נקניקי|נקניקיות|סלמי|בייקון|פרושוטו|פנצ'טה|צ'וריסו"
    "|צ'וריסוס|קבנוס|פסטרמה|מורטדלה|קורנדביף|מרגז|נדויה",
    "pepperoni|salami|sausages?|bacon|ham|prosciutto|chorizos?|pastrami|mortadella"
    "|pancetta|merguez|hot dogs?|nduja",
)
_FRESH: Final[Words] = (
    "בשר(?! (?:ה)?(?:חציל|אבטיח|עגבניי?ה))|בשרים|בשרי|בשרית|בולונז|אסאדו|עוף|חזה עוף"
    "|פרגית|פרגיות|הודו|רוסטביף|בקר|שווארמה|שוארמה|קבב|טלה|כבש|חזיר|כבד|סטייק|ברווז"
    "|בריסקט",
    "meats?(?![\\s\\-]*(?:free|less))|meaty|bolognes[ea]|chicken|turkey"
    "|beef(?!\\s*(?:steak )?tomato)|roast beef|asado|steak|lamb|pork|shawarma|kebab"
    "|brisket|duck|meatballs?",
)
_SHELLFISH: Final[Words] = (
    "שרימפס|שרימפסים|קלמרי|פירות ים|תמנון|מולים",
    "shrimps?|prawns?|calamari|seafood|frutti di mare|octopus|mussels|clams?|lobster",
)
_FISH: Final[Words] = (
    "טונה|סלמון|אנשובי|אנשובים|דג|דגים|סרדינים",
    "tuna|salmon|anchov(?:y|ies)|sardines?|fish",
)
_TOPPINGS: Final[tuple[tuple[Words, tuple[Group, ...]], ...]] = (
    (_CURED, (Group.MEAT, Group.PROCESSED_MEAT)),
    (_FRESH, (Group.MEAT,)),
    (_SHELLFISH, (Group.FISH_SEAFOOD, Group.SHELLFISH)),
    (_FISH, (Group.FISH_SEAFOOD,)),
)
_NO_PIZZA: Final[Words] = (
    "תוספת|תוספות|לחם|לחמניות|סלט|פסטה|פוקצ'ה|פוקאצ'ה|קינוח|נוטלה|שוקולד|רוטב|מטבל"
    "|צ'יפס|כנפיים",
    "extras?|toppings?|bread|salads?|pasta|focaccia|dessert|nutella|chocolate|dips?"
    "|fries|wings",
)
"""What a menu also sells under the heading of its pizzas."""
_OF_PLANTS: Final = re.compile(
    r"טבעונ|צמחונ|צמחי|צומח|תחליף|דמוי|סויה|סייטן|vegan|vegetarian|veggie|plant"
    r"|mock|meatless|meat[ \-]free|soy|seitan|beyond|impossible",
    re.IGNORECASE,
)
_ALSO_WITHOUT_MEAT: Final = re.compile(
    r"(?<![א-ת])(?:אפשר\w*|ניתן|אופצי[הת]|גרס[הת]|קיימ?ת?|זמינ?ה?)(?![א-ת])[^.\n]{0,40}"
    r"(?:צמחוני|(?:ללא|בלי) (?:ה)?בשר)"
    r"|\bvegetarian (?:option|version)"
    r"|\b(?:can be|available)\b[^.\n]{0,40}\b(?:vegetarian|meat[ \-]free|without meat)",
    re.IGNORECASE,
)
_AND_ANOTHER_DISH: Final = re.compile(
    r"((?:פיצה|פיצות|פיצת|pizzas?)(?:\s*(?:\+|&)|\s+(?:and\s|ו(?!ו)(?=[א-ת]))).*"
    r"|(?<=[^\W\d_])\s*\+.*)",
    re.IGNORECASE,
)
"""What comes with a pizza: "Pizza and wings", "פיצה פטריות + כנפיים"."""


def _what_the_pizza_is_called(record: Record, line: MenuLine) -> str:
    """The words of the name that say which pizza it is, or nothing when the
    dish is no pizza."""
    if find(*_PIZZA).search(line.name):
        phrases = PHRASES.split(line.name)
        its_own = (p for p in phrases if p.strip() and not NOT_THE_DISH.search(p))
        return "\n".join(_AND_ANOTHER_DISH.sub(" ", p) for p in its_own)
    if (
        record["item_type"] == "dish"
        and find(*_PIZZA).search(line.category)
        and not find(*_NO_PIZZA).search(f"{line.name}\n{line.category}")
        and has(record, "carb_body")
        and record["groups"][Group.GRAINS] == Role.CORE
    ):
        return line.name
    return ""


def of_plants(words: Words, text: str) -> bool:
    """Whether a phrase of ``text`` says that one of ``words`` is a plant's:
    "פפרוני מהצומח"."""
    return any(
        find(*words).search(phrase) and _OF_PLANTS.search(phrase)
        for phrase in PHRASES.split(text)
    )


def _can_go(words: Words, line: MenuLine) -> bool:
    """Whether the menu says that the pizza is made without ``words``, or that
    they are of a plant."""
    text = "\n".join((line.text, *line.options))
    if words in (_CURED, _FRESH):
        words = (f"{words[0]}|בשר", f"{words[1]}|meat")
    left_off = rf"(?:ללא|בלי|without|no|hold the)\s+(?:the\s+|ה)?(?:{'|'.join(words)})"
    return re.search(left_off, text, re.IGNORECASE) is not None or of_plants(
        words, text
    )


def _named_for_its_meat(record: Record, line: MenuLine) -> Record:
    """The meat or the fish that a pizza is named for cannot be left out. One
    that only the description names is a topping, and can."""
    called = _what_the_pizza_is_called(record, line)
    if (
        record["item_type"] not in ("dish", "deal")
        or not called
        or OR.search(line.name)
        or _OF_PLANTS.search(f"{line.name}\n{line.category}")
        or _ALSO_WITHOUT_MEAT.search(line.text)
    ):
        return record
    kept = _off(line) | {Group(g) for g in record.get("option_exists", [])}
    fixed = record
    for words, groups in _TOPPINGS:
        word = _word(words, called)
        if not word or not kept.isdisjoint(groups) or _can_go(words, line):
            continue
        raised = [*groups]
        processed = shown_by(record, Group.PROCESSED_MEAT)
        if Group.MEAT in groups and processed and processed in line.name:
            raised.append(Group.PROCESSED_MEAT)
        low = [g for g in raised if fixed["groups"][g] != Role.CORE]
        fixed = put(fixed, dict.fromkeys(low, Role.CORE))
        shown = {g.value: word for g in low if not shown_by(record, g)}
        fixed["evidence"] = {**fixed.get("evidence", {}), **shown}
    return fixed


# --- Order ---------------------------------------------------------------------------


def before_the_table(record: Mapping[str, Any], line: MenuLine) -> Record:
    """``record``, already mended, where the model was surer than the menu, or
    less sure. A new object; ``record`` is not changed."""
    return taken(record, line, (_only_a_guess, _named_for_its_meat))


def after_the_table(record: Mapping[str, Any], line: MenuLine) -> Record:
    """The same for what rests on the whole record."""
    return taken(
        record,
        line,
        (
            _usual_milk,
            _no_sugar_in_black_coffee,
            _dips_with_bread,
            _plant_patty_in_a_bun,
            _cheese_or_egg,
            _not_judged,
        ),
    )
