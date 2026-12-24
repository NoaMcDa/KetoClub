"""What a dish usually hides and its menu does not write (D77).

A model reads a dish into facts, :func:`app.facts.repair.repair` mends the
record, and :func:`with_usual` then looks the dish up in :data:`ROWS`: a
moussaka usually has a white sauce, so dairy and gluten are at least
``possible`` in it and the app asks. It costs no model request.

**It only adds caution.** A role goes up (``none`` < ``possible`` <
``removable`` < ``core``) or stays; an asking flag is added, never dropped;
a kind of dairy only gets heavier. So no profile answers better than it did,
in a restaurant or in delivery mode (a test holds this).

**Written here, hidden there** (D78). A role holds one place, the strongest:
in a falafel in a pita, the pita. When a row's guess is about another part of
the dish than the one that is written, the group also goes into the record's
``also_possible``, and the waiter hears both: without the pita, and is there
flour in the mix. A row's :attr:`Row.apart` names the groups for which the
written part and the guess are the same food (the croutons of a Caesar).
Dairy also says of which kind the hidden part is, because a mozzarella that
lactose-free accepts can lie over a white sauce it avoids.

**A potato** is in no ingredient group. ``potato`` says that the dish's words
name one, for the note paleo gives (D78).

**The menu's own word wins.** The role of a group the menu offers a way round
(``option_exists``) is left alone, and nothing else is asked of it when the
offer names the whole group ("ניתן ללא גלוטן"). A dish the menu marks as a whole
(:data:`app.facts.menu_words.MARKS`: vegan, vegetarian, no gluten, no dairy, no
sugar) is not asked about the groups the mark rules out. "אופציה טבעונית" (a
vegan option), "לא טבעוני" and "גבינה טבעונית" (one part of the dish) are not
such marks.
One exception (D78): a dish marked vegan that itself names honey, fish sauce,
oyster sauce or shrimp paste is asked about it.

**It never breaks a record.** A record that
:func:`~app.facts.repair.answer_errors` refuses is returned as it came. Each
raise is checked with the same function: a ``core`` that would break the
record becomes ``possible``, and a raise that still breaks it is skipped.
No carb fact, ``carb_load`` or protein level is ever changed: where the
starch is, and how much, would be a guess.

**Words** are looked up as :mod:`app.facts.menu_words` says. A row does not
read what the menu offers instead ("vegan option: tempura", D80): it is not in
the dish as it comes.

A row's source is a page that was opened and says it, or
:data:`INFERENCE`: general kitchen knowledge nobody looked up.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Iterator, Mapping
from dataclasses import dataclass
from typing import Any, Final, Literal

from app.facts.menu_words import (
    KETO,
    MARKS,
    Use,
    anywhere,
    called,
    find,
    heard,
    offers,
    ruled_out,
    uses,
)
from app.facts.names import ROLE_STRENGTH, SUBSETS, DairyKind, Group, Role
from app.facts.repair import answer_errors

INFERENCE: Final = "inference"
"""The source of a row that no opened page was found for."""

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
    unless_named: str = ""
    """The same, in the dish's name only."""
    unless_called: str = ""
    """What the menu calls the dish itself, in its name, its description or its
    heading, when the row does not hold (:func:`app.facts.menu_words.called`)."""
    beside_too: bool = True
    """Whether the name's words count when they are not the dish but something
    beside it: "קפה ועוגה" (coffee and cake). A row that only asks reads them."""
    items: frozenset[str] = frozenset({"dish", "deal", "dip"})
    """The item types the row is about."""
    apart: frozenset[Group] = frozenset()
    """The groups for which a part the menu writes is the very food the row
    guesses at, so it is not also hidden elsewhere."""


def _maybe(*groups: Group) -> Raises:
    return tuple((group, Role.POSSIBLE) for group in groups)


def _always(*groups: Group) -> Raises:
    return tuple((group, Role.CORE) for group in groups)


def _written(*groups: Group) -> frozenset[Group]:
    """For :attr:`Row.apart`."""
    return frozenset(groups)


_WHEAT: Final = (Group.GLUTEN, Group.GRAINS, Group.REFINED_GRAIN)
_FISH_SAUCE: Final = (Group.FISH_SEAFOOD, Group.SHELLFISH)
_ASK_SWEET: Final = ("check_sugar_or_starch",)
_ASK_BINDER: Final = ("check_binder",)

# --- Cakes and other sweets of batter or pastry ------------------------------------

_PIE: Final = ("פאי|פאיים|טארט|טארטים|טארטלט|טארטלטים|טארטלטות", "pies?|tartes?")
_TART: Final = r"tarts?(?!\s(?:cherry|cherries|apples?|berry|berries)\b)|tartlets?"
"""Not "tart cherry", where the word is about a taste."""
_BAKED_SWEETS: Final = (
    f"עוגה|עוגת|עוגות|עוגיה|עוגייה|עוגית|עוגיית|עוגיות|{_PIE[0]}|בראוני|בראוניז"
    "|אקלר|אקלרים|קאפקייק|קאפקייקס|מאפין|מאפינס|פחזנית|פחזניות|פרופיטרול"
    "|פרופיטרולים|סופגניה|סופגנייה|סופגניות|דונאט|דונאטס|צ'ורוס|קרואסון|קרואסונים"
    "|שטרודל|רוגלך|באבקה|בקלאווה|כנאפה|קנולי|פנקייק|פנקייקס|וופל",
    f"cakes?|{_PIE[1]}|{_TART}|cookies?|brownies?|[eé]clairs?|cupcakes?|muffins?"
    "|profiteroles?|doughnuts?|donuts?|churros?|croissants?|strudels?|rugelach"
    r"|babkas?|baklava|kn?una?feh|knafeh|cannoli|pancakes?|waffles?(?!\sfries)",
)
"""Sweets whose batter or pastry is of wheat flour, Hebrew and English."""
_LITTLE_FLOUR: Final = (
    "צ'יזקייק|סופלה|פונדנט|פאדג'|קרפ|קרפים",
    "cheesecakes?|souffl[eé]s?|fondants?|fudge|cr[eê]pes?",
)
"""Sweets that have little flour or none, or that some bake with none."""

_NOT_A_CAKE_TEXT: Final = "פאי דנג|פאי דאנג|רועים|קוטג' פאי|shepherd'?s|cottage pie"
_NOT_A_CAKE: Final = (
    '(?:עוגת|עוגות|עוגיות) (?:ה)?(?:אורז|תפוחי? אדמה|תפו["״]א|דג|דגים|סרטן|סרטנים'
    "|בשר|סלמון|טונה|עוף|שרימפס)"
    "|(?:rice|(?<!sweet\\s)potato|fish|crab|salmon|tuna|cod|shrimp|prawn|lobster"
    "|seafood|meat|beef|chicken|turkey|lamb)(?: (?:and|&) [a-z]+)? cakes?"
)
"""Rice cakes, a potato cake, and cakes of fish, crab or meat."""

_NUT: Final = "(?:שקדים|שקד|פיסטוק|פיסטוקים|אגוזים|אגוזי [א-ת]+|פקאן|קשיו|קוקוס)"
_NUT_EN: Final = (
    "(?:almonds?|pistachios?|hazelnuts?|walnuts?|pecans?|cashews?|macadamias?|nuts?"
    "|coconut)"
)
_OTHER_FLOUR: Final = (
    "(?:אורז|תירס|טף|כוסמת|קינואה|חומוס|טפיוקה|קסאווה|תפוחי אדמה)",
    "(?:rice|corn|teff|buckwheat|quinoa|chickpea|tapioca|cassava)",
)
_BASE_OF_NUTS: Final = (
    f"(?:תחתית|בסיס|קלתית|קמח)(?: של)? (?:מ|ה)?{_NUT}|קמח {_OTHER_FLOUR[0]}"
    f"|{_NUT_EN} (?:flour|meal|base|crust)"
    f"|(?:base|crust|flour)(?: made)? (?:of|from) (?:[a-z]+ )?{_NUT_EN}"
    f"|{_OTHER_FLOUR[1]} flour"
)
"""A flour or a base that is not of wheat, as far as the menu says."""
_NAMED_WITH_LITTLE_FLOUR: Final = (
    # A cake of almonds; a pecan pie has a crust of dough.
    f"(?:עוגת|עוגות) (?:ה)?{_NUT}|(?:עוגיות|עוגיית|עוגית) (?:שקדים|קוקוס)"
    rf"|(?<!and\s)(?<!&\s){_NUT_EN} cakes?|(?:almond|coconut) cookies?"
    "|(?:עוגת|עוגות) (?:ה)?(?:גבינה|גבינות|ריקוטה|גלידה|מוס|פולנטה)|באסקית"
    "|(?:עוגה|עוגת|עוגות)[^,\\n]{0,30} (?:קרה|קרות)"
    "|cheesecakes?|(?:cheese|ricotta|mousse|ice cream|frozen|icebox|cold|no bake"
    "|polenta) cakes?|צ'יזקייק|סופלה|פונדנט|souffl[eé]s?|fondants?"
    "|עוגת פאדג'|עוגת שוקולד פאדג'|fudge cakes?"
    "|מאפינ?ס? ביצים|egg muffins?|פאי דגים|פאי תפוחי אדמה|fish pies?"
    r"|(?<!sweet\s)potato (?:pies?|pancakes?|waffles?|doughnuts?|donuts?)"
    "|(?:פנקייק|פנקייקס|וופל) (?:אורז|תפוחי אדמה|כוסמת)"
    "|(?:rice|corn|buckwheat|mochi) (?:cakes?|pancakes?|waffles?|donuts?|doughnuts?)"
    # The dish is an ice cream or a drink, and the sweet is its flavour.
    "|(?:גלידה|גלידת|שייק|מילקשייק|מוס|פרפה|סמיפרדו|יוגורט|סורבה|קפה|לאטה|קרם|רוטב)"
    rf"[^,\n]{{0,30}}(?<![א-ת])(?:{_BAKED_SWEETS[0]})"
    f"|(?:{_BAKED_SWEETS[1]})(?: (?!(?:with|and|in|on|over|plus|or)\\b)[a-z]+)?"
    " (?:ice cream|gelato|milk ?shakes?|shakes?|smoothies?|frapp[eé]s?|lattes?|coffee"
    "|sundaes?|parfaits?|mousse|yogh?urt|cocktails?|martinis?|sauce|syrup|butter)"
    "|cookies? (?:and|&|n) cream"
)
"""Names whose flour stays a question."""

_NO_GLUTEN: Final = (
    "(?:ללא|בלי|נטול|נטולת|נטולי|נטולות) גלוטן|gluten free|(?:without|no) gluten"
)
_NO_FLOUR: Final = (
    "(?:ללא|בלי|נטול|נטולת|נטולי|נטולות) (?:כל )?קמח|(?:במקום|instead of) (?:קמח|flour)"
    "|flourless|flour free|(?:without|no) (?:any )?flour"
)
_NO_FLOUR_AT_ALL: Final = rf"(?:{_NO_FLOUR})(?!\s(?:לבן|חיטה|תירס|סויה))"
_NOT_WHITE: Final = (
    "(?:קמח|חיטה) (?:[א-ת]+ )?(?:מלא|מלאה)|כוסמין|שיפון"
    "|(?:ללא|בלי) קמח לבן|(?:without|no) white flour"
    "|whole ?(?:wheat|grain|meal)|spelt|rye"
)
"""Flour that is of wheat or its kin and is not refined, or may not be."""

_THAI_CURRY: Final = (
    "קארי אדום|קארי ירוק|קארי צהוב|קארי תאילנדי|פאנאנג|מאסאמן|מסאמן",
    "(?:red|green|yellow|thai) curry|panang|massaman",
)
_ROOTS: Final = (
    '(?:תפוחי? אדמה|תפו["״]א|בטטה|בטטות|כרובית|סלרי|שורש סלרי|ירקות|ירקות שורש|שורשים'
    "|דלעת|גזר"
    "|אפונה|תירס|פטריות|ארטישוק|ארטישוק ירושלמי|קולורבי|לפת|סלק|שומר|פול|שעועית"
    "|ברוקולי)",
    "(?:potato|sweet potato|cauliflower|celeriac|celery root|root vegetables?|pumpkin"
    "|squash|carrot|pea|corn|mushroom|artichoke|sunchoke|kohlrabi|parsnip|turnip|beet"
    "|beetroot|fennel|fava|bean|broccoli)",
)
"""Vegetables that are mashed with butter or milk."""
_BATTER: Final = (
    "פנקייק|פנקייקס|פנקייקים|וופל|וופלים|וופל בלגי|קרפ|קרפים|בלינצ'ס|בלינצ'סים|בליני",
    "pancakes?|waffles?|cr[eê]pes?|blintz(?:es)?|blinis?|blinys?",
)
_NOT_A_BATTER: Final = (
    "גביע|גביעי|(?:פנקייק|פנקייקס|וופל) (?:אורז|תפוחי? אדמה|בצל|בצל ירוק|קימצ'י|קוריאני"
    "|יפני|סיני|ירקות|בטטה|חומוס)|אוקונומיאקי|פאג'ון"
    "|(?:potato|sweet potato|scallion|green onion|kimchi|korean|japanese|chinese|rice"
    "|mung bean|seafood|zucchini|vegetable|moo shu|duck) (?:pancakes?|crepes?|waffles?)"
    "|waffle (?:cones?|fries)|pancake wraps?|peking duck.*"
)
"""Pancakes of another batter, and a cone."""
_COOKED_ANOTHER_WAY: Final = (
    "על הגריל|בגריל|גריל|צלוי|צלויים|צלויות|צרוב|צרובים|צרובה|פלנצ'ה|על האש|על הפחמים"
    "|מאודה|מבושל|מוקפץ|מוקפצים|מוקפצת|ממולא|ממולאים|אפוי|בתנור|ברוטב|רוטב עגבניות"
    "|חמאה|חמאת"
    "|חמאת שום|שום ויין|יין לבן|סלט|סביצ'ה|פסטה|לינגוויני|ספגטי|ריזוטו|פאייה|קארי|מרק"
    "|תבשיל"
    "|טאבון|יוונית|סקמפי|grilled|seared|saut[eé]ed|a la plancha|plancha|charred|roasted"
    "|steamed|braised|stewed|stuffed|baked|stir fried|butter|white wine|tomato sauce"
    "|salad|ceviche|pasta|linguine|spaghetti|risotto|paella|curry|soup|stew|scampi"
)
"""How a calamari is cooked when it is not floured and fried."""
_WINGS_THAT_SAY_HOW: Final = (
    "על האש|(?:על )?ה?גריל|על הפחמים|פחמים|גחלים|צלוי|צלויה|צלויים|צלויות|אפוי|אפויים"
    "|אפויות|תנור|טאבון|מעושן|מעושנים|מעושנות|ציפוי|מצופה|מצופים|מצופות|פנקו|טמפורה"
    "|פירורי [א-ת]+|פירורים|קריספי|פריך|פריכים|פריכות|בלילה|בלילת [א-ת]+|קמח"
    "|קמח [א-ת]+"
    "|grilled|char ?grilled|grill|charcoal|baked|oven|roast|roasted|smoked|smoky"
    "|coated|coating|breaded|battered|batter|crispy|crunchy|crusted|panko|tempura"
    "|bread ?crumbs|crumbed|floured|flour"
)
"""How wings are cooked, or that they have a coating: then there is nothing to ask
that the reader did not see."""
_RAW_RINGS: Final = (
    "טבעות בצל (?:סגול|לבן|אדום|ירוק|טרי|חי|כבוש|מוחמץ|צלוי)"
    "|(?:raw|fresh|pickled|grilled|red|white) onion rings"
)
"""Rings that are sliced, and not fried in a batter."""

SWEETER: Final = (
    "דבש|סילאן|מייפל|סוכר|סירופ|אגבה|מולסה|ריבה|ריבת|קרמל|מתקתק|מתקתקה|חמוץ מתוק"
    "|צ'ילי מתוק|סויה מתוקה|טריאקי|טריקי|הויסין|ברביקיו|קטשופ|צ'אטני|צ'טני"
    "|honey|silan|maple|sugar(?!\\ssnap)|syrup|agave|molasses|jam|marmalade|caramel"
    "|teriyaki|hoisin|barbecue|bbq|ketchup|chutney|sweet (?:and|&|n) sour"
    "|sweet chill?i|sweet soy"
)
"""Foods that are sweet by nature. They count as written, so a sauce beside them is
not asked about as well (D98). "No sugar" is here too."""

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
        hebrew=f"פירה|פולנטה|ממליגה|אלפרדו|רוזה|(?:מחית|קרם) (?:של )?(?:ה)?{_ROOTS[0]}",
        english=(
            "mash(?:ed)?|polenta|alfredo"
            f"|{_ROOTS[1]}(?: [a-z]+)? (?:pur[eé]e|mash|cream)"
            f"|(?:pur[eé]e|mash|cream) of {_ROOTS[1]}"
        ),
        raises=_maybe(Group.DAIRY),
        where="text",
        reason="Usually finished with butter, milk or cream, also a purée of "
        "another vegetable than potato (the owner, 2026-12-24).",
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
        hebrew="ריזוטו|ארנצ'יני",
        english="risotto|arancini",
        raises=_maybe(Group.DAIRY, Group.MEAT),
        dairy_kind=DairyKind.LOW_LACTOSE,
        where="text",
        reason="Butter and Parmesan are beaten in; the broth can be of meat.",
        source=_WIKI + "Risotto",
    ),
    Row(
        id="carbonara",
        hebrew="קרבונרה",
        english="carbonara",
        raises=_maybe(Group.EGG, Group.DAIRY, Group.MEAT, Group.PROCESSED_MEAT),
        apart=_written(Group.EGG, Group.DAIRY, Group.MEAT, Group.PROCESSED_MEAT),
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
        id="French toast",
        hebrew="פרנץ' טוסט",
        english="french toast",
        raises=_always(Group.EGG, Group.DAIRY),
        reason="Bread soaked in egg beaten with milk (D89).",
    ),
    Row(
        id="pancakes, waffles and crepes",
        hebrew=_BATTER[0],
        english=_BATTER[1],
        raises=_always(Group.EGG, Group.DAIRY),
        unless=KETO,
        unless_named=_NOT_A_BATTER,
        beside_too=False,
        reason="Milk and egg are in the batter (D89).",
    ),
    Row(
        id="crème brûlée",
        hebrew="קרם ברולה",
        english="cr[eè]me br[uû]l[eé]e",
        raises=_always(Group.DAIRY, Group.EGG, Group.ADDED_SUGAR),
        flags=_ASK_SWEET,
        beside_too=False,
        reason="There is none without cream, egg and sugar (D89).",
    ),
    Row(
        id="caprese and Margherita",
        hebrew="קפרזה|פיצה מרגריטה|מרגריטה",
        english="caprese|margh?erita",
        raises=_always(Group.DAIRY),
        dairy_kind=DairyKind.LOW_LACTOSE,
        items=frozenset({"dish", "deal"}),
        unless_named="עוף|סלמון|דג|המבורגר|עוגת|עוגה|טורטה|chicken|salmon|fish|burger"
        "|torta|cake|steak",
        reason="Each is built on its mozzarella (D89).",
    ),
    Row(
        id="siniya",
        hebrew="סינייה|סיניה|סיניית",
        english="sini?y(?:a|ah|eh)",
        raises=_always(Group.MEAT),
        unless="דג|דגים|סלמון|לברק|דניס|מוסר|פירות ים|שרימפס|ירקות|פטריות|כרובית|טופו"
        "|עדשים|חצילים וגבינה|צמחונ[א-ת]+|טבעונ[א-ת]+|fish|salmon|seafood|shrimp"
        "|vegetables?|mushrooms?|cauliflower|tofu|lentils?|vegan|vegetarian",
        beside_too=False,
        reason="Minced meat baked under tahini (D89).",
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
        id="gnocchi, tiramisu and pani puri",
        hebrew="ניוקי|טירמיסו|פאני פורי|פני פורי|גולגפה",
        english="gnocchi|tiramisu|pani puri|golgappa",
        raises=_always(*_WHEAT),
        unless=f"{_NO_GLUTEN}|{_NO_FLOUR}|{KETO}|קמח {_OTHER_FLOUR[0]}"
        f"|{_OTHER_FLOUR[1]} flour|{_NOT_WHITE}",
        unless_named="(?:גלידת|גלידה|קפה|לאטה) [^,\\n]{0,20}טירמיסו"
        "|tiramisu (?:ice cream|gelato|latte|martini)",
        beside_too=False,
        reason="Made of wheat flour as a cake is (the owner, 2026-12-24).",
    ),
    Row(
        id="gnocchi, tiramisu and pani puri in a dish",
        hebrew="ניוקי|טירמיסו|פאני פורי|פני פורי|גולגפה",
        english="gnocchi|tiramisu|pani puri|golgappa",
        raises=_maybe(*_WHEAT),
        where="text",
        unless=_NO_GLUTEN,
        reason="The same, where the name or the menu leaves room.",
    ),
    Row(
        id="fattoush",
        hebrew="פטוש|פאטוש|פטאוש",
        english="fatt?ou?sh",
        raises=_maybe(*_WHEAT),
        flags=_ASK_SWEET,
        apart=_written(*_WHEAT),
        reason="Toasted pita is tossed in, and can stay off (D89).",
    ),
    Row(
        id="firfir",
        hebrew="פירפיר|פיר פיר|פיטפיט|פיט פיט",
        english="firfir|fir fir|fitfit",
        raises=(
            (Group.GRAINS, Role.CORE),
            (Group.REFINED_GRAIN, Role.CORE),
            (Group.GLUTEN, Role.POSSIBLE),
        ),
        unless="טף|teff",
        reason="Torn injera is the dish, and some injera is mixed with wheat.",
    ),
    Row(
        id="taramasalata",
        hebrew="טרמוסלטה|טרמסלטה|טאראמוסלטה|טרמה|איקרה",
        english="taramas?(?:o)?salata|taramosalata|tarama|ikra",
        raises=_maybe(*_WHEAT),
        unless="אדומה|שחורה|ביצי דגים|ביצי סלמון|caviar|salmon roe|red|black",
        reason="Fish roe is whipped with bread or potato (the owner, 2026-12-24).",
    ),
    Row(
        id="calamari",
        hebrew="קלמרי|קלאמרי",
        english="calamari",
        raises=_maybe(Group.DEEP_FRIED, *_WHEAT),
        flags=("check_coating",),
        unless=_COOKED_ANOTHER_WAY,
        beside_too=False,
        reason="Often floured and fried, and the menu says nothing of how it is "
        "cooked (the owner, 2026-12-24).",
    ),
    Row(
        id="an ice cream in a cone",
        hebrew="גביע|גביעי|גביע וופל|ופל|וופל",
        english="cones?|wafers?|waffle cones?",
        raises=_maybe(*_WHEAT),
        where="text",
        unless=_NO_GLUTEN,
        unless_named="(?:תה|קפה|יין|שוקו|קפוא)",
        reason="Cones and wafers are of wheat flour.",
    ),
    Row(
        id="burekas and Yemenite pastry",
        hebrew="בורקס|בורקסים|בורקיטס|פילו|מלאווח|מלוואח|ג'חנון|כובאנה",
        english="bure[ck]as|filo|phyllo|malawach|jachnun|kubaneh",
        raises=_maybe(Group.DAIRY, Group.EGG),
        dairy_kind=DairyKind.BUTTER,
        apart=_written(Group.EGG),
        reason="Butter may be in the layers, and egg on top or beside it.",
    ),
    Row(
        id="cakes, tarts and pies",
        hebrew=_BAKED_SWEETS[0],
        english=_BAKED_SWEETS[1],
        raises=_always(Group.GLUTEN, Group.GRAINS),
        unless=f"{_NOT_A_CAKE_TEXT}|{_BASE_OF_NUTS}|{_NO_GLUTEN}|{_NO_FLOUR}|{KETO}",
        unless_named=f"{_NOT_A_CAKE}|{_NAMED_WITH_LITTLE_FLOUR}",
        unless_called=f"{_NO_GLUTEN}|{_NO_FLOUR_AT_ALL}|{KETO}",
        beside_too=False,
        reason="The batter or the pastry is of wheat flour (the owner, 2026-12-23).",
        source=_WIKI + "Cake",
    ),
    Row(
        id="the white flour of a cake",
        hebrew=_BAKED_SWEETS[0],
        english=_BAKED_SWEETS[1],
        raises=_always(Group.REFINED_GRAIN),
        unless=f"{_NOT_A_CAKE_TEXT}|{_BASE_OF_NUTS}|{_NO_GLUTEN}|{_NO_FLOUR}|{KETO}"
        f"|{_NOT_WHITE}",
        unless_named=f"{_NOT_A_CAKE}|{_NAMED_WITH_LITTLE_FLOUR}",
        unless_called=f"{_NO_GLUTEN}|{_NO_FLOUR_AT_ALL}|{KETO}",
        beside_too=False,
        reason="The flour is white, unless the menu says whole wheat or spelt.",
        source=_WIKI + "Tart",
    ),
    Row(
        id="cakes that may have no flour",
        hebrew=f"{_BAKED_SWEETS[0]}|{_LITTLE_FLOUR[0]}",
        english=f"{_BAKED_SWEETS[1]}|{_LITTLE_FLOUR[1]}",
        raises=_maybe(*_WHEAT),
        where="text",
        unless=f"{_NOT_A_CAKE_TEXT}|{_NOT_A_CAKE}",
        unless_called=f"{_NO_GLUTEN}|{_NO_FLOUR_AT_ALL}",
        reason="A cheesecake may have no base, and some cakes are of ground nuts.",
        source=_WIKI + "Cheesecake",
    ),
    Row(
        id="khachapuri",
        hebrew="חצ'פורי|חאצ'פורי|חצ'אפורי",
        english="k?hachapuri",
        raises=_maybe(Group.DAIRY),
        reason="A bread filled with cheese.",
    ),
    Row(
        id="filled pasta",
        hebrew="רביולי|טורטליני|טורטלוני|קנלוני",
        english="ravioli|tortellini|tortelloni|cannelloni",
        raises=_maybe(Group.DAIRY),
        reason="The filling usually has ricotta or another cheese.",
    ),
    Row(
        id="nachos",
        hebrew="נאצ'וס|נאצ'ו",
        english="nachos?",
        raises=_always(Group.DEEP_FRIED),
        reason="Tortilla chips are fried in deep oil.",
    ),
    Row(
        id="nachos in a dish",
        hebrew="נאצ'וס|נאצ'ו",
        english="nachos?",
        raises=_maybe(Group.DEEP_FRIED),
        where="text",
        reason="The same chips, on a soup or a salad.",
    ),
    Row(
        id="brioche",
        hebrew="בריוש",
        english="brioche",
        raises=_maybe(Group.EGG, Group.DAIRY),
        where="text",
        reason="The dough has eggs, butter and often milk.",
        source=_WIKI + "Brioche",
    ),
    Row(
        id="the egg of a brioche or a challah",
        hebrew="בריוש|חלה|חלת",
        english="brioche|challah",
        raises=_maybe(Group.EGG),
        where="text",
        reason="The dough has eggs. Challah has no milk, so only a vegan asks (D89).",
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
        id="egg in the shell",
        hebrew="אגרול|אגרולים|וונטון|וונטונים",
        english="egg rolls?|wontons?",
        raises=_maybe(Group.EGG),
        unless="דפי אורז|דף אורז|בצק אורז|rice paper",
        reason="The dough of these two is often made with egg.",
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
            "|ירקות ממולאים|ממולאים|עלי כרוב|עלי מנגולד|מנגולד ממולא|עלי חרדל ממולאים"
            "|סלק ממולא|ארטישוק ממולא|סרמה|סרמלה"
        ),
        english=(
            "stuffed (?:peppers?|cabbage|zucchini|eggplants?|onions?|vegetables|chard"
            "|courgettes?|artichokes?|beets?)|cabbage rolls?|sarmale?"
        ),
        raises=_maybe(Group.GRAINS, Group.REFINED_GRAIN, Group.MEAT),
        flags=_ASK_SWEET,
        unless="פטריות ממולאות|עלי גפן|תמרים|גבינה|גבינות|cheese|סלט עלי כרוב",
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
        id="kebab and falafel",
        hebrew="קבב|קבבים|קבבוני|פלאפל",
        english="kebabs?|falafel",
        raises=_maybe(*_WHEAT),
        flags=_ASK_BINDER,
        reason="The mix is often held together with flour or breadcrumbs.",
    ),
    Row(
        id="falafel is legumes",
        hebrew="פלאפל",
        english="falafel",
        raises=_always(Group.LEGUMES),
        unless_named="פלאפל (?:של )?(?:דג|דגים|בשר)|(?:fish|meat) falafel",
        beside_too=False,
        reason="It is made of chickpeas or fava beans.",
    ),
    Row(
        id="sabich",
        hebrew="סביח",
        english="sabich",
        raises=_maybe(Group.EGG),
        apart=_written(Group.EGG),
        reason="Fried aubergine with a hard-boiled egg.",
    ),
    Row(
        id="onion rings",
        hebrew="טבעות בצל",
        english="onion rings",
        raises=_always(Group.DEEP_FRIED),
        unless=_RAW_RINGS,
        beside_too=False,
        reason="They are fried in deep oil.",
    ),
    Row(
        id="the batter of onion rings",
        hebrew="טבעות בצל",
        english="onion rings",
        raises=_maybe(Group.DEEP_FRIED, *_WHEAT),
        unless=_RAW_RINGS,
        reason="The onion is dipped in a batter or in crumbs.",
    ),
    Row(
        id="wings",
        hebrew="כנפיים|כנפונים|כנפי (?:עוף|פרגית|הודו)",
        english="(?:chicken |buffalo |hot )?wings",
        raises=_maybe(Group.DEEP_FRIED, *_WHEAT),
        flags=("check_coating",),
        unless=_WINGS_THAT_SAY_HOW,
        unless_called=_WINGS_THAT_SAY_HOW,
        unless_named="רוטב כנפיים|wings? sauce|skate wings?|כנפי (?:דג|טריגון)",
        items=frozenset({"dish", "deal"}),
        reason="Fried in some kitchens, at times in flour, and baked in others "
        "(unit row 26).",
    ),
    Row(
        id="sausages",
        hebrew=(
            "נקניקיה|נקניקייה|נקניקיות|נקניקיית"
            "|צ'וריסו|צ'וריסוס|מרגז|נקניק|נקניקי|נקניקים|קבנוס|קבנוסים|סלמי|הוט ?דוג"
        ),
        english="sausages?|chorizos?|merguez|salami|hot dogs?|hotdogs?",
        raises=_maybe(*_WHEAT, Group.ADDED_SUGAR),
        reason="Some are mixed with flour, rusk or sugar. It is little, so the "
        "carbohydrate is not asked about (the owner, 2026-12-24).",
    ),
    Row(
        id="patties and dumplings in broth",
        hebrew=(
            "קציצה|קציצות|קציצת|כופתה|כופתאות|לביבה|לביבות|לאטקס|לטקס"
            "|קניידלך|קניידלעך|כדורי בשר|עוגת בשר|עוגות דגים|קרא?ב קייקס?"
        ),
        english=(
            "meatballs?|patty|patties|fritters?|latkes?|matz[ao]h? balls?"
            r"|(?:fish|crab|salmon|tuna|cod|shrimp|prawn|lobster|seafood|meat|beef"
            r"|chicken|turkey|lamb)(?: (?:and|&) [a-z]+)?[\s\-]?cakes?"
        ),
        raises=_maybe(Group.EGG, *_WHEAT),
        flags=_ASK_BINDER,
        reason="Egg and breadcrumbs, flour or matzo meal hold them together.",
    ),
    Row(
        id="breaded and battered",
        hebrew=(
            "שניצל|שניצלים|שניצלונים|פנקו|טמפורה|פירורי לחם"
            "|(?:ציפוי|מצופה|מצופים|מצופות) ב?פירורי [א-ת]+"
        ),
        english="schnitzels?|panko|tempura|bread ?crumbs|crumbed|breaded",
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
        apart=_written(Group.DAIRY, *_WHEAT),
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
    Row(
        id="an Asian sauce with no description",
        hebrew=(
            "מרינדה אסייתית|רוטב אסייתי(?!\\s*[(:])"
            "|(?:רוטב|רטבים|ויניגרט|מרינדה|מרינדת|גלייז) "
            "(?:אסיאתי|אסייתית|אסיאתית|אסיאתיים|אסייתיים|תאילנדי|תאילנדית"
            "|סיני|וייטנאמי)(?!\\s*[(:])|(?:ויניגרט|מרינדת|גלייז) אסייתי(?!\\s*[(:])"
        ),
        english=(
            "(?:asian|thai|chinese|vietnamese|oriental)(?: style)? (?:[a-z]+ )?"
            "(?:sauces?|dressing|marinade|vinaigrette|glaze)(?!\\s*[(:])"
        ),
        raises=_maybe(Group.ADDED_SUGAR, Group.GLUTEN, Group.LEGUMES, *_FISH_SAUCE),
        flags=_ASK_SWEET,
        where="text",
        reason="Fish or oyster sauce, soy sauce and sugar are usual in it (the "
        "owner, 2026-12-24).",
    ),
    Row(
        id="a mixed Asian sauce",
        hebrew=(
            "סאטה|(?:רוטב|ויניגרט|מרינדת|מרינדה של|גלייז) (?:"
            "סויה (?:ו|עם )?(?:ג'ינג'ר|שומשום|שמן שומשום|שום|צ'ילי|ליים|לימון|בוטנים)"
            "|ג'ינג'ר(?: ו?(?:סויה|סוי|שומשום))?|שומשום (?:ו?סויה|ו?ג'ינג'ר|יפני)"
            "|(?:של |מ|ה)?בוטנים|סאטה|סטאי|צדפות|גומה|מוקפץ|יפני|קוריאני|גוצ'וג'אנג)"
            "|נואק צ'אם|נוק צ'אם|נאם ג'ים|קונג פאו|קול סלאו|קולסלו"
        ),
        english=(
            "(?:soy|ginger|sesame|garlic|chill?i|lime)(?: (?:and|&))? (?:soy|ginger)"
            "(?: [a-z]+)? (?:sauce|dressing|vinaigrette|glaze|marinade)"
            "|soy(?: (?:and|&))? (?:sesame|garlic|chill?i|lime)(?: [a-z]+)? "
            "(?:sauce|dressing|vinaigrette|glaze|marinade)"
            "|ginger (?:sauce|dressing|vinaigrette)|(?:peanut|satay|oyster|stir fry"
            "|gochujang) (?:sauce|dressing)|(?:japanese|korean)(?: style)? (?:[a-z]+ )?"
            "(?:sauce|dressing|vinaigrette|glaze|marinade)|satay|goma(?:e| dressing)"
            "|nuoc cham|nam jim|kung pao|cole slaw"
        ),
        raises=_maybe(Group.ADDED_SUGAR),
        where="text",
        apart=_written(Group.ADDED_SUGAR),
        unless=SWEETER,
        reason="Something sweet balances the salt: 68% of 256 recipes, and coleslaw "
        "45% of 93 (D98). It is a spoon, so no carbohydrate is asked about.",
    ),
    Row(
        id="a red wine sauce",
        hebrew=(
            "רוטב יין אדום|(?:רוטב|צמצום|רדוקציית|רדוקציה של|גרייבי|ציר)"
            "(?: (?!עגבניות)[א-ת]+)?(?: של)? ו?(?:ה)?יין אדום"
            "|בורגיניון|בורגניון|בורדלז|קוק או ואן|קוק או ון"
        ),
        english=(
            "red wine (?!vinegar|vinaigrette)(?:[a-z]+ ){0,2}"
            "(?:sauce|reduction|jus|gravy|glaze|demi ?glace)"
            "|(?:sauce|reduction|jus) of red wine|bourguignonn?e?|bordelaise"
            "|coq au vin"
        ),
        raises=_maybe(Group.ADDED_SUGAR),
        where="text",
        apart=_written(Group.ADDED_SUGAR),
        unless=SWEETER,
        reason="Half a teaspoon to a teaspoon balances the wine in 4 of 8 recipes, "
        "and in 23% of 22 (D98).",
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
        hebrew="מרק מיסו|מיסו|אומיסו|מיסו שירו|מיסושירו",
        english="miso soup|o?miso(?: ?shiru)?",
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
        apart=_written(Group.EGG),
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
        apart=_written(Group.EGG),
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
        apart=_written(Group.EGG, Group.LEGUMES),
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
        id="Thai soup",
        hebrew="קאו סוי|טום יאם|טום קה",
        english="khao soi|tom yum|tom kha",
        raises=_maybe(Group.ADDED_SUGAR, *_FISH_SAUCE),
        flags=_ASK_SWEET,
        reason="Fish sauce, dried shrimp or shrimp paste, and palm sugar.",
    ),
    Row(
        id="Thai curry",
        hebrew=_THAI_CURRY[0],
        english=_THAI_CURRY[1],
        raises=_maybe(Group.ADDED_SUGAR),
        flags=_ASK_SWEET,
        reason="A little palm sugar is cooked into it.",
    ),
    Row(
        id="Thai curry paste",
        hebrew=_THAI_CURRY[0],
        english=_THAI_CURRY[1],
        raises=_maybe(*_FISH_SAUCE),
        where="text",
        unless="הודי|הודית|גואה|מסאלה|טיקה|indian?|goan?|masala|tikka",
        reason="The paste usually has shrimp paste, also as a seasoning.",
    ),
    Row(
        id="papaya salad",
        hebrew="סום טאם|סום טם|סומטאם|סלט פפאיה|סלט פאפיה|סלט פפיה",
        english="som t[au]m|papaya salad",
        raises=(
            (Group.FISH_SEAFOOD, Role.CORE),
            (Group.SHELLFISH, Role.POSSIBLE),
            (Group.ADDED_SUGAR, Role.POSSIBLE),
        ),
        flags=_ASK_SWEET,
        reason="Fish sauce is pounded in, with palm sugar and dried shrimp.",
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
        id="milk chocolate, spreads and mascarpone",
        hebrew=("נוטלה|קינדר|שוקולד לבן|שוקולד חלב|ריבת חלב|מסקרפונה|דולצ'ה דה לצ'ה"),
        english="nutella|white chocolate|milk chocolate|dulce de leche|mascarpone",
        raises=_always(Group.DAIRY),
        where="text",
        items=frozenset({"dish", "deal", "dip", "drink"}),
        reason="Each is made with milk or cream.",
    ),
    Row(
        id="plain chocolate",
        hebrew="שוקולד",
        english="chocolate",
        raises=_maybe(Group.DAIRY),
        where="text",
        unless="מריר|dark|bitter ?sweet",
        items=frozenset({"dish", "deal", "dip", "drink"}),
        reason="A chocolate that is not called dark may be of milk.",
    ),
    Row(
        id="malabi and hot chocolate",
        hebrew="מלבי|מלאבי|מוהלביה|מוהלבייה|שוקו|שוקולטה",
        english="malabi|muhallebi|muhalabia|hot (?:[a-z]+ )?chocolates?|hot cocoa",
        raises=_maybe(Group.DAIRY),
        items=frozenset({"dish", "deal", "drink"}),
        reason="Each is usually cooked in milk, and some kitchens use a plant's "
        "(the owner, 2026-12-24).",
    ),
    Row(
        id="a chocolate dessert",
        hebrew="בראוני|בראוניז|פאדג'|(?:עוגת|עוגות|טארט|מוס|פונדנט|סופלה|נמסיס|קרמו) "
        "(?:ה)?שוקולד",
        english="brownies?|fudge|chocolate (?:[a-z]+ )?(?:cakes?|mousse|fondants?"
        "|souffl[eé]s?|tarts?|tortes?|nemesis|truffles?)"
        "|(?:chocolate|molten) lava cakes?",
        raises=_maybe(Group.DAIRY),
        reason="Usually made with butter, milk or cream, also of dark chocolate "
        "(the owner, 2026-12-24).",
    ),
    Row(
        id="the butter of a crumble",
        hebrew="קראמבל|שטרויזל|שטרוייזל",
        english="crumbles?|streusel",
        raises=_maybe(Group.DAIRY),
        dairy_kind=DairyKind.BUTTER,
        where="text",
        apart=_written(Group.DAIRY),
        reason="Butter is rubbed into flour and sugar.",
        source=_WIKI + "Streusel",
    ),
    Row(
        id="set desserts",
        hebrew="פנה קוטה|פנקוטה|מוס|בוואריה|קרם בוואריה|עוגת גבינה|צ'יזקייק",
        english="panna ?cotta|mousse|bavarois|cheesecake",
        raises=_maybe(Group.GELATIN),
        unless="אפוי|אפויה|baked",
        reason="Often set with gelatin; a baked cheesecake is not.",
    ),
    Row(
        id="the cream of a panna cotta",
        hebrew="פנה קוטה|פנקוטה",
        english="panna ?cotta",
        raises=_always(Group.DAIRY),
        beside_too=False,
        unless="קוקוס|coconut",
        reason="It is cream, set (D89).",
        source=_WIKI + "Panna_cotta",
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
        unless_named="קפה קר שחור|קפה שחור קר|אמריקנו|black iced? coffees?"
        "|iced? black coffees?|americano",
        reason="Usually sweetened before it is served. A black one is not.",
    ),
    Row(
        id="the milk of an iced coffee, a shake and a chai",
        hebrew=(
            "אייס קפה|אייס לאטה|ברד קפה|קפה ברד|מילקשייק|מילק שייק|צ'אי לאטה"
            "|קפה קר|קפה קפוא|פראפה|פרפוצ'ינו"
        ),
        english=(
            "iced? coffees?|iced? latte|frapp[eé]s?|milk ?shakes?|chai latte"
            "|cold coffees?|frozen coffees?|frapp?uccinos?"
        ),
        raises=_maybe(Group.DAIRY),
        items=frozenset({"drink", "dish"}),
        unless_named="קולד ברו|שחור|אמריקנו|אספרסו|cold brew|black|americano|espresso",
        reason="Usually blended with milk.",
    ),
)
"""What to raise, by kind of dish. A dish may match several rows."""

_POTATO: Final = (
    "תפוח אדמה|תפוחי אדמה|תפו[\"״]א|צ'יפס|פירה|פוטטוס|לאטקס|לטקס",
    "potato(?:es)?|fries|chips|mash|hash browns?|latkes?",
)
_NO_POTATO: Final = (
    "(?:פירה|צ'יפס|לאטקס)(?: של)? (?:בטטה|בטטות|כרובית|סלרי|שורש|שורשים|דלעת|אפונה"
    "|גזר|פול|חומוס|ארטישוק|קולורבי|לפת|סלק|תירס|טורטיה|טורטייה|בננה|קייל|שוקולד)"
    "|(?:פירה|תפוח אדמה|תפוחי אדמה) (?:מתוק|מתוקים)"
    "|(?:שוקולד|טורטי?יה|בטטה) צ'יפס"
    "|sweet potato(?:es)?(?: (?:fries|chips|mash))?"
    "|(?:cauliflower|celeriac|pumpkin|pea|carrot|tortilla|corn|chocolate|banana"
    "|plantain|kale|beet|apple) (?:fries|chips|mash)"
)
"""The words, Hebrew and English, that say there is a potato in the dish, and
the sweet potatoes, cauliflower mashes and the like that are none."""

_NAMED_ANYWAY: Final[tuple[tuple[Group, str, str, str], ...]] = (
    (
        Group.HONEY,
        "דבש",
        "honey",
        "תחליף דבש|דבש (?:תמרים|תמר|טבעוני)|(?:vegan|date) honey|honey free",
    ),
    (
        Group.FISH_SEAFOOD,
        "רוטב דגים",
        "fish sauce",
        "רוטב דגים טבעוני|vegan fish sauce",
    ),
    *(
        (
            group,
            "רוטב צדפות|(?:מחית|ממרח|משחת) שרימפס",
            "oyster sauce|shrimp paste",
            "רוטב צדפות (?:טבעוני|צמחוני|פטריות|מפטריות)"
            "|(?:vegan|vegetarian|mushroom) oyster sauce|vegan shrimp paste",
        )
        for group in (Group.FISH_SEAFOOD, Group.SHELLFISH)
    ),
)
"""The foods, Hebrew and English, that a dish marked vegan is asked about when
its own words name them, and what only looks like them. Date honey is a
syrup."""

_LEFT_OUT: Final = re.compile(
    r"(?:ללא|בלי|אין|without|no)\s+(?:(?:ו|או |or |and )?(?:מוצרי )?"
    r"(?:חלב|ביצים|ביצה|בשר|דגים|גבינה|ג'לטין|milk|dairy|eggs?|meat|fish|cheese"
    r"|gelatin)(?:,\s*|\s+))*(?:ו|או |or |and )?$",
    re.IGNORECASE,
)
"""What stands before a food in a list of what the dish does not have:
"ללא חלב, ביצים ודבש"."""

_ITS_SAUCE: Final = frozenset({"רוטב", "ברוטב", "עם", "sauce", "dressing", "with"})
"""The words that name no other food beside the one a row matched."""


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


def _also_hidden(
    record: dict[str, Any], row: Row, group: Group, words: str, text: str
) -> dict[str, Any]:
    """``record`` with ``group`` in ``also_possible``, when the dish writes it
    in one part and the row means another (module docstring)."""
    role = record["groups"][group]
    # The part that is written is the very food the row is about.
    named = record.get("evidence", {}).get(group, "")
    itself = words in named and _ITS_SAUCE.issuperset(named.replace(words, "").split())
    if group in row.apart or itself:
        return record
    kinds = list(DairyKind)
    if role == Role.CORE:
        # Refused already, but by a profile that accepts the kind it has.
        lighter = (
            group is Group.DAIRY
            and kinds.index(DairyKind(record["dairy_kind"]))
            < kinds.index(row.dairy_kind)
        ) or (group is Group.ADDED_SUGAR and record["sugar_kind"] == "syrup")
        if not lighter:
            return record
    elif role != Role.REMOVABLE:
        return record
    elif group in record.get("option_exists", []) and offers(text, group):
        return record
    also = {*record.get("also_possible", []), group.value}
    fixed = {**record, "also_possible": [g.value for g in Group if g in also]}
    if group is Group.DAIRY:
        given = DairyKind(record.get("also_dairy_kind", "none"))
        fixed["also_dairy_kind"] = max(given, row.dairy_kind, key=kinds.index).value
    return fixed


def _applied(
    record: dict[str, Any], row: Row, words: str, off: frozenset[Group], text: str
) -> dict[str, Any]:
    for flag in row.flags:
        if flag not in record["carb_flags"]:
            asked = {**record, "carb_flags": [*record["carb_flags"], flag]}
            if not answer_errors(asked):
                record = asked
    offered = record.get("option_exists", [])
    for group, least in row.raises:
        placed = record["groups"][group] == Role.REMOVABLE
        if placed and least is Role.CORE and row.where == "text":
            # The words may name a topping, and the model saw where it is.
            continue
        if group in off:
            continue
        wider = {wide for narrow, wide in SUBSETS if narrow == group}
        roles = dict.fromkeys((least, Role.POSSIBLE))
        if not {group, *wider}.isdisjoint(offered):
            roles = {}
        for role in roles:
            raised = _raised(record, group, role, row, words)
            if not answer_errors(raised):
                record = raised
                break
        record = _also_hidden(record, row, group, words, text)
    return record


def _names(text: str, words: tuple[str, str], unlike: str) -> Iterator[re.Match[str]]:
    """Where ``text`` names the food of ``words``, Hebrew and English, reading
    past ``unlike``."""
    past = anywhere(unlike).sub(lambda hit: "·" * len(hit[0]), text)
    return find(*words).finditer(past)


def _named_anyway(
    record: dict[str, Any], off: frozenset[Group], name: str, description: str
) -> dict[str, Any]:
    """``record`` of a dish marked vegan, asking about the honey or the fish
    sauce that its own words name."""
    for group, hebrew, english, unlike in _NAMED_ANYWAY:
        if group not in off or record["groups"][group] != Role.NONE:
            continue
        for field in (name, description):
            for hit in _names(field, (hebrew, english), unlike):
                words = hit["he"] or hit["en"]
                start = hit.start("he" if hit["he"] else "en")
                if _LEFT_OUT.search(field[:start]):
                    continue
                record = {
                    **record,
                    "groups": {**record["groups"], group.value: Role.POSSIBLE.value},
                    "evidence": {**record.get("evidence", {}), group.value: words},
                }
    return record


_VEGAN_VERSION: Final = re.compile(
    r"(?<![א-ת])(?:יש |קיימת |ישנה )?(?:אופצי[הת]|אפשרות|אפשר\w*|ניתן|גרס[הת])"
    r"[^.,;:*|()\[\]\n]{0,25}(?<![א-ת])[בלכ]?ה?טבעוני(?:ת)?(?![א-ת])"
    r"(?P<he>\s*(?::|עם |של )[^.;*|()\[\]\n]*|(?:(?!\s[-–—])[^.,;:*|()\[\]\n])*)"
    r"|\bvegan (?:option|version)\b"
    r"(?P<en>\s*(?::|with |of )[^.;*|()\[\]\n]*|(?:(?!\s[-–—])[^.,;:*|()\[\]\n])*)",
    re.IGNORECASE,
)
"""The menu's offer of a vegan version, and what it says is in it. After a
comma alone, a dash or the end of the bracket the words are again about the dish
as it comes."""


def _as_it_comes(description: str) -> str:
    """``description`` without what is only in the vegan version. An offer that
    opens it leaves no other words for the dish, so its own are kept."""
    first = len(description) - len(description.lstrip(" ([*•-"))

    def less(hit: re.Match[str]) -> str:
        return (hit["he"] or hit["en"] or " ") if hit.start() <= first else " "

    return _VEGAN_VERSION.sub(less, description)


_TWO_IN_ONE: Final = re.compile(
    r"(?:\band|&)\s+(?!an?\b|the\b)(?=[a-z]+\s+(?:cakes?|pies?|tarts?|muffins?)\b)",
    re.IGNORECASE,
)
"""The "and" of an apple and pear pie."""
_TWO_DISHES: Final = re.compile(
    r"\b(?:coffee|tea|latte|cappuccino|espresso|milk|ice cream|gelato|shake|salad|soup"
    r"|burger|sandwich|pizza|fries|chips)\b.*(?:\band\b|&)",
    re.IGNORECASE,
)


def _is_one(name: str, row: Row) -> bool:
    """Whether the words of ``row`` are the dish itself in ``name``, and not
    what comes beside it."""
    if _TWO_DISHES.search(name) is None:
        name = _TWO_IN_ONE.sub("", name)
    return Use.IS in uses(name, (row.hebrew, row.english))


def _is_another(row: Row, text: str, name: str, *fields: str) -> bool:
    """Whether one of the row's exceptions holds."""
    return (
        (row.unless and anywhere(row.unless).search(text) is not None)
        or (row.unless_named and anywhere(row.unless_named).search(name) is not None)
        or (row.unless_called and called(row.unless_called, name, *fields))
        or (not row.beside_too and not _is_one(name, row))
    )


def rows_for(
    name: str, description: str = "", category: str = ""
) -> list[tuple[Row, str]]:
    """The rows a dish matches, each with the dish's own words that did."""
    text = f"{name}\n{_as_it_comes(description)}"
    found: list[tuple[Row, str]] = []
    for row in ROWS:
        hit = find(row.hebrew, row.english).search(
            name if row.where == "name" else text
        )
        if hit and not _is_another(row, text, name, description, category):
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
    if fixed["item_type"] == "not_a_dish":
        return fixed
    name, description, category = heard(name), heard(description), heard(category)
    text = f"{name}\n{description}"
    off = ruled_out(name, description, category)
    for row, words in rows_for(name, description, category):
        if fixed["item_type"] in row.items:
            fixed = _applied(fixed, row, words, off, text)
    fixed = _named_anyway(fixed, off, name, description)
    if any(_names(text, _POTATO, _NO_POTATO)):
        fixed["potato"] = True
    return fixed


_LOGIC_VERSION: Final = 6
"""Raise it when the code above changes what the same table adds."""

TABLE_WORDS: Final = repr(
    [
        (r.id, r.hebrew, r.english, r.raises, r.where, r.flags, r.dairy_kind)
        + (r.unless, sorted(r.items), sorted(r.apart))
        + (r.unless_named, r.unless_called, r.beside_too)
        for r in ROWS
    ]
    + [(m.words, sorted(m.rules_out)) for m in MARKS]
    + [_LOGIC_VERSION, _POTATO, _NO_POTATO, _NAMED_ANYWAY, _VEGAN_VERSION.pattern]
    + [_TWO_IN_ONE.pattern, _TWO_DISHES.pattern]
)
"""Changes with the table (:data:`app.facts.reading.READING_FINGERPRINT`)."""
