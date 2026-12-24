"""Dishes known by their name, and foods a model guesses at for no reason.

The steps came out of the fourth check. Each says something about food that
holds for any menu, and none is about one dish:

* **A name that says fish is fish** (:func:`_fish_by_name`): a ceviche, a
  sashimi, a "catch of the day". A model that reads only the description of such
  a dish finds leaves and nuts in it, and calls it vegetarian. The same for a
  dish that is meat by its name (:func:`_meat_dish_by_name`,
  :func:`_bacon_of_a_blt`).
* **The bread of a fattoush, the taco of no named flour**
  (:func:`_pita_of_a_fattoush`, :func:`_flour_of_a_taco`): the first can stay
  off, the second may be of corn. The cheese that a shakshuka lists is crumbled
  on at the end (:func:`_cheese_on_a_shakshuka`).
* **What is fried** (:func:`_fried_plainly`, :func:`_fried_potatoes`,
  :func:`_fries_are_fried`): a fish or a potato that is only "fried" may be
  dusted with flour, and a fish may be of a pan. Chips are of deep oil.
* **What has sugar and milk by its kind**: a lemonade
  (:func:`_sugar_of_a_lemonade`), a chocolate spread beside butter
  (:func:`_milk_in_the_spread`).
* **Protein** (:func:`_protein_of_a_pizza`, :func:`_pieces_in_a_pasta`), by
  section 7 of ``docs/DIET_PROFILES.md``.
* **One guess that is taken back**: milk in a dip that is made of garlic and oil
  (:func:`_no_milk_in_it`). It needs that word to be all the evidence there is,
  and no word of dairy in the dish.

:func:`before_the_table` runs before the bread rule, :func:`after_the_table`
after the table. A step whose record is not valid is not taken
(:func:`app.facts.edits.taken`). No page was opened for the lists: they are
kitchen knowledge.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Mapping
from typing import Any, Final

from app.facts.bread import BLT, CORN
from app.facts.by_kind import of_plants
from app.facts.edits import (
    Record,
    at_least,
    change_facts,
    has,
    put,
    shown_by,
    taken,
)
from app.facts.menu_says import ANIMALS_BY_NAME, MILK, NAMED_LIKE_IT, OR
from app.facts.menu_words import MenuLine, Use, Words, anywhere, find, ruled_out, uses
from app.facts.names import Group, Role
from app.facts.repair import answer_errors

LOGIC_VERSION: Final = 2
"""Raise it when the code here says something else of the same dish with the
same word lists (:data:`app.facts.reading.READING_FINGERPRINT`)."""

_WHEAT: Final = (Group.GLUTEN, Group.GRAINS, Group.REFINED_GRAIN)
_FLESH: Final = (Group.MEAT, Group.FISH_SEAFOOD)


def _besides(words: Words, said: str) -> str:
    """The letters of ``said`` that are in none of ``words``."""
    return re.sub(r"[\W\d_]+", "", find(*words).sub("", said))


# --- Fish ---------------------------------------------------------------------------

_FISH: Final[Words] = (
    "דג|דגים|דגי ים|דג היום|דג השבוע|סביצ'ה|סביצ'ות|סשימי|טירדיטו|גרבלקס|גראבלקס|לקס"
    "|לאקס|(?:תפיסת|שלל) (?:ה)?(?:דייג|דייגים|יום|ים)|דגת (?:ה)?(?:יום|דייג|ים)"
    "|(?:מנת|סלט|מרק|סיר|קדרת|קדירת|פלטת) (?:ה)?(?:דייג|דייגים)|בויאבז|בויאבס"
    "|גפילטע|גפילטע פיש|פיש אנד צ'יפס|בקלאו|אסקבצ'ה|איקרה|איקרת [א-ת]+|קוויאר"
    "|טרמוסלטה|טרמסלטה|טאראמוסלטה",
    "fish|ceviches?|cebiches?|sashimi|tiraditos?|gravlax|gravadlax|lox"
    "|catch of the (?:day|week)|(?:today|day)'?s catch|(?:daily|fresh) catch"
    "|fisherm[ae]n'?s? (?:catch|platter|basket|stew|soup|pie)|bouillabaisse"
    "|gefilte|escabeche|bacalao|bacalhau|ikra|caviar|roe"
    "|taramas?(?:o)?salata|tarama",
)
"""What is fish by its name. Ceviche is fish cured in lime, sashimi raw fish."""
_FISH_ONLY_IN_THE_NAME: Final = re.compile(
    r"שוק (?:ה)?דגים|רוטב (?:ה)?דגים|ציר (?:ה)?דגים"
    r"|מסעדת [^,|]*|\bfish (?:market|sauce|stock|house)\b"
    r"|\b(?:gold|sword|cat|monk|white|cuttle)fish\b(?= crackers?)|\bswedish fish\b",
    re.IGNORECASE,
)
_OF_A_PLANT: Final = anywhere(
    "פטריות|פטריית|כרובית|מנגו|אבוקדו|לב דקל|לבבות דקל|דקל|אבטיח|מלון|קולורבי|סלק"
    "|ירקות|ארטישוק|פפאיה|קוקוס|קישוא|קישואים|עגבניות|עגבנייה|חציל|פירות|טופו|תות"
    "|אננס|גזר|דלעת|שומר|בטטה|בננה|תירס|בשר|בקר|עוף"
    "|mushrooms?|cauliflower|mango|avocado|palm|watermelon|melon|kohlrabi|beets?"
    "|beetroot|vegetables?|veggie|artichoke|papaya|coconut|zucchini|courgette"
    "|tomato(?:es)?|eggplant|aubergine|fruit|tofu|strawberry|pineapple|carrots?"
    "|pumpkin|fennel|jackfruit|banana|corn|beef|meat|chicken"
)
"""A ceviche of mushrooms, a sashimi of watermelon or of beef. Read in the name."""


def _fish_by_name(record: Record, line: MenuLine) -> Record:
    """The fish that the name of the dish says, when the model found none."""
    groups, name = record["groups"], _FISH_ONLY_IN_THE_NAME.sub(" ", line.name)
    words = _FISH
    hit = find(*words).search(name)
    if hit is None and record["item_type"] == "dip":
        words = ANIMALS_BY_NAME[0][0]  # A spread of tuna or of anchovies.
        hit = find(*words).search(name)
    if (
        hit is None
        or record["item_type"] not in ("dish", "deal", "dip")
        or groups[Group.FISH_SEAFOOD] not in (Role.NONE, Role.POSSIBLE)
        or groups[Group.MEAT] == Role.CORE
        or _OF_A_PLANT.search(name)
        or NAMED_LIKE_IT.search(name)
        or Group.FISH_SEAFOOD in ruled_out(line.name, line.description, line.category)
    ):
        return record
    word = hit["he"] or hit["en"]
    if Use.IS not in uses(name, words):
        return at_least(record, (Group.FISH_SEAFOOD,), Role.REMOVABLE, word)
    fixed = at_least(record, (Group.FISH_SEAFOOD,), Role.CORE, word)
    if fixed is record or fixed["item_type"] != "dish":
        return fixed
    fixed = {**fixed, "protein_level": "high"}
    if (
        has(record, "carb_body")
        and groups[Group.LEGUMES] == Role.CORE
        and Role.CORE not in (groups[Group.GRAINS], groups[Group.ADDED_SUGAR])
    ):
        # The body is the fish, so the beans of the description lie beside it.
        beside = change_facts(
            put(fixed, {Group.LEGUMES: Role.REMOVABLE}),
            add=("keto_core", "fixed_carb_side"),
            drop=("carb_body",),
        )
        beside["carb_load"] = "moderate" if has(record, "coated") else "trace"
        fixed = fixed if answer_errors(beside) else beside
    return fixed


_OF_A_PLANT_DISH: Final = anywhere(
    "פטריות|עדשים|סויה|טופו|סייטן|חצילים|חציל|כרובית|קשיו|ג'קפרוט|דג|סלמון|טונה"
    "|mushrooms?|lentils?|soy|tofu|seitan|eggplant|cauliflower|jackfruit|beans?|fish"
    "|salmon|tuna|beet|beetroot"
)
_MEAT_DISH: Final[Words] = (
    "סלופי ג'ו|בולונז|צ'ילי קון קרנה|גולאש|ביף סטרוגנוף|סטרוגנוף|קורדון בלו|פפרוני"
    "|ריינדנג|רנדנג|וולינגטון",
    "sloppy joes?|bolognes[ea]|chill?i con carne|goulash|stroganoff|cordon bleu"
    "|pepperoni|rendang|beef wellington",
)
"""Dishes that are meat by their name."""


def _meat_dish_by_name(record: Record, line: MenuLine) -> Record:
    """The meat of a sloppy joe or a bolognese, when the model found none."""
    hit = find(*_MEAT_DISH).search(line.name)
    if (
        hit is None
        or record["item_type"] not in ("dish", "deal")
        or _OF_A_PLANT_DISH.search(line.name)
        or NAMED_LIKE_IT.search(line.name)
        or of_plants(_MEAT_DISH, line.text)
        or Group.MEAT in ruled_out(line.name, line.description, line.category)
    ):
        return record
    itself = {Use.IS, Use.OTHER, Use.IN} & {*uses(line.name, _MEAT_DISH)}
    role = Role.CORE if itself else Role.REMOVABLE
    return at_least(record, (Group.MEAT,), role, hit["he"] or hit["en"])


# --- Bread that can go, and flour that nobody names -----------------------------------

_FATTOUSH: Final[Words] = ("פטוש|פאטוש|פטאוש", "fatt?ou?sh")
_ITS_PITA: Final[Words] = (
    f"{_FATTOUSH[0]}|פיתה|פיתות|פריכה|פריכות|קלויה|קלויות|קרוטונים|קרעי|שברי|סלט",
    f"{_FATTOUSH[1]}|pitas?|croutons?|crispy|toasted|fried|bread|chips|salad|pieces",
)


def _pita_of_a_fattoush(record: Record, line: MenuLine) -> Record:
    """The toasted pita of a fattoush is tossed in, and can stay off (D89)."""
    groups = record["groups"]
    core = [g for g in _WHEAT if groups[g] == Role.CORE]
    if (
        not core
        or not {Use.IS, Use.OTHER} & {*uses(line.name, _FATTOUSH)}
        or any(_besides(_ITS_PITA, shown_by(record, g)) for g in core)
        or Role.CORE in (groups[Group.LEGUMES], groups[Group.ADDED_SUGAR])
    ):
        return record
    fixed = change_facts(
        put(record, dict.fromkeys(core, Role.REMOVABLE)),
        add=("keto_core", "carb_base_or_topping"),
        drop=("carb_body", "sweet_or_starch_cooked_in", "coated"),
    )
    return {**fixed, "carb_load": "trace"}


_TACO: Final[Words] = (
    "טאקו|טאקוס|קסדייה|קסדיה|קאסדייה|קסדיות",
    "tacos?|quesadillas?",
)
_WHEAT_IN_IT: Final = re.compile(
    r"חיטה|קמח|לחם|פיתה|פנקו|טמפורה|פירור|שניצל|קריספי|פריך|פריכ|מצופ|ציפוי|סויה|טריאקי"
    r"|הויסין|בירה|בצק|wheat|flour|bread|pita|panko|tempura|crumb|schnitzel|crisp"
    r"|coat|batter|soy|teriyaki|hoisin|beer|dough",
    re.IGNORECASE,
)


def _flour_of_a_taco(record: Record, line: MenuLine) -> Record:
    """A taco or a quesadilla is of corn or of wheat: when the menu does not say,
    its gluten is a question. It is a grain either way."""
    if (
        record["groups"][Group.GLUTEN] != Role.CORE
        or not find(*_TACO).search(f"{line.name}\n{line.category}")
        or _WHEAT_IN_IT.search(line.everything)
        or CORN.search(line.everything)
        or has(record, "coated")
    ):
        return record
    return put(record, {Group.GLUTEN: Role.POSSIBLE})


def _bacon_of_a_blt(record: Record, line: MenuLine) -> Record:
    """Bacon is the first letter of a B.L.T.: without it no dish is left (A3)."""
    if (
        record["groups"][Group.MEAT] != Role.REMOVABLE
        or Group.MEAT in record.get("option_exists", [])
        or not BLT.search(line.name)
        or NAMED_LIKE_IT.search(line.name)
        or OR.search(line.text)
    ):
        return record
    cured = {g: Role.CORE for g in (Group.MEAT, Group.PROCESSED_MEAT)}
    return put(record, cured)


# --- Fried ----------------------------------------------------------------------------

_FRIED: Final = re.compile(r"מטוגנ|מטוגן|טיגון|\bfried\b", re.IGNORECASE)
_HOW_IT_IS_FRIED: Final = re.compile(
    r"עמוק|ציפוי|מצופ|קריספי|פריכ|פריך|טמפורה|פנקו|פירור|שניצל|קמח|בלילה|מחבת"
    r"|deep|batter|coat|crisp|tempura|panko|crumb|schnitzel|flour|bread|\bpan\b"
    r"|stir[ \-]?fr",
    re.IGNORECASE,
)
_FISH_WORD: Final = re.compile(
    r"(?<![א-ת])[ובהל]?(?:דג|דגים|דגי|לברק|דניס|מוסר|מושט|אמנון|בורי|בקלה|פורל|סרדינים"
    r"|ברבוניות|ברבוניה|קלמרי|שרימפס|סול)(?![א-ת])"
    r"|\b(?:fish|sea ?bass|sea bream|tilapia|mullet|cod|trout|sardines?|calamari"
    r"|shrimps?)\b",
    re.IGNORECASE,
)


def _fried_plainly(record: Record, line: MenuLine) -> Record:
    """A fish that is fried, or that the menu offers fried, is usually dusted
    with flour first: ask. "Fried", with no word on how, may be of a pan."""
    groups = record["groups"]
    if (
        record["item_type"] != "dish"
        or groups[Group.FISH_SEAFOOD] != Role.CORE
        or not _FISH_WORD.search(line.name)
        or not (hit := _FRIED.search(line.everything))
        or _HOW_IT_IS_FRIED.search(line.everything)
    ):
        return record
    fixed = record
    if groups[Group.DEEP_FRIED] == Role.CORE:
        fixed = put(record, {Group.DEEP_FRIED: Role.POSSIBLE})
    if groups[Group.GLUTEN] != Role.NONE or Group.GLUTEN in ruled_out(
        line.name, line.description, line.category
    ):
        return fixed
    fixed = at_least(fixed, _WHEAT, Role.POSSIBLE, hit[0])
    if "check_coating" not in fixed["carb_flags"] and not has(fixed, "coated"):
        fixed = {**fixed, "carb_flags": [*fixed["carb_flags"], "check_coating"]}
    return fixed


_POTATO: Final = re.compile(
    r"תפוחי? אדמה|תפו[\"״]א|פוטטוס|(?<!sweet )potato", re.IGNORECASE
)


def _fried_potatoes(record: Record, line: MenuLine) -> Record:
    """Fried potatoes may be dusted with flour as chips are: ask."""
    if (
        record["groups"][Group.DEEP_FRIED] == Role.NONE
        or record["groups"][Group.GLUTEN] != Role.NONE
        or not _POTATO.search(line.text)
        or not _FRIED.search(line.text)
        or not _FRIED.search(shown_by(record, Group.DEEP_FRIED))
        or Group.GLUTEN in ruled_out(line.name, line.description, line.category)
    ):
        return record
    word = shown_by(record, Group.DEEP_FRIED)
    return at_least(record, _WHEAT, Role.POSSIBLE, word)


_FRIES: Final[Words] = (
    "צ'יפס|ציפס|צ'יפסים|פרנץ' פרייז",
    "fries|chips|french fries",
)
_NOT_DEEP_FRIED: Final = anywhere(
    "אפוי|אפויים|בתנור|אייר פרייר|טורטי?יה|שוקולד|קייל|פיש|דג|דגים"
    "|baked|oven|air fr(?:ied|yer)|tortilla|chocolate|kale|home|fish"
)


def _fries_are_fried(record: Record, line: MenuLine) -> Record:
    """Chips that are the dish are fried in deep oil."""
    if (
        record["item_type"] != "dish"
        or record["groups"][Group.DEEP_FRIED] == Role.CORE
        or Use.IS not in uses(line.name, _FRIES)
        or _NOT_DEEP_FRIED.search(line.text)
        or not has(record, "carb_body")
    ):
        return record
    fixed = put(record, {Group.DEEP_FRIED: Role.CORE})
    if not shown_by(record, Group.DEEP_FRIED):
        hit = find(*_FRIES).search(line.name)
        word = (hit["he"] or hit["en"]) if hit else ""
        fixed["evidence"] = {**fixed.get("evidence", {}), "deep_fried": word}
    return fixed


# --- Sugar ----------------------------------------------------------------------------

_LEMONADE: Final[Words] = (
    "לימונדה|לימונדת [א-ת]+|לימונענע|לימון נענע|לימונעדה|אייס לימון|ברד לימון",
    "lemonades?|limonana",
)
_NOT_SWEETENED: Final = re.compile(
    r"(?:ללא|בלי|נטול)(?: תוספת)? סוכר|זירו|דיאט|לא ממותק|סטיביה"
    r"|sugar[ \-]?free|(?:no|without)(?: added)? sugar|zero|diet|unsweetened|stevia",
    re.IGNORECASE,
)


def _sugar_of_a_lemonade(record: Record, line: MenuLine) -> Record:
    """There is no lemonade without sugar: lemon juice and water are no drink."""
    hit = find(*_LEMONADE).search(line.name)
    if (
        hit is None
        or record["item_type"] != "drink"
        or Use.IS not in uses(line.name, _LEMONADE)
        or _NOT_SWEETENED.search(line.everything)
        or "/" in line.name
    ):
        return record
    fixed = put(record, {Group.ADDED_SUGAR: Role.CORE})
    shown = shown_by(record, Group.ADDED_SUGAR) or hit["he"] or hit["en"]
    fixed["evidence"] = {**fixed.get("evidence", {}), "added_sugar": shown}
    fixed["sugar_kind"] = "other"
    fixed = change_facts(
        fixed, add=("carb_body",), drop=("keto_core", "adjustable_drink")
    )
    flags = [f for f in fixed["carb_flags"] if f != "check_sugar_or_starch"]
    return {**fixed, "carb_flags": flags, "carb_load": "high"}


# --- Milk -----------------------------------------------------------------------------

_NEVER_MILK: Final[Words] = (
    "סקורדליה|סקורדאליה|טום|טחינה|מטבוחה|חומוס|צ'ימיצ'ורי|סחוג|זחוג|אריסה|הריסה"
    "|טפנד|טפנאד|קפונטה|רומסקו|מוחמרה|גזפצ'ו|סלסה|סלסה ורדה|חריימה",
    "skordalia|toum|tahini|matbucha|hummus|chimichurri|zhu?g|schug|harissa|tapenade"
    "|caponata|romesco|muhammara|gazpacho|salsa verde",
)
"""Dips and sauces of oil, garlic, seeds or vegetables that no kitchen makes
with milk."""


def _no_milk_in_it(record: Record, line: MenuLine) -> Record:
    """Milk that is guessed only because of a dip that never has any."""
    said = shown_by(record, Group.DAIRY)
    if (
        record["groups"][Group.DAIRY] != Role.POSSIBLE
        or not said
        or _besides(_NEVER_MILK, said)
        or MILK.search(line.everything)
    ):
        return record
    return put(record, {Group.DAIRY: Role.NONE})


_MILK_SPREAD: Final = anywhere(
    "נוטלה|ממרח (?:שוקולד|אגוזי לוז)|ריבת חלב|שוקולד חלב|קינדר|לוטוס"
    "|nutella|chocolate spread|hazelnut spread|dulce de leche|milk chocolate"
)


def _milk_in_the_spread(record: Record, line: MenuLine) -> Record:
    """A chocolate spread is made with milk powder, so butter is not the only
    dairy of a bread basket that has both."""
    if (
        record["groups"][Group.DAIRY] == Role.NONE
        or record.get("dairy_kind") not in ("clarified", "butter", "low_lactose")
        or not _MILK_SPREAD.search(line.text)
        or Group.DAIRY in ruled_out(line.name, line.description, line.category)
    ):
        return record
    return {**record, "dairy_kind": "other"}


_SHAKSHUKA: Final[Words] = ("שקשוקה|שקשוקת", "shakshou?ka")
_CRUMBLED: Final = re.compile(
    r"\W*(?:(?:גבינת|גבינה)\s*)?(?:פטה|בולגרית|צאן|עיזים|עזים|חלומי|צפתית|לאבנה)\W*"
    r"|\W*(?:feta|goat'?s?|bulgarian|halloumi|labaneh?|labneh)(?: cheese)?\W*",
    re.IGNORECASE,
)


def _cheese_on_a_shakshuka(record: Record, line: MenuLine) -> Record:
    """The cheese that the description of a shakshuka lists is crumbled on at the
    end. One that the name has is what was ordered."""
    said = shown_by(record, Group.DAIRY)
    if (
        record["groups"][Group.DAIRY] != Role.CORE
        or Use.IS not in uses(line.name, _SHAKSHUKA)
        or not _CRUMBLED.fullmatch(said)
        or MILK.search(line.name)
    ):
        return record
    return put(record, {Group.DAIRY: Role.REMOVABLE})


# --- Protein --------------------------------------------------------------------------

_PIZZA: Final[Words] = ("פיצה|פיצת|פיצות|פיצטה", "pizzas?|pizzettas?")


def _protein_of_a_pizza(record: Record, line: MenuLine) -> Record:
    """The cheese of a pizza makes it medium (section 7)."""
    if (
        record["protein_level"] != "low"
        or record["item_type"] not in ("dish", "deal")
        or record["groups"][Group.DAIRY] != Role.CORE
        or record["groups"][Group.ADDED_SUGAR] == Role.CORE
        or Use.IS not in uses(line.text, _PIZZA)
    ):
        return record
    return {**record, "protein_level": "medium"}


_PASTA_OR_RICE: Final[Words] = (
    "פסטה|ספגטי|לינגוויני|פטוצ'יני|פנה|ניוקי|ריזוטו|רביולי|אורז|נודלס|אטריות|סושי|מאקי"
    "|נורימאקי|רול|קוסקוס",
    "pasta|spaghetti|linguine|fettuccine|penne|gnocchi|risotto|ravioli|rice|noodles?"
    "|sushi|(?:nori)?maki|rolls?|couscous",
)
_ANY_FLESH: Final = re.compile(
    r"עוף|פרגי|הודו|בקר|בשר|סטייק|טלה|כבש|אסאדו|סינטה|אנטריקוט|פילה|דג|סלמון|טונה"
    r"|שרימפס|קלמרי|פירות ים|chicken|beef|meat|steak|lamb|sirloin|fish|salmon|tuna"
    r"|shrimp|calamari|seafood|duck|ברווז",
    re.IGNORECASE,
)


def _pieces_in_a_pasta(record: Record, line: MenuLine) -> Record:
    """Meat or fish that only the description of a pasta, a rice or a roll names
    is a few pieces: medium (B3)."""
    if (
        record["item_type"] != "dish"
        or record["protein_level"] != "high"
        or not has(record, "carb_body")
        or record["groups"][Group.GRAINS] != Role.CORE
        or _ANY_FLESH.search(line.name)
        or not _ANY_FLESH.search(line.description)
        or not find(*_PASTA_OR_RICE).search(line.name)
    ):
        return record
    return {**record, "protein_level": "medium"}


BEFORE: Final = (
    _fish_by_name,
    _meat_dish_by_name,
    _pita_of_a_fattoush,
    _fried_plainly,
    _fried_potatoes,
    _fries_are_fried,
    _no_milk_in_it,
    _sugar_of_a_lemonade,
    _cheese_on_a_shakshuka,
)
AFTER: Final = (
    _protein_of_a_pizza,
    _bacon_of_a_blt,
    _flour_of_a_taco,
    _milk_in_the_spread,
    _pieces_in_a_pasta,
)


def before_the_table(record: Mapping[str, Any], line: MenuLine) -> Record:
    """``record`` corrected from the dish's name, before the bread rule and the
    table are read. A new object; ``record`` is not changed."""
    return taken(record, line, BEFORE)


def after_the_table(record: Mapping[str, Any], line: MenuLine) -> Record:
    """The same for what rests on the bread and on what the table added."""
    return taken(record, line, AFTER)
