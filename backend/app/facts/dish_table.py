"""What a dish usually hides and its menu does not write (D77).

A model reads a dish into facts, :func:`app.facts.repair.repair` mends the
record, and :func:`with_usual` then looks the dish up in :data:`ROWS`: a
moussaka usually has a white sauce, so dairy and gluten are at least
``possible`` in it and the app asks. It costs no model request.

**It only adds caution.** A role goes up (``none`` < ``possible`` <
``removable`` < ``core``) or stays; an asking flag is added, never dropped;
a kind of dairy only gets heavier. So no profile answers better than it did,
in a restaurant or in delivery mode (a test holds this).

**The menu's own word wins.** A group the menu offers a way round
(``option_exists``) is left alone. A dish the menu marks as a whole
(:data:`MARKS`: vegan, vegetarian, no gluten, no dairy, no sugar) is not
asked about the groups the mark rules out. "אופציה טבעונית" (a vegan option),
"לא טבעוני" and "גבינה טבעונית" (one part of the dish) are not such marks.

**It never breaks a record.** A record that
:func:`~app.facts.repair.answer_errors` refuses is returned as it came. Each
raise is checked with the same function: a ``core`` that would break the
record becomes ``possible``, and a raise that still breaks it is skipped.
No carb fact, ``carb_load`` or protein level is ever changed: where the
starch is, and how much, would be a guess.

**Words.** A Hebrew word may have the particles ו, ש, ה, ב, כ, ל, מ joined
before it and must end where the row says it ends, so "מוס" (mousse) is not
found in "מוסקה". Python's ``\\b`` is not used. A word after "ללא" or "בלי"
does not count.

A row's source is a page that was opened and says it, or
:data:`INFERENCE`: general kitchen knowledge nobody looked up.

Pure: no I/O, no clock, no network.
"""

import hashlib
import re
from collections.abc import Mapping
from dataclasses import dataclass
from functools import cache
from typing import Any, Final, Literal

from app.facts.names import ROLE_STRENGTH, SUBSETS, DairyKind, Group, Role
from app.facts.repair import answer_errors

INFERENCE: Final = "inference"
"""The source of a row that no opened page was found for."""

_HEBREW: Final = "\u0590-\u05ff"
_WIKI: Final = "https://en.wikipedia.org/wiki/"

Raises = tuple[tuple[Group, Role], ...]


@dataclass(frozen=True)
class Row:
    """One kind of dish and what it usually holds."""

    id: str
    """The row's name, for tests and people."""
    hebrew: str
    """The Hebrew words that name the dish, as regex alternatives. A space
    also matches a hyphen, and a geresh may be left out."""
    english: str
    """The same in English."""
    raises: Raises
    """The least role of each group. A narrower group takes its wider one
    with it."""
    reason: str
    """Why, in one line."""
    source: str = INFERENCE
    """The page that says so, or :data:`INFERENCE`."""
    where: Literal["name", "text"] = "name"
    """Where the words count: in the dish's name, or in its description
    too."""
    flags: tuple[str, ...] = ()
    """The asking flags of Keton's to raise."""
    dairy_kind: DairyKind = DairyKind.OTHER
    """Which dairy the row means, when it raises ``dairy``."""
    unless: str = ""
    """Words, anywhere in the dish, that make it another dish."""
    items: frozenset[str] = frozenset({"dish", "deal", "dip"})
    """The item types the row is about."""


def _maybe(*groups: Group) -> Raises:
    return tuple((group, Role.POSSIBLE) for group in groups)


def _always(*groups: Group) -> Raises:
    return tuple((group, Role.CORE) for group in groups)


_WHEAT: Final = (Group.GLUTEN, Group.GRAINS, Group.REFINED_GRAIN)
_FISH_SAUCE: Final = (Group.FISH_SEAFOOD, Group.SHELLFISH)
_ASK_SWEET: Final = ("check_sugar_or_starch",)
_ASK_BINDER: Final = ("check_binder",)

ROWS: Final[tuple[Row, ...]] = (
    # --- White sauces, cheese and cream -----------------------------------------
    Row(
        id="moussaka",
        hebrew="מוסקה|מוסאקה|מוסקת",
        english="moussaka",
        raises=_maybe(Group.DAIRY, Group.EGG, *_WHEAT),
        flags=_ASK_SWEET,
        reason="Many versions have a milk sauce on top, set with egg or flour.",
        source=_WIKI + "Moussaka",
    ),
    Row(
        id="bechamel",
        hebrew="בשמל|לזניה|לזניית|קנלוני",
        english="b[eé]chamel|lasagn[ae]|cannelloni",
        raises=_maybe(Group.DAIRY, *_WHEAT),
        flags=_ASK_SWEET,
        where="text",
        reason="A white sauce is butter, flour and milk; lasagne usually has it.",
    ),
    Row(
        id="creamy sides and sauces",
        hebrew="פירה|פולנטה|אלפרדו|רוזה",
        english="mashed potato(?:es)?|polenta|alfredo",
        raises=_maybe(Group.DAIRY),
        where="text",
        reason="Usually finished with butter, milk or cream.",
    ),
    Row(
        id="quiche",
        hebrew="קיש|קישים|פשטידה|פשטידת|פשטידות",
        english="quiches?",
        raises=_maybe(Group.EGG, Group.DAIRY, *_WHEAT),
        reason="The filling is set with egg and cream, in a crust or with flour.",
    ),
    Row(
        id="risotto",
        hebrew="ריזוטו",
        english="risotto",
        raises=_maybe(Group.DAIRY, Group.MEAT),
        dairy_kind=DairyKind.LOW_LACTOSE,
        reason="Butter and Parmesan are beaten in; the broth can be of meat.",
        source=_WIKI + "Risotto",
    ),
    Row(
        id="carbonara",
        hebrew="קרבונרה",
        english="carbonara",
        raises=_maybe(Group.EGG, Group.DAIRY, Group.MEAT, Group.PROCESSED_MEAT),
        reason="Egg, hard cheese (or cream) and cured meat.",
    ),
    Row(
        id="pesto",
        hebrew="פסטו",
        english="pesto",
        raises=_maybe(Group.DAIRY),
        dairy_kind=DairyKind.LOW_LACTOSE,
        where="text",
        reason="Usually made with Parmesan or pecorino.",
    ),
    Row(
        id="omelette",
        hebrew="חביתה|חביתת|אומלט|ביצים מקושקשות|ביצה מקושקשת|פרנץ' טוסט",
        english="omelett?es?|scrambled eggs?|french toast",
        raises=_maybe(Group.DAIRY),
        reason="Often beaten with milk or fried in butter.",
    ),
    # --- Dough, pastry and bread ------------------------------------------------
    Row(
        id="fresh pasta and gnocchi",
        hebrew="רביולי|טורטליני|לזניה|קרפלך|קרפלעך|ניוקי|פסטה טרייה",
        english="ravioli|tortellini|lasagn[ae]|kreplach|gnocchi|fresh pasta",
        raises=_maybe(Group.EGG, *_WHEAT),
        reason="The dough usually has egg, and gnocchi has flour in the potato.",
    ),
    Row(
        id="burekas and Yemenite pastry",
        hebrew="בורקס|בורקסים|בורקיטס|פילו|מלאווח|מלוואח|ג'חנון|כובאנה",
        english="bure[ck]as|filo|phyllo|malawach|jachnun|kubaneh",
        raises=_maybe(Group.DAIRY, Group.EGG),
        dairy_kind=DairyKind.BUTTER,
        reason="Butter may be in the layers, and egg on top or beside it.",
    ),
    Row(
        id="brioche",
        hebrew="בריוש",
        english="brioche",
        raises=_maybe(Group.EGG, Group.DAIRY),
        where="text",
        reason="The dough has eggs, butter and often milk; a burger's bun too.",
        source=_WIKI + "Brioche",
    ),
    # --- Shells and stuffings ---------------------------------------------------
    Row(
        id="egg roll and wheat dumplings",
        hebrew="אגרול|אגרולים|גיוזה|גיוזות|וונטון|וונטונים",
        english="egg rolls?|gyozas?|wontons?",
        raises=_always(*_WHEAT),
        unless="דפי אורז|דף אורז|בצק אורז|rice paper",
        reason="The shell is a wheat dough, and there is no dish without it.",
    ),
    Row(
        id="spring roll",
        hebrew="ספרינג רול|ספרינג רולס",
        english="spring rolls?",
        raises=(
            (Group.GRAINS, Role.CORE),
            (Group.REFINED_GRAIN, Role.CORE),
            (Group.GLUTEN, Role.POSSIBLE),
        ),
        reason="The shell is wheat dough, or rice paper when it is not fried.",
    ),
    Row(
        id="stuffed vine leaves",
        hebrew="עלי גפן|עלה גפן ממולא|דולמה|דולמות|דולמדס|יברק",
        english="(?:stuffed )?(?:vine|grape) leaves|dolmas?|dolmades",
        raises=(
            (Group.GRAINS, Role.CORE),
            (Group.REFINED_GRAIN, Role.CORE),
        ),
        unless="עטוף|עטופה|עטופים|עטופות|כבוש|כבושים|מוחמצים|wrapped|pickled",
        reason="Filled with seasoned rice, with or without minced meat.",
        source=_WIKI + "Dolma",
    ),
    Row(
        id="stuffed vegetables",
        hebrew=(
            "פלפל ממולא|פלפלים ממולאים|כרוב ממולא|קישוא ממולא|קישואים ממולאים"
            "|חציל ממולא|חצילים ממולאים|בצל ממולא|בצלים ממולאים"
            "|ירקות ממולאים|ממולאים"
        ),
        english="stuffed (?:peppers?|cabbage|zucchini|eggplants?|onions?|vegetables)",
        raises=_maybe(Group.GRAINS, Group.REFINED_GRAIN, Group.MEAT),
        flags=_ASK_SWEET,
        unless="פטריות ממולאות|עלי גפן|תמרים|גבינה|גבינות|cheese",
        reason="The common filling is minced meat and rice.",
        source=_WIKI + "Dolma",
    ),
    Row(
        id="mafrum",
        hebrew="מפרום|מפרומים",
        english="mafrou?m",
        raises=_maybe(Group.EGG, *_WHEAT),
        flags=_ASK_SWEET,
        reason="Usually dipped in flour and egg before it is fried.",
    ),
    Row(
        id="kubbeh",
        hebrew="קובה|קובות",
        english="kubb?eh|kibbeh",
        raises=_maybe(Group.MEAT, *_WHEAT),
        flags=_ASK_SWEET,
        reason="The shell is bulgur, farina or rice; the filling is usually meat.",
        source=_WIKI + "Kibbeh",
    ),
    Row(
        id="bulgur salads and mujaddara",
        hebrew="טאבולה|טבולה|מג'דרה|מג'דרא",
        english="tabb?ou?leh?|mujadd?ara",
        raises=_maybe(Group.GLUTEN, Group.GRAINS),
        unless="קינואה|כרובית|quinoa|cauliflower",
        reason="Tabbouleh is bulgur, which is wheat; some mujaddara is too.",
    ),
    # --- Binders and coatings ---------------------------------------------------
    Row(
        id="kebab, sausage and falafel",
        hebrew="קבב|קבבים|קבבוני|נקניקיה|נקניקייה|נקניקיות|נקניקיית|פלאפל",
        english="kebabs?|sausages?|falafel",
        raises=_maybe(*_WHEAT),
        flags=_ASK_BINDER,
        reason="The mix is often held together with flour or breadcrumbs.",
    ),
    Row(
        id="patties and dumplings in broth",
        hebrew=(
            "קציצה|קציצות|קציצת|כופתה|כופתאות|לביבה|לביבות|לאטקס|לטקס"
            "|קניידלך|קניידלעך|כדורי בשר"
        ),
        english="meatballs?|patty|patties|fritters?|latkes?|matz[ao]h? balls?",
        raises=_maybe(Group.EGG, *_WHEAT),
        flags=_ASK_BINDER,
        reason="Egg and breadcrumbs, flour or matzo meal hold them together.",
    ),
    Row(
        id="breaded and battered",
        hebrew="שניצל|שניצלים|שניצלונים|פנקו|טמפורה|פירורי לחם",
        english="schnitzels?|panko|tempura|breadcrumbs",
        raises=_maybe(Group.EGG, *_WHEAT),
        where="text",
        reason="The coating is flour or crumbs, and egg holds it on.",
    ),
    Row(
        id="gefilte fish",
        hebrew="גפילטע פיש|גפילטע|גפילטה|גפילטה פיש",
        english="gefilte(?: fish)?",
        raises=_maybe(Group.EGG, Group.ADDED_SUGAR, *_WHEAT),
        flags=_ASK_SWEET,
        reason="Mixed with egg and matzo or bread crumbs; some make it sweet.",
        source=_WIKI + "Gefilte_fish",
    ),
    Row(
        id="crab sticks",
        hebrew="קאני|סורימי|מקלות סרטן|מקל סרטן",
        english="surimi|kani|crab sticks?",
        raises=_maybe(Group.FISH_SEAFOOD, Group.SHELLFISH, Group.EGG, *_WHEAT),
        where="text",
        # "מקאני" (makhani) reads as "from kani".
        unless="מקאני",
        reason="Fish paste, often with wheat, egg white and crab flavouring.",
        source=_WIKI + "Crab_stick",
    ),
    # --- Soups and gravies ------------------------------------------------------
    Row(
        id="soup",
        hebrew="מרק|מרקים",
        english="soups?",
        raises=_maybe(Group.MEAT),
        unless="מרק מיסו|מרק פירות|מיסו|miso|fruit soup",
        reason="A soup is often cooked on meat or chicken stock.",
    ),
    Row(
        id="cream soup and onion soup",
        hebrew="מרק קרם|מרק בצל|מרק שמנת|צ'אודר",
        english="cream of|cream soup|onion soup|chowder",
        raises=_maybe(Group.DAIRY, *_WHEAT),
        flags=_ASK_SWEET,
        reason="Often thickened with flour, with cream or cheese.",
    ),
    Row(
        id="gravy",
        hebrew="דמי גלאס|דמיגלאס|גרייבי",
        english="gravy|demi ?glace",
        raises=_maybe(Group.MEAT, *_WHEAT),
        flags=_ASK_SWEET,
        where="text",
        reason="Meat stock, often thickened with flour.",
    ),
    # --- Dressings and sauces ---------------------------------------------------
    Row(
        id="caesar",
        hebrew="קיסר|סיזר",
        english="caesar",
        raises=_maybe(Group.FISH_SEAFOOD, Group.EGG, Group.DAIRY, *_WHEAT),
        dairy_kind=DairyKind.LOW_LACTOSE,
        where="text",
        reason="Egg, anchovy or Worcestershire, Parmesan and croutons.",
        source=_WIKI + "Caesar_salad",
    ),
    Row(
        id="mayonnaise sauces",
        hebrew="איולי|אלף האיים|רוטב טרטר|רמולד|קולסלאו",
        english="aioli|thousand island|tartar sauce|remoulade|coleslaw",
        raises=_maybe(Group.EGG),
        where="text",
        reason="They are made of mayonnaise, which is egg.",
    ),
    Row(
        id="sweetened sauces",
        hebrew="ברביקיו|צ'ילי מתוק|קטשופ|קולסלאו|רוטב הבית",
        english="bbq|barbecue sauce|sweet chill?i|ketchup|coleslaw|house sauce",
        raises=_maybe(Group.ADDED_SUGAR),
        flags=_ASK_SWEET,
        where="text",
        reason="These sauces usually have sugar, and a house sauce may.",
    ),
    # --- Japan, China and Korea -------------------------------------------------
    Row(
        id="teriyaki and hoisin",
        hebrew="טריאקי|טריקי|הויסין|הוי סין|בולגוגי",
        english="teriyaki|hoisin|bulgogi",
        raises=_maybe(Group.ADDED_SUGAR, Group.GLUTEN, Group.LEGUMES),
        flags=_ASK_SWEET,
        where="text",
        reason="Soy (brewed with wheat) and sugar.",
    ),
    Row(
        id="ponzu",
        hebrew="פונזו",
        english="ponzu",
        raises=_maybe(
            Group.FISH_SEAFOOD, Group.ADDED_SUGAR, Group.GLUTEN, Group.LEGUMES
        ),
        flags=_ASK_SWEET,
        where="text",
        reason="Sweet rice wine and tuna flakes, often mixed with soy sauce.",
        source=_WIKI + "Ponzu",
    ),
    Row(
        id="miso soup",
        hebrew="מרק מיסו|מיסו",
        english="miso soup|miso",
        raises=_maybe(Group.FISH_SEAFOOD, Group.LEGUMES),
        reason="The stock is usually of dried sardines or bonito; miso is soy.",
        source=_WIKI + "Miso_soup",
    ),
    Row(
        id="ramen",
        hebrew="ראמן|רמן|טונקוטסו",
        english="ramen|tonkotsu",
        raises=_maybe(Group.MEAT, Group.FISH_SEAFOOD, Group.EGG, *_WHEAT),
        flags=_ASK_SWEET,
        reason="Wheat noodles in chicken or pork stock, often with bonito.",
        source=_WIKI + "Ramen",
    ),
    Row(
        id="kimchi",
        hebrew="קימצ'י",
        english="kimchi",
        raises=_maybe(*_FISH_SAUCE),
        where="text",
        reason="Seasoned with salted seafood, shrimp or fish sauce.",
        source=_WIKI + "Kimchi",
    ),
    Row(
        id="wok noodles and fried rice",
        hebrew=(
            "מוקפץ|מוקפצת|נודלס מוקפצים|נודלס|יאקיסובה|נאסי גורנג|אורז מטוגן|צ'או מיין"
        ),
        english="stir fr(?:y|ied)|noodles|yakisoba|nasi goreng|fried rice|chow mein",
        raises=_maybe(
            Group.ADDED_SUGAR,
            Group.GLUTEN,
            Group.LEGUMES,
            Group.EGG,
            *_FISH_SAUCE,
        ),
        flags=_ASK_SWEET,
        reason="Soy and oyster sauce with sugar; egg in the noodles or the rice.",
    ),
    Row(
        id="sushi and poke",
        hebrew="סושי|מאקי|ניגירי|פוקי|פוקה",
        english="sushi|maki|nigiri|poke",
        raises=_maybe(Group.ADDED_SUGAR),
        flags=_ASK_SWEET,
        reason="Sushi rice is seasoned with vinegar and sugar.",
    ),
    # --- Thailand ---------------------------------------------------------------
    Row(
        id="pad thai",
        hebrew="פאד תאי|פד תאי|פאדתאי|פדתאי",
        english="pad thai",
        raises=_maybe(Group.EGG, Group.LEGUMES, Group.ADDED_SUGAR, *_FISH_SAUCE),
        flags=_ASK_SWEET,
        reason="Egg, peanuts, fish sauce, dried shrimp and palm sugar.",
        source=_WIKI + "Pad_thai",
    ),
    Row(
        id="Thai stir-fry",
        hebrew="פאד|פד|קפאו|קאפאו|קא פאו",
        english="pad|kapr?ao|kra ?pao",
        raises=_maybe(Group.ADDED_SUGAR, Group.GLUTEN, Group.LEGUMES, *_FISH_SAUCE),
        flags=_ASK_SWEET,
        reason="Fish, oyster and soy sauce with a little sugar.",
    ),
    Row(
        id="Thai curry, soup and papaya salad",
        hebrew=(
            "קארי אדום|קארי ירוק|קארי צהוב|קארי תאילנדי|פאנאנג|מאסאמן|מסאמן"
            "|קאו סוי|טום יאם|טום קה|סום טאם|סלט פפאיה"
        ),
        english=(
            "(?:red|green|yellow|thai) curry|panang|massaman|khao soi|tom yum"
            "|tom kha|som tam|papaya salad"
        ),
        raises=_maybe(Group.ADDED_SUGAR, *_FISH_SAUCE),
        flags=_ASK_SWEET,
        reason="Fish sauce, dried shrimp or shrimp paste, and palm sugar.",
        # The page is about the salad; the curries and soups are inference.
        source=_WIKI + "Green_papaya_salad",
    ),
    # --- India ------------------------------------------------------------------
    Row(
        id="makhani",
        hebrew="מקאני|מאקני|מקהאני|מקני|באטר צ'יקן",
        english="makhani|butter chicken",
        raises=_always(Group.DAIRY),
        reason="Made with butter and cream.",
        source=_WIKI + "Dal_makhani",
    ),
    Row(
        id="yogurt curries and naan",
        hebrew="רוגן ג'וש|רוגאן ג'וש|קורמה|טיקה|טנדורי|נאן",
        english="rogan josh|korma|tikka|tandoori|naan",
        raises=_maybe(Group.DAIRY),
        reason="The marinade, the sauce or the dough usually has yogurt.",
    ),
    # --- Desserts and drinks ----------------------------------------------------
    Row(
        id="set desserts",
        hebrew="פנה קוטה|פנקוטה|מוס|בוואריה|קרם בוואריה|עוגת גבינה|צ'יזקייק",
        english="panna ?cotta|mousse|bavarois|cheesecake",
        raises=_maybe(Group.GELATIN),
        unless="אפוי|אפויה|baked",
        reason="Often set with gelatin; a baked cheesecake is not.",
    ),
    Row(
        id="tiramisu",
        hebrew="טירמיסו",
        english="tiramisu",
        raises=_maybe(Group.EGG, Group.DAIRY, Group.ADDED_SUGAR, *_WHEAT),
        flags=_ASK_SWEET,
        reason="Ladyfingers, egg yolks, mascarpone and sugar.",
        source=_WIKI + "Tiramisu",
    ),
    Row(
        id="cakes, custards and ice cream",
        hebrew=(
            "סופלה|פונדנט|בראוניז|קרם ברולה|מוס שוקולד|גלידה|פנקייק|פנקייקס"
            "|קרפ|וופל בלגי|עוגת שוקולד"
        ),
        english=(
            "souffl[eé]|fondant|brownies?|cr[eè]me br[uû]l[eé]e|chocolate mousse"
            "|ice cream|pancakes?|cr[eê]pes?|waffles?|chocolate cake"
        ),
        raises=_maybe(Group.EGG, Group.DAIRY),
        reason="Usually made with eggs, and with butter, milk or cream.",
    ),
    Row(
        id="iced coffee, shakes and chai",
        hebrew="אייס קפה|קפה קר|ברד קפה|מילקשייק|מילק שייק|צ'אי לאטה|לימונענע",
        english="iced? coffee|iced latte|frapp[eé]|milk ?shakes?|chai latte|lemonade",
        raises=_maybe(Group.ADDED_SUGAR),
        flags=_ASK_SWEET,
        items=frozenset({"drink", "dish"}),
        reason="Usually sweetened before it is served.",
    ),
)
"""What to raise, by kind of dish. A dish may match several rows."""


@dataclass(frozen=True)
class Mark:
    """A restaurant's own word on a whole dish."""

    words: str
    """The words, as regex alternatives."""
    rules_out: frozenset[Group]
    """The groups the table then leaves alone."""


_MEAT: Final = frozenset({Group.MEAT, Group.PROCESSED_MEAT})

MARKS: Final[tuple[Mark, ...]] = (
    Mark(
        "טבעוני|טבעונית|טבעוניים|טבעוניות|vegan",
        _MEAT
        | {
            Group.FISH_SEAFOOD,
            Group.SHELLFISH,
            Group.EGG,
            Group.DAIRY,
            Group.HONEY,
            Group.GELATIN,
        },
    ),
    # Some kitchens call a dish with fish or gelatin vegetarian: still ask.
    Mark("צמחוני|צמחונית|צמחוניים|צמחוניות|vegetarian", _MEAT),
    Mark("ללא גלוטן|נטול גלוטן|נטולת גלוטן|gluten free", frozenset({Group.GLUTEN})),
    Mark("ללא חלב|ללא מוצרי חלב|dairy free", frozenset({Group.DAIRY})),
    Mark(
        "ללא סוכר|ללא תוספת סוכר|sugar free|no added sugar",
        frozenset({Group.ADDED_SUGAR}),
    ),
)
"""The marks that switch a row's groups off."""

_NOT_THE_DISH: Final = re.compile(
    rf"(?<![{_HEBREW}])[והבל]?(?:אופצי|אפשר|ניתן|גרס|לבחיר|בחיר|תוספת|להוסיף|להמיר)"
    r"|\b(?:options?|optional|available|can be|version|choice|choose|add)\b",
    re.IGNORECASE | re.ASCII,
)
"""Words that make a mark an offer. They void the marks of their own field:
the name, the description or the category."""

_NEGATION: Final = frozenset({"לא", "אינו", "אינה", "אינם", "not", "non", "isn't"})
_PART: Final = re.compile(
    "(?:ב|ל|ו|עם|ה)?(?:גבינ|רוטב|מיונז|שמנת|חמאה|לחמני|לחם|פיתה|קצפת|גלידה)"
    "|ב|עם|with|cheese|sauce|mayo|bun|bread|cream|butter",
    re.IGNORECASE,
)
"""What a word before the mark starts with when the mark is about one part
of the dish: "ברוטב טבעוני", "גבינה טבעונית". It is not read on the first
word: a dish called "גלידה טבעונית" is a vegan ice cream."""

_ENDS: Final = re.compile(r"[,.;|()\[\]\n•*/–—]|(?<=\s)-(?=\s)")
_WORD: Final = re.compile(r"[^\W\d_]+(?:['’׳\"״][^\W\d_]+)*")


def _spelled(words: str) -> str:
    """A row's words, with a hyphen for a space and any or no geresh."""
    return words.replace("'", "['’׳]?").replace(" ", r"[\s\-־]+")


@cache
def _pattern(hebrew: str, english: str) -> re.Pattern[str]:
    before = rf"(?<!ללא )(?<!בלי )(?<!without )(?<![{_HEBREW}])[ושהבכלמ]{{0,3}}"
    return re.compile(
        rf"{before}(?P<he>{_spelled(hebrew)})(?!['’׳\"״]?[{_HEBREW}])"
        rf"|(?<!without )(?<![A-Za-z])(?P<en>{_spelled(english)})(?![A-Za-z])",
        re.IGNORECASE,
    )


@cache
def _anywhere(words: str) -> re.Pattern[str]:
    return re.compile(
        rf"(?<![{_HEBREW}A-Za-z])[ושהבכלמ]{{0,3}}(?:{_spelled(words)})"
        rf"(?![{_HEBREW}A-Za-z])",
        re.IGNORECASE,
    )


@cache
def _at_the_end(words: str) -> re.Pattern[str]:
    return re.compile(rf"(?:^|(?<= ))(?:{words})$", re.IGNORECASE)


def _ruled_out(name: str, description: str, category: str) -> frozenset[Group]:
    """The groups that the menu's own marks say are not in the dish.

    A mark is the end of a phrase: "מוסקה טבעונית" as a name, or a phrase of
    its own, "טבעוני", in a description. A longer phrase of a description
    ("קציצות ברוטב טבעוני") is not read as a mark: it may be about one part.
    """
    found: set[Group] = set()
    for field, whole_only in ((name, False), (category, False), (description, True)):
        if _NOT_THE_DISH.search(field):
            continue
        for phrase in _ENDS.split(field.replace(" וללא ", ", ללא ")):
            words = _WORD.findall(phrase)
            if not words or not _NEGATION.isdisjoint(w.lower() for w in words):
                continue
            joined = " ".join(words)
            for mark in MARKS:
                hit = _at_the_end(mark.words).search(joined)
                if hit is None:
                    continue
                before = joined[: hit.start()].split()
                if whole_only and before not in ([], ["מנה"], ["המנה"]):
                    continue
                if len(before) > 1 and _PART.match(before[-1]):
                    continue
                found |= mark.rules_out
    return frozenset(found)


def _raised(
    record: dict[str, Any], group: Group, role: Role, row: Row, words: str
) -> dict[str, Any]:
    """``record`` with ``group``, and the wider group it is part of, at
    ``role`` or stronger."""
    fixed = {**record, "groups": dict(record["groups"])}
    if "evidence" in record:
        fixed["evidence"] = dict(record["evidence"])
    groups = fixed["groups"]
    for each in (group, *(wide for narrow, wide in SUBSETS if narrow == group)):
        if ROLE_STRENGTH[groups[each]] > ROLE_STRENGTH[role]:
            continue
        if groups[each] == Role.NONE:
            fixed.setdefault("evidence", {})[each.value] = words
        groups[each] = role.value
        if each is Group.DAIRY:
            kinds = list(DairyKind)
            given = DairyKind(record.get("dairy_kind", "none"))
            fixed["dairy_kind"] = max(given, row.dairy_kind, key=kinds.index).value
        if each is Group.ADDED_SUGAR and record.get("sugar_kind", "none") == "none":
            fixed["sugar_kind"] = "other"
    return fixed


def _applied(
    record: dict[str, Any], row: Row, words: str, off: frozenset[Group]
) -> dict[str, Any]:
    for flag in row.flags:
        if flag not in record["carb_flags"]:
            asked = {**record, "carb_flags": [*record["carb_flags"], flag]}
            if not answer_errors(asked):
                record = asked
    offered = record.get("option_exists", [])
    for group, least in row.raises:
        wider = {wide for narrow, wide in SUBSETS if narrow == group}
        if group in off or not {group, *wider}.isdisjoint(offered):
            continue
        for role in dict.fromkeys((least, Role.POSSIBLE)):
            raised = _raised(record, group, role, row, words)
            if not answer_errors(raised):
                record = raised
                break
    return record


def rows_for(name: str, description: str = "") -> list[tuple[Row, str]]:
    """The rows a dish matches, each with the dish's own words that did."""
    text = f"{name}\n{description}"
    found: list[tuple[Row, str]] = []
    for row in ROWS:
        hit = _pattern(row.hebrew, row.english).search(
            name if row.where == "name" else text
        )
        if hit and not (row.unless and _anywhere(row.unless).search(text)):
            found.append((row, hit["he"] or hit["en"]))
    return found


def with_usual(
    record: Mapping[str, Any], *, name: str, description: str = "", category: str = ""
) -> dict[str, Any]:
    """``record``, already mended, with what such a dish usually hides
    (module docstring). A new object; ``record`` is not changed."""
    fixed = dict(record)
    if answer_errors(fixed):
        return fixed
    off = _ruled_out(name, description, category)
    for row, words in rows_for(name, description):
        if fixed["item_type"] in row.items:
            fixed = _applied(fixed, row, words, off)
    return fixed


TABLE_FINGERPRINT: Final = hashlib.sha256(
    repr(
        [
            (r.id, r.hebrew, r.english, r.raises, r.where, r.flags, r.dairy_kind)
            + (r.unless, sorted(r.items))
            for r in ROWS
        ]
        + [(m.words, sorted(m.rules_out)) for m in MARKS]
    ).encode("utf-8")
).hexdigest()
"""Changes with the table, so that facts kept under an older one are read
again (:attr:`app.services.facts_extract.ModelExtractor.fingerprint`)."""
