"""What the bread around a dish is to it: the owner's rule (D80).

She decided it on 2026-12-23. :func:`with_bread` finds the bread in the menu's
own words and makes the record say it, whatever the model made of it:

1. **The bread is the dish**: a sandwich, a baguette, a filled bagel, a hot dog
   in its bun; a filled tortilla, a burrito, a wrap, a laffa roll or an injera
   roll; a taco. So is a dish called bruschetta, toast, crostini or an open
   sandwich. Its grain is ``core``, whatever is in it. The gluten of an injera
   roll is a question: teff has none, and some mix it with wheat.
2. **It comes off**: a burger's bun, and bread that a dish only lies on
   ("על מצע ברוסקטה").
3. **Ask for a plate**: shawarma, falafel, sabich, schnitzel, kebab or skewers
   in a pita or a laffa. The bread is ``removable``, and the waiter is asked
   whether there is a plate version.
4. **The menu decides** when it offers a plate, or the dish with no bread: the
   bread is ``removable`` and in ``option_exists``. The same holds for gluten
   when it offers gluten-free bread, and for refined grain when it offers whole
   bread.

Bread beside a dish ("עם לחם", "with a roll") is a side that can be left. A soup
follows no rule here: its tortilla is in the bowl. Bread that was cooked with
its filling (arayes, a quesadilla) is ``core`` in the instructions already.

**Which bread.** The name decides, then the heading, then the description. How
the word stands there matters as much as the word (:class:`Use`): "בבאגט" is
in it, "עם באגט" beside it, "על בריוש" on it, and "סלט טאקו" or "French toast"
is no such bread at all. A lettuce wrap, bread of cauliflower and bread that
is sold as keto are not read here. Under a heading, or from a description, a
dish counts only when the model also saw it ``in_bread``.

**Only the bread moves.** A role goes down only when the bread is all that
shows the group: the coating of a schnitzel in a pita keeps its flour. What
leaves a record that :func:`~app.facts.repair.answer_errors` refuses is not
done.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Mapping
from dataclasses import dataclass
from enum import Enum
from typing import Any, Final

from app.facts.menu_words import (
    AFTER_ANOTHER_FOOD,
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
from app.facts.names import ROLE_STRENGTH, Bread, Group, Role
from app.facts.repair import answer_errors

LOGIC_VERSION: Final = 8
"""Raise it when the code here says something else of the same dish with the
same word lists (:data:`app.facts.reading.READING_FINGERPRINT`)."""

_Record = dict[str, Any]

WHEAT: Final = (Group.GLUTEN, Group.GRAINS, Group.REFINED_GRAIN)

# --- The breads -------------------------------------------------------------------

_SANDWICH: Final[Words] = (
    "כריך|כריכים|כריכון|כריכונים|כריכוני"
    "|קרוק (?:מסייה|מסיה|מאדאם|מדאם)|באן מי"
    "|ס[א]?נדו?ו?[יב]י?ץ'|ס[א]?נדו?ו?[יב]י?צ'(?:ים|ון|ונים)?|פריקסה|פריקסות",
    "sandwich(?:es)?|panini|paninis|fricasse|croque (?:monsieur|madame)"
    "|reuben|banh mi|po'?boys?",
)
BLT: Final = re.compile(
    r"(?<![A-Za-z])b\.?l\.?t(?![A-Za-z])|(?<![א-ת])בי ?אל ?טי(?![א-ת])", re.IGNORECASE
)
"""A sandwich by its name, also with dots. Under a heading of burgers alone it is
a burger with bacon."""
_LOAF: Final[Words] = (
    "באגט|באגטים|בגט|בגטים|ג'בטה|ג'בטות|צ'אבטה|בייגל|בייגלים|בייגלס",
    "baguettes?|ciabattas?|bagels?",
)
_WRAP: Final[Words] = (
    "טורטי?יה|טורטי?יות|בוריטו|בוריטוס|ראפ|ראפים|ראפס",
    "tortillas?|burritos?|wraps?",
)
_TACO: Final[Words] = ("טאקו|טאקוס", "tacos?")
_OPEN: Final[Words] = (
    "ברוסקט[הא]|ברוסקטות|קרוסטיני|טוסט|טוסטים|טוסטי|טוסטון|טוסטונים|סמורברוד",
    "bruschettas?|crostinis?|toasts?|toasties?|smorrebrod",
)
_SLICE: Final[Words] = (
    "לחם|פרוסת|פרוסות|בריוש|חלה|חלת|פוקצ'ה|" + _OPEN[0],
    "bread|brioche|sourdough|challah|focaccia|" + _OPEN[1],
)
_POCKET: Final[Words] = ("פיתה|פיתות|לאפה|לאפות", "pitas?|laffas?")
INJERA: Final[Words] = ("אינג'?י?רה", "injera")
_BURGER: Final[Words] = (
    "המבורגר|המבורגרים|בורגר|בורגרים|[א-ת]{2,}בורגר|צ'יז'?בורגר|צ'יזי בורגר",
    "[a-z]*burgers?|sliders?",
)
_BUN: Final[Words] = ("לחמני?יה|לחמני?ית|לחמניות", "buns?|rolls?")
_HOT_DOG: Final[Words] = ("הוט דוג|הוט דוגס|הוטדוג", "hot dogs?|hotdogs?")
_SAUSAGE: Final[Words] = ("נקניקיי?ה|נקניקיות", "sausages?|frankfurters?")
ROLL: Final[Words] = (
    "רול|רולים|מגולגל|מגולגלת|ממולא|ממולאת|במילוי",
    "rolls?|rolled|stuffed|filled",
)
_BREADS: Final[Words] = tuple(  # type: ignore[assignment]
    "|".join(
        words[i]
        for words in (
            _SANDWICH,
            _LOAF,
            _WRAP,
            _TACO,
            _OPEN,
            _SLICE,
            _POCKET,
            INJERA,
            _BUN,
        )
    )
    for i in (0, 1)
)

_SOLD_ON_A_PLATE_TOO: Final[Words] = (
    "שו?ו?ארמה|פלאפל|סביח|שניצל|שניצלים|שניצלונים|קבב|קבבים|קבבוני|שיפוד"
    "|שיפודים|שיפודי|פרגית|פרגיות|מעורב ירושלמי",
    "shawarma|falafel|sabich|schnitzels?|kebabs?|skewers?",
)
_COOKED_IN_BREAD: Final[Words] = (
    "ערא?יי?ס|ארא?יי?ס|קסא?די?ל?יי?ה|קסא?די?ל?יות",
    "arayes|quesadillas?",
)
"""A filling that is grilled inside its pita or tortilla."""
_DOUGH: Final[Words] = (
    "בורקס|בורקסים|חצ'פורי|פיצה|פיצות|מלאווח|ג'חנון|סמבוסק|קלצונה",
    "bure[ck]as|khachapuri|pizzas?|malawach|jachnun|calzones?",
)
"""Dough that is itself the dish: its record says so without a rule here."""
_ANY_BREAD: Final = (
    "ראפ|רול|טורטי?יה|טורטי?ית|כריך|סנדוויץ'|לחמני?יה|לחמני?ית|לחם|באגט|פיתה|טאקו"
)
_NO_BREAD_OF_GRAIN: Final = anywhere(
    f"(?:{_ANY_BREAD}) (?:של |מ|ב|עלי )?(?:חסה|קטו|קיטו|שקדים|נורי|אצה|ג'יקמה)"
    # An egg, a cauliflower or cabbage after a bread is its filling, unless a
    # word between them says that the bread is made of it.
    f"|(?:{_ANY_BREAD}) (?:של |מ|ב?עלי )(?:כרוב|כרובית|אורז|ביצים|ביצה)"
    "|(?:לחם|לחמני?ית|טורטי?ית) כרובית|(?:ראפ|רול) (?:כרוב|אורז)(?! כבוש)"
    "|סושי סנדוויץ'|סנדוויץ' סושי|סנדוויץ' גלידה|גלידת סנדוויץ'"
    "|(?:lettuce|keto|nori|collard|low carb) (?:wraps?|buns?|bread"
    "|tacos?|tortillas?|cups?)|cauliflower (?:buns?|bread|tortillas?)|egg cups?"
    "|sushi (?:sandwich|burrito|taco)|ice cream sandwich"
)
"""What is called a bread or a wrap and is not made of bread."""

# --- How a bread stands in its phrase ---------------------------------------------


def _used(text: str, words: Words, *wanted: Use) -> bool:
    return any(use in wanted for use in uses(text, words))


def _opens_with(text: str, *kinds: Words) -> bool:
    """Whether ``text`` starts with one of the breads: "באגט, חזה עוף, חסה"."""
    first = next((p for p in PHRASES.split(text) if p.strip()), "").strip()
    return any(
        (hit := find(*words).match(first)) is not None
        and AFTER_ANOTHER_FOOD.search(first[hit.end() :]) is None
        for words in kinds
    )


# --- What the menu offers ---------------------------------------------------------

_PLATE_OPTION: Final = re.compile(
    r"(?:^|[\s/])(?:ב|על )?צלחת(?=\s*(?:$|[/,(+\d]))|\bon a plate\b|^plate\b"
    r"|^(?:בלי|ללא|without|no) (?:ה)?(?:לחם|לחמני\w*|פיתה|bread|bun|pita)\b"
    r"|^(?:ב|עטוף ב)?חסה במקום|\blettuce wrap\b|\bbunless\b",
    re.IGNORECASE,
)
_PLATE_OFFER: Final = re.compile(
    r"צלחת\s*(?:/|או\s)|(?:/|(?<![א-ת])או|(?<![א-ת])גם)\s*(?:ב|על )?צלחת"
    r"|(?<![א-ת])(?:אפשר\w*|ניתן|לבחירה)[^,.\n]{0,25}(?:ב|על )צלחת"
    r"|(?<![א-ת])(?:אפשר\w*|ניתן)[^,.\n]{0,25}(?:בלי|ללא) ה?(?:לחם|לחמני|פיתה)"
    r"(?![^,.\n]*גלוטן)"
    r"|\b(?:or|also|available)\b[^,.\n]{0,20}\b(?:on a plate|without (?:the )?(?:bun"
    r"|bread|pita))|\bplate version\b",
    re.IGNORECASE,
)
_ON_A_PLATE: Final = re.compile(
    r"(?<![א-ת])(?:ב|על )צלחת(?![א-ת])|\b(?:on a )?plate\b", re.I
)
_OFFER: Final = re.compile(
    r"(?<![א-ת])(?:אפשר\w*|ניתן|אופצי\w+|לבחירה)|\b(?:options?|available|can be)\b",
    re.I,
)
_GLUTEN_FREE: Final = anywhere("ללא גלוטן|נטול גלוטן|נטולת גלוטן|gluten free")
_BREAD_WITH_NO_GLUTEN: Final = re.compile(
    rf"(?<![א-ת])[ושהבכלמ]{{0,3}}(?:{_BREADS[0]}|{_BURGER[0]})(?: [א-ת]+)? ?\(?"
    r"(?:ללא|נטול|נטולת) גלוטן"
    rf"|\bgluten[ \-]free (?:[a-z]+ )?(?:{_BREADS[1]}|{_BURGER[1]})\b"
    rf"|\b(?:{_BREADS[1]}) \(?gluten[ \-]free",
    re.IGNORECASE,
)
WHOLE: Final = anywhere(
    "(?:לחם|באגט|לחמני?יה|לחמני?יות|טורטי?יה|פיתה|קמח|חיטה|כוסמין|שיפון)"
    "(?: [א-ת\u0590-\u05c7]+)? (?:מלא|מלאה|מלאים|מלאות)"
    "|whole (?:wheat|grain|meal)|wholewheat|wholegrain|wholemeal"
)
CORN: Final = anywhere(
    "(?:טורטי?ה|טורטי?יה|טורטי?ית|טורטי?יות|טאקו|טאקוס|לחם|קמח|פיתה|צדף|צדפי|קונכיית)"
    " (?:[א-ת]+ )?(?:של |מ|מקמח )?תירס"
    "|(?:blue |yellow |white )?corn (?:flour |masa )?(?:tortillas?|tacos?|shells?|bread"
    "|flour|masa|wraps?)|(?:tortillas?|tacos?|shells?) (?:made )?(?:of|from) corn"
    "|maseca"
)
"""Corn that the bread is made of, and not in a salsa beside it."""
_ONLY_CORN: Final = re.compile(r"\W*(?:תירס|corn)\W*", re.IGNORECASE)
NOT_ALL_WHOLE: Final = re.compile(
    r"(?<![א-ת])חצי (?:מלא|מלאה)(?![א-ת])|\bhalf whole"
    r"|(?:מלא|מלאה|whole wheat|whole grain)\s*\(?\d\d?\s*%"
    r"|(?<!\d)\d\d?\s*% (?:קמח|חיטה|לחם|whole)",
    re.IGNORECASE,
)
_BY_ITSELF: Final = re.compile(r"\s*(?:/|(?:או|or)(?![א-תA-Za-z]))", re.IGNORECASE)
_AFTER_A_CHOICE: Final = re.compile(
    r"(?:/|(?<![א-תA-Za-z])(?:או|or))\s*$", re.IGNORECASE
)


def _is_a_choice(text: str) -> bool:
    """Whether whole bread is one of two in ``text``: "בלחם מלא או לבן"."""
    return any(
        _BY_ITSELF.match(text[hit.end() :])
        or _AFTER_A_CHOICE.search(text[: hit.start()])
        for hit in WHOLE.finditer(text)
    )


_OTHER_GRAIN: Final = anywhere(
    "שניצל|שניצלים|שניצלונים|פנקו|פירורי|פירורים|טמפורה|קריספי|פריך|פריכה|פריכים"
    "|קראנצ'י|ציפוי|מצופה|מצופים|בבלילה|בלילת|קמח|בצק|פסטה|קוסקוס|פתיתים|בורגול"
    "|נודלס|אטריות|אורז|קינואה|גריסים|תירס|קרוטונים|טריאקי|סויה|סייטן|בירה"
    "|breaded|crispy|battered|crusted|panko|crumbs|flour|dough|pasta|couscous|bulgur"
    "|noodles?|rice|quinoa|corn|croutons|teriyaki|soy|seitan|beer|schnitzels?"
)
"""A grain, or wheat, that is in the dish beside its bread."""


def _names_gluten_free_bread(line: MenuLine) -> bool:
    """Whether the menu says of the bread, or of the dish, that it has no
    gluten, or offers it so. "איולי ללא גלוטן" is about the aioli."""
    text = line.everything
    return (
        any(_GLUTEN_FREE.search(value) for value in line.options)
        or Group.GLUTEN in ruled_out(line.name, line.description, line.category)
        or any(
            _OFFER.search(sentence) and _GLUTEN_FREE.search(sentence)
            for sentence in re.split(r"[.\n]", text)
        )
        or _BREAD_WITH_NO_GLUTEN.search(text) is not None
    )


def _offers_a_plate(line: MenuLine) -> bool:
    return _PLATE_OFFER.search(line.text) is not None or any(
        _PLATE_OPTION.search(value.strip()) for value in line.options
    )


# --- Which rule -------------------------------------------------------------------


class _Kind(Enum):
    THE_DISH = 1
    COMES_OFF = 2
    ASK = 3


_ALONE: Final = (_SANDWICH, _LOAF, _WRAP, _TACO, _OPEN)
_WITH_ITS_FILLING: Final = (Use.IS, Use.IN)
_HEADING_OF_OTHER_DISHES: Final = anywhere(
    "סלט|סלטים|מנות|צלחת|צלחות|מרק|מרקים|מאפים|המבורגר|המבורגרים|בורגר|בורגרים|פיצה"
    "|פיצות|עיקריות|ראשונות|תוספות|לחמים|קינוחים|בוקר|ועוד"
    "|salads?|plates?|soups?|mains?|starters?|sides?|burgers?|pizzas?|breakfasts?|more"
)


def _is_filled(record: Mapping[str, Any], line: MenuLine) -> bool:
    """Whether something is in the pita: a pita alone, or with za'atar, is
    itself what was ordered."""
    groups = record["groups"]
    return find(*_SOLD_ON_A_PLATE_TOO).search(line.text) is not None or any(
        groups[group] in ("removable", "core")
        for group in (Group.MEAT, Group.FISH_SEAFOOD, Group.EGG)
    )


def _by_name(record: Mapping[str, Any], line: MenuLine) -> _Kind | None:
    name = line.name
    too = find(*_SOLD_ON_A_PLATE_TOO).search(line.text) is not None
    filled = _is_filled(record, line)
    if _used(name, _POCKET, *_WITH_ITS_FILLING) and filled:
        rolled = find(*ROLL).search(name) is not None and not too
        return _Kind.THE_DISH if rolled else _Kind.ASK
    if any(_used(name, words, Use.IN) for words in (_LOAF, _WRAP, _TACO)):
        return _Kind.THE_DISH
    if BLT.search(name) and (
        find(*_BURGER).search(line.category) is None
        or find(*_SANDWICH).search(line.category) is not None
    ):
        return _Kind.THE_DISH
    if find(*_BURGER).search(name) and not _used(name, _SANDWICH, Use.IS):
        return _Kind.COMES_OFF
    if any(_used(name, words, Use.IS) for words in _ALONE) or _used(
        name, _LOAF, Use.ON
    ):
        in_pocket = _used(line.description, _POCKET, Use.IN) or any(
            find(*_POCKET).search(value) for value in line.options
        )
        return _Kind.ASK if in_pocket and too else _Kind.THE_DISH
    if find(*INJERA).search(name) and find(*ROLL).search(name):
        return _Kind.THE_DISH
    if find(*_HOT_DOG).search(name):
        return _Kind.THE_DISH if "in_bread" in record["carb_facts"] else None
    if find(*_SAUSAGE).search(name) and _used(name, _BUN, Use.IN):
        return _Kind.THE_DISH
    if _used(name, _SLICE, Use.ON):
        return _Kind.COMES_OFF
    if (
        "in_bread" in record["carb_facts"]
        and _opens_with(name, _SLICE, _BUN)
        and re.search(r"\s(?:עם|במילוי|with)\s", name)
    ):
        # "חלה עם שניצל", "a roll with egg salad": filled, whatever its name.
        return _Kind.THE_DISH
    return None


def _by_the_rest(line: MenuLine) -> _Kind | None:
    """For a dish that the model saw in bread and whose name says nothing."""
    heading, text = line.category, line.description
    if _used(text, _POCKET, Use.IN) or any(
        find(*_POCKET).search(value) for value in line.options
    ):
        return _Kind.ASK
    if find(*_BURGER).search(heading) or find(*_BURGER).search(text):
        only_past = re.search(r"מעבר ל|לא רק|beyond|besides", heading, re.IGNORECASE)
        if only_past is None:
            return _Kind.COMES_OFF
    if _HEADING_OF_OTHER_DISHES.search(heading) is None:
        # "In a pita / laffa / baguette": the diner picks, and a pita comes off.
        if _used(heading, _POCKET, Use.IN):
            return _Kind.ASK
        if any(find(*words).search(heading) for words in _ALONE):
            return _Kind.THE_DISH
        if find(*_POCKET).search(heading):
            return _Kind.ASK
    if any(_used(text, words, Use.IN) for words in (_SANDWICH, _LOAF, _WRAP, _TACO)):
        return _Kind.THE_DISH
    if _used(text, _LOAF, Use.ON) or _opens_with(text, _SANDWICH, _LOAF, _WRAP):
        return _Kind.THE_DISH
    if any(find(*words).search(v) for words in (_LOAF, _WRAP) for v in line.options):
        return _Kind.THE_DISH
    if _used(text, _SLICE, Use.ON) or _opens_with(text, _SLICE):
        return _Kind.COMES_OFF
    return None


_SOUP: Final[Words] = ("מרק|סופה|סופת|צ'ורבה", "soup|sopa|soupe|zuppa|chorba")


def _is_a_soup(name: str) -> bool:
    """Whether the dish is a soup, and a bread in its name is what it is made
    of ("sopa de tortilla"), not what comes with it or holds it."""
    soup, bread = find(*_SOUP).search(name), find(*_BREADS).search(name)
    if soup is None or Use.IS not in uses(name, _SOUP):
        return False
    return bread is None or (
        _OF_IT.fullmatch(name[soup.end() : bread.start()]) is not None
        and Use.IN not in uses(name, _BREADS)
    )


_OF_IT: Final = re.compile(
    r"\s+(?:(?:של|דה(?: לה)?|de(?: la)?|di|of)\s+)?", re.IGNORECASE
)


def _only_beside(record: Mapping[str, Any], line: MenuLine) -> bool:
    """Whether the bread stands only in a list of what comes with the dish:
    "herring, sour cream, butter and toast"."""
    return (
        {"coated", "carb_body"}.isdisjoint(record["carb_facts"])
        and find(*_BREADS).search(f"{line.name}\n{line.category}") is None
        and find(*_COOKED_IN_BREAD).search(line.text) is None
        and find(*_DOUGH).search(line.text) is None
        and _OTHER_GRAIN.search(line.text) is None
        and set(uses(line.description, _BREADS)) == {Use.BESIDE}
    )


def _kind(record: Mapping[str, Any], line: MenuLine) -> _Kind | None:
    if _is_a_soup(line.name):
        return None
    if sold_as_keto(line) or any(
        _NO_BREAD_OF_GRAIN.search(field) for field in (line.name, line.description)
    ):
        return None
    if find(*_DOUGH).search(line.name):
        return None
    if Use.IS in uses(line.name, _COOKED_IN_BREAD):
        return _Kind.THE_DISH
    named = _by_name(record, line)
    if named is not None:
        return named
    if _ON_A_PLATE.search(line.name) or "in_bread" not in record["carb_facts"]:
        return None
    kind = _by_the_rest(line)
    return _Kind.COMES_OFF if kind is None and _only_beside(record, line) else kind


# --- What it does to the record ---------------------------------------------------


@dataclass
class _Draft:
    """A record being changed, and the words it is about."""

    record: _Record
    line: MenuLine

    def __post_init__(self) -> None:
        old = self.record
        self.record = {
            **old,
            "groups": dict(old["groups"]),
            "evidence": dict(old.get("evidence", {})),
            "option_exists": list(old.get("option_exists", [])),
            "carb_facts": list(old["carb_facts"]),
        }

    def role(self, group: Group) -> Role:
        return Role(self.record["groups"][group])

    def put(self, group: Group, role: Role, *, offered: bool = False) -> None:
        self.record["groups"][group.value] = role.value
        options = [g for g in self.record["option_exists"] if g != group]
        self.record["option_exists"] = [*options, group.value] if offered else options
        if role is Role.NONE:
            self.record["evidence"].pop(group, None)

    def at_least(self, group: Group, role: Role) -> None:
        if ROLE_STRENGTH[self.role(group)] < ROLE_STRENGTH[role]:
            self.put(group, role)
            hit = find(*_BREADS).search(self.line.everything)
            words = (hit["he"] or hit["en"]) if hit else ""
            if words and group.value not in self.record["evidence"]:
                self.record["evidence"][group.value] = words

    def has(self, *facts: str) -> bool:
        return not set(facts).isdisjoint(self.record["carb_facts"])

    def change(self, *, add: tuple[str, ...] = (), drop: tuple[str, ...] = ()) -> None:
        kept = [f for f in self.record["carb_facts"] if f not in (*drop, *add)]
        self.record["carb_facts"] = [*kept, *add]

    def only_bread_shows(self, group: Group) -> bool:
        """Whether the bread is all that says ``group`` is in the dish."""
        if self.has("coated", "carb_body", "sweet_or_starch_cooked_in"):
            # A falafel is a body of legumes, and its grain is still the pita.
            if self.has("coated", "sweet_or_starch_cooked_in") or (
                self.role(Group.LEGUMES) is not Role.CORE
            ):
                return False
        if _OTHER_GRAIN.search(self.line.text):
            return False
        words = self.record["evidence"].get(group, "")
        return not words or find(*_BREADS).search(words) is not None


def _take_off(draft: _Draft, *, offered: bool) -> None:
    """The bread is a part that can be left."""
    for group in WHEAT:
        if draft.role(group) is Role.CORE and draft.only_bread_shows(group):
            draft.put(group, Role.REMOVABLE)
        if offered and draft.role(group) is Role.REMOVABLE:
            draft.put(group, Role.REMOVABLE, offered=True)
    _what_is_left(draft)


_NO_BUN: Final = anywhere(
    "(?:ללא|בלי|במקום) (?:ה)?(?:לחמני?יה|לחמני?ית|לחם)|(?:without|no) (?:a )?bun"
    "|bunless|קציצת|קציצה|קציצות|patty|patties"
)


def _put_the_bun_on(draft: _Draft) -> None:
    """A burger comes in a bun that can be left, whether or not the menu writes
    it (D89). The bun has no word here, so it gets no evidence."""
    line = draft.line
    if (
        Use.IS in uses(line.name, _BURGER)
        and not _ON_A_PLATE.search(line.text)
        and not _NO_BUN.search(line.everything)
        and not _names_gluten_free_bread(line)
    ):
        for group in WHEAT:
            if draft.role(group) in (Role.NONE, Role.POSSIBLE):
                draft.put(group, Role.REMOVABLE)
                draft.record["evidence"].pop(group.value, None)
        if not draft.has("carb_body", "coated", "missing_info"):
            draft.change(add=("in_bread",))
        _what_is_left(draft)


def _what_is_left(draft: _Draft) -> None:
    """Without its bread, a dish of meat, fish or egg is low in carbohydrate:
    ``in_bread`` with no ``keto_core`` says that the bread cannot go."""
    if (
        not draft.has("in_bread")
        or draft.has("keto_core", "carb_body", "missing_info")
        or Role.CORE
        not in (draft.role(g) for g in (Group.MEAT, Group.FISH_SEAFOOD, Group.EGG))
    ):
        return
    draft.change(add=("keto_core",))
    if draft.has("sweet_or_starch_cooked_in"):
        return
    coated = draft.has("coated")
    if draft.record["carb_load"] == "high" or not coated:
        draft.record["carb_load"] = "moderate" if coated else "trace"


_WHEAT_NAMED: Final[Words] = (
    "חיטה|קמח לבן|שעורה|כוסמין|שיפון|בורגול|קוסקוס|פתיתים|פריקה|פריקי|סולת|פסטה"
    "|סייטן|שניצל|שניצלים|שניצלונים|פנקו|טמפורה|פירורי לחם|פירורים",
    r"wheat(?![\s\-]*free)|white flour|barley|spelt|rye|bulgh?ur|couscous|ptitim"
    "|freekeh|farro|semolina|pasta|seitan|schnitzels?|panko|tempura|bread ?crumbs"
    "|breaded|battered",
)
"""Wheat or its kin, and the foods that are made of it."""
_NO_WHEAT: Final = re.compile(
    r"(?<![א-ת])(?:לא|אין|אינו|אינה|ללא|בלי) (?:מכילה? )?(?:כל )?חיטה(?![א-ת])"
    r"|\b(?:no|without|(?:does not|doesn['’]t) contain)(?: any)? wheat\b",
    re.IGNORECASE,
)


def _of_injera(line: MenuLine) -> bool:
    """Whether the bread is an injera, and no word names wheat, in it or in
    what fills it."""
    return (
        find(*INJERA).search(line.name) is not None
        or _used(line.description, INJERA, Use.IN)
    ) and find(*_WHEAT_NAMED).search(_NO_WHEAT.sub("", line.text)) is None


def _ask_about_the_injera(draft: _Draft) -> None:
    """Teff has no gluten, and an injera is often mixed with wheat or barley.
    Flour that another part of the dish has stays as it is."""
    role = draft.role(Group.GLUTEN)
    shown = draft.record["evidence"].get(Group.GLUTEN, "")
    of_the_bread = draft.only_bread_shows(Group.GLUTEN) or (
        find(*INJERA).search(shown) is not None
        and _OTHER_GRAIN.search(shown) is None
        and not draft.has("coated")
    )
    if role in (Role.NONE, Role.POSSIBLE) or of_the_bread:
        draft.put(Group.GLUTEN, Role.POSSIBLE)
        hit = find(*INJERA).search(draft.line.text)
        if hit and not shown:
            draft.record["evidence"][Group.GLUTEN.value] = hit["he"] or hit["en"]
    elif role is Role.REMOVABLE:
        # The croutons can go, and the injera may still have wheat.
        also = {*draft.record.get("also_possible", []), Group.GLUTEN.value}
        draft.record["also_possible"] = [g.value for g in Group if g in also]


def _make_it_the_dish(draft: _Draft) -> None:
    line, record = draft.line, draft.record
    words = line.everything
    corn = CORN.search(words) is not None or any(
        _ONLY_CORN.fullmatch(value) for value in line.options
    )
    for group in (Group.GRAINS, *(() if corn else (Group.REFINED_GRAIN,))):
        draft.at_least(group, Role.CORE)
    if draft.role(Group.GLUTEN) is Role.REMOVABLE or not corn:
        if _names_gluten_free_bread(line):
            _gluten_by_choice(draft)
        elif _of_injera(line):
            _ask_about_the_injera(draft)
        else:
            draft.at_least(Group.GLUTEN, Role.CORE)
    if (
        WHOLE.search(words)
        and not NOT_ALL_WHOLE.search(words)
        and not _OTHER_GRAIN.search(line.text.replace("קמח", ""))
    ):
        by_choice = (
            _OFFER.search(line.text) is not None
            or _is_a_choice(line.text)
            or any(WHOLE.search(value) for value in line.options)
            and len(line.options) > 1
        )
        if by_choice:
            _offer(draft, Group.REFINED_GRAIN)
        else:
            draft.put(Group.REFINED_GRAIN, Role.NONE)
    drop = ["keto_core"]
    if draft.role(Group.LEGUMES) is not Role.CORE:
        drop.append("carb_body")
    draft.change(add=("in_bread",), drop=tuple(drop))
    record["carb_load"] = "high"
    if _says_no_filling(draft):
        draft.change(add=("missing_info",), drop=("carb_body",))
        record["protein_level"] = "unknown"


def _gluten_by_choice(draft: _Draft) -> None:
    """The menu names bread without gluten. When that is an offer, the bread
    that comes without asking has it, also where the model wrote none."""
    line = draft.line
    offered = _OFFER.search(line.text) is not None or any(
        _GLUTEN_FREE.search(value) for value in line.options
    )
    if not _OTHER_GRAIN.search(line.text) and (
        offered or draft.role(Group.GLUTEN) is not Role.NONE
    ):
        _offer(draft, Group.GLUTEN)


def _offer(draft: _Draft, group: Group) -> None:
    """The menu offers this bread without ``group``. The bread's own word is
    not what to leave out, so it is no evidence here."""
    draft.put(group, Role.REMOVABLE, offered=True)
    draft.record["evidence"].pop(group.value, None)


_ONLY_A_BREAD: Final = re.compile(
    r"^\W*(?:ה|ב)?(?:כריך|סנדוויץ['’׳]?|סנדביץ['’׳]?|טורטי?יה|באגט|בגט|טוסט|ראפ"
    r"|sandwich|tortilla|wrap|baguette|toast)\W*$",
    re.IGNORECASE,
)
_HOW_IT_COMES: Final = re.compile(
    r"(?:^|(?<=[.,*\n]))\s*(?:מוגש|מוגשת|ניתן|אפשר|בתוספת|לבחירה|served|available|add)"
    r"[^.*\n]*",
    re.IGNORECASE,
)
_NOT_A_FILLING: Final = frozenset(
    {*WHEAT, Group.DEEP_FRIED, Group.ADDED_SUGAR, Group.HONEY}
)


def _says_no_filling(draft: _Draft) -> bool:
    """A bread for a name, and nothing about what is in it: "טורטייה"."""
    line = draft.line
    left = _HOW_IT_COMES.sub("", line.description)
    return (
        _ONLY_A_BREAD.match(line.name) is not None
        and not line.options
        and re.search(r"[^\W\d_]", left) is None
        and not draft.has("coated", "sweet_or_starch_cooked_in")
        and all(
            draft.role(group) is Role.NONE
            for group in Group
            if group not in _NOT_A_FILLING
        )
    )


def with_bread(record: Mapping[str, Any], line: MenuLine) -> _Record:
    """``record``, already mended, with the bread as the owner's rule reads it
    (module docstring). A new object; ``record`` is not changed."""
    given, line = dict(record), line.heard()
    if given["item_type"] not in ("dish", "deal"):
        return given
    kind = _kind(given, line)
    draft = _Draft(dict(given), line)
    plate = _offers_a_plate(line)
    if kind is None:
        if draft.role(Group.GRAINS) is not Role.CORE:
            _what_is_left(draft)
    elif kind is _Kind.COMES_OFF:
        _take_off(draft, offered=plate)
        if draft.has("in_bread") and _names_gluten_free_bread(line):
            _gluten_by_choice(draft)
        if not draft.has("in_bread") and not plate:
            _put_the_bun_on(draft)
    elif plate or kind is _Kind.ASK:
        if kind is _Kind.ASK:
            draft.change(add=("in_bread",))
            for group in WHEAT:
                if group is not Group.GLUTEN or not _names_gluten_free_bread(line):
                    draft.at_least(group, Role.REMOVABLE)
        _take_off(draft, offered=plate)
        if plate and draft.has("keto_core"):
            draft.change(add=("keto_option_exists",))
        if not plate:
            draft.record["bread"] = Bread.ASK_FOR_PLATE.value
    else:
        _make_it_the_dish(draft)
    fixed = draft.record
    cooked_through = draft.has("in_bread") and not draft.has("coated", "carb_body")
    if (
        "bread" not in fixed
        and (cooked_through or (kind is _Kind.THE_DISH and not plate))
        and not draft.has("keto_core")
        and draft.role(Group.GRAINS) is Role.CORE
    ):
        fixed["bread"] = Bread.IS_THE_DISH.value
    for key in ("evidence", "option_exists"):
        if key not in given and not fixed[key]:
            del fixed[key]
    if answer_errors(fixed):
        return given
    fixed["carb_facts"] = _in_order(fixed["carb_facts"], given["carb_facts"])
    return fixed


def _in_order(facts: list[str], given: list[str]) -> list[str]:
    """The same list when nothing changed, whatever the order it came in."""
    return list(given) if set(facts) == set(given) else facts
