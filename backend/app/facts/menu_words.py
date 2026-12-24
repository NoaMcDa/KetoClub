"""How the server reads the words of a menu line (D77, D80).

:mod:`app.facts.dish_table`, :mod:`app.facts.bread` and
:mod:`app.facts.menu_says` look words up in a dish's name, heading,
description and options. The guards they share are here:

* a Hebrew word may have the particles ו, ש, ה, ב, כ, ל, מ joined before it and
  must end where the list says it ends, so "מוס" (mousse) is not found in
  "מוסקה". Python's ``\\b`` is not used. A word after "ללא" or "בלי" does not
  count (:func:`find`);
* a word says different things in different places (:class:`Use`): a dish "in
  a baguette", "with a baguette", "on a brioche"; "French toast" is no toast;
* a mark ("טבעוני") counts only when it is about the whole dish
  (:func:`ruled_out`): "אופציה טבעונית" (a vegan option), "לא טבעוני",
  "גבינה טבעונית" (one part of the dish) and "עוף / טבעוני" (one of several)
  are none. Where it is not clear, it is none, and the app asks. :func:`called`
  reads any other words in the same way;
* a mark is written in several ways, and is at times denied:
  :func:`heard` gives the text in one form, and without what the menu says it
  does not offer ("אין לחם ללא גלוטן").

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Iterator
from dataclasses import dataclass, replace
from enum import Enum
from functools import cache, lru_cache
from typing import Final

from app.facts.names import Group

LOGIC_VERSION: Final = 3
"""Raise it when the code here reads the same words in another way
(:data:`app.facts.reading.READING_FINGERPRINT`)."""

HEBREW: Final = "\u0590-\u05ff"

Words = tuple[str, str]
"""Words to look for, as regex alternatives: Hebrew, and English."""


@dataclass(frozen=True)
class MenuLine:
    """The words of one dish, as the menu prints them."""

    name: str
    """The dish's name."""
    description: str = ""
    """What stands under it."""
    category: str = ""
    """The heading it stands under."""
    options: tuple[str, ...] = ()
    """The values of its option groups."""

    @property
    def text(self) -> str:
        """The name and the description."""
        return f"{self.name}\n{self.description}"

    @property
    def everything(self) -> str:
        """Every word the menu says about the dish."""
        return "\n".join((self.name, self.description, self.category, *self.options))

    def heard(self) -> "MenuLine":
        """The same line through :func:`heard`."""
        return replace(
            self,
            name=heard(self.name),
            description=heard(self.description),
            category=heard(self.category),
            options=tuple(map(heard, self.options)),
        )


@dataclass(frozen=True)
class Mark:
    """A restaurant's own word on a whole dish."""

    words: str
    """The words, as regex alternatives."""
    rules_out: frozenset[Group]
    """The groups it says are not in the dish."""


_MEAT: Final = frozenset({Group.MEAT, Group.PROCESSED_MEAT})

_VEGAN: Final = Mark(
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
)
# Some kitchens call a dish with fish or gelatin vegetarian: still ask.
_VEGETARIAN: Final = Mark("צמחוני|צמחונית|צמחוניים|צמחוניות|vegetarian", _MEAT)
_NO_GLUTEN: Final = Mark(
    "ללא גלוטן|נטול גלוטן|נטולת גלוטן|gluten free", frozenset({Group.GLUTEN})
)

MARKS: Final[tuple[Mark, ...]] = (
    _VEGAN,
    _VEGETARIAN,
    _NO_GLUTEN,
    Mark(
        "ללא חלב|ללא מוצרי חלב|פרווה|dairy free|parve|pareve",
        frozenset({Group.DAIRY}),
    ),
    Mark(
        "ללא סוכר|ללא תוספת סוכר|sugar free|no added sugar",
        frozenset({Group.ADDED_SUGAR}),
    ),
)
"""The marks, and what each says is not in the dish."""

NOT_THE_DISH: Final = re.compile(
    rf"(?<![{HEBREW}])[והבל]?(?:אופצי|אפשר|ניתן|גרס|לבחיר|בחיר|תוספת|להוסיף|להמיר)"
    r"|\b(?:options?|optional|available|can be|version|choice|choose|add)\b",
    re.IGNORECASE | re.ASCII,
)
"""Words that make a mark an offer. They void the marks of their own field:
the name, the description or the category."""

_NEGATION: Final = frozenset(
    "לא אין אינו אינה אינם אינן איננו איננה כמעט not no non isn't almost never".split()
)
_WORD: Final = re.compile(r"[^\W\d_]+(?:['’׳\"״][^\W\d_]+)*")


def _spelled(words: str) -> str:
    """A row's words, with a hyphen for a space and any or no geresh. A space
    that may be left out ("milk ?shake") stays one that may."""
    words = words.replace("'", "['’׳]?").replace(" ?", r"[\s\-־]*")
    return words.replace(" ", r"[\s\-־]+")


@cache
def find(hebrew: str, english: str) -> re.Pattern[str]:
    """Finds words the dish has, Hebrew ones (group ``he``, with no particle)
    and English ones (group ``en``), each a list of regex alternatives. A
    space also matches a hyphen, and a geresh may be left out."""
    before = rf"(?<!ללא )(?<!בלי )(?<!without )(?<![{HEBREW}])(?<![{HEBREW}]['’׳])"
    before += "[ושהבכלמ]{0,3}"
    return re.compile(
        rf"{before}(?P<he>{_spelled(hebrew)})(?!['’׳\"״]?[{HEBREW}])"
        rf"|(?<!without )(?<![A-Za-z])(?P<en>{_spelled(english)})(?![A-Za-z])",
        re.IGNORECASE,
    )


@cache
def anywhere(words: str) -> re.Pattern[str]:
    """Finds words of either language, whatever stands before them."""
    return re.compile(
        rf"(?<![{HEBREW}A-Za-z])[ושהבכלמ]{{0,3}}(?:{_spelled(words)})"
        rf"(?![{HEBREW}A-Za-z])",
        re.IGNORECASE,
    )


class Use(Enum):
    """How a word for a food stands in its phrase."""

    IS = "the dish is one"
    IN = "the dish is in it"
    ON = "the dish lies on it"
    BESIDE = "it comes beside the dish"
    OTHER = "the word is part of the name of another food"


PHRASES: Final = re.compile(r"[,.;:|()\[\]\n•*]|(?<=\s)[-–—](?=\s)")
"""Where one phrase of a menu ends and the next begins."""

_BESIDE: Final = frozenset(
    "עם ועם לצד ליד בצד בתוספת בליווי with and side plus beside & +".split()
)
_BEFORE_ANOTHER_FOOD: Final = re.compile(
    r"(?:^|\s)[והבל]?(?:סלט|מרק|רצועות|שבבי|פירורי|קרוטוני|צ['’׳]?יפס|קערת"
    r"|פרנץ['’׳]?|תיבול|תבלין|רוטב|french|spanish|melba)\s+$",
    re.IGNORECASE,
)
AFTER_ANOTHER_FOOD: Final = re.compile(
    r"^['’׳]?\s+(?:צ['’׳]?יפס|קרוטונים|ספרדית|chips?|croutons?|crumbs?|soup|salads?"
    r"|bowls?|cookies?|espa[nñ]ola|strips?|fries|sauce|seasoning)(?![A-Za-zא-ת])",
    re.IGNORECASE,
)
"""What after a word for a food makes it part of another one's name."""


def uses(text: str, words: Words) -> Iterator[Use]:
    """How each of ``words`` stands in ``text``, one by one."""
    for phrase in PHRASES.split(text):
        for hit in find(*words).finditer(phrase):
            particles = phrase[hit.start() : hit.start("he" if hit["he"] else "en")]
            before = phrase[: hit.start()]
            near = before.lower().split()
            if (
                "ב" in particles
                or near[-1:] == ["בתוך"]
                or (hit["en"] and not {"in", "inside"}.isdisjoint(near[-3:]))
            ):
                yield Use.IN
            elif _BEFORE_ANOTHER_FOOD.search(before) or AFTER_ANOTHER_FOOD.search(
                phrase[hit.end() :]
            ):
                yield Use.OTHER
            elif not {"על", "on", "over", "atop"}.isdisjoint(near[-4:]):
                yield Use.ON
            elif "ו" in particles or not _BESIDE.isdisjoint(near):
                yield Use.BESIDE
            else:
                yield Use.IS


KETO: Final = "קיטו|קטו|קטוגני|קטוגנית|קטוגניים|קטוגניות|keto|ketogenic"
_KETO: Final = anywhere(KETO)
_NOT_KETO: Final = re.compile(
    rf"(?<![{HEBREW}])לא(?![{HEBREW}])|\b(?:not|non)\b", re.IGNORECASE
)
_LIGHT_TOO: Final = re.compile(
    rf"\s*[וב]?(?:{KETO}|דל[הת]?[ \-]פחמימ(?:ה|ות)|low[ \-]carb|ללא סוכר|sugar[ \-]free"
    r"|מנות|תפריט|dishes|menu)(?:\s+(?:מנות|תפריט|dishes|menu))?\s*",
    re.IGNORECASE,
)
"""What may stand beside "keto" in a heading that is still all keto."""


def sold_as_keto(line: MenuLine) -> bool:
    """Whether the name or the heading sells the dish as keto, which is more
    than an offer ("אפשר בגרסת קטו"), one choice of several ("קטו / רגיל") or
    half of a heading ("קטו ובריאות"), and not a denial."""
    for field in (line.name, line.category):
        if (
            _KETO.search(field) is None
            or NOT_THE_DISH.search(field)
            or _CHOICE.search(field)
            or _NOT_KETO.search(field)
        ):
            continue
        values = _LIST.split(field) if field is line.category else _SLASH.split(field)
        if len(values) == 1 or all(_LIGHT_TOO.fullmatch(value) for value in values):
            return True
    return False


def called(words: str, *fields: str) -> bool:
    """Whether the menu says ``words`` of the dish itself: "עוגה ללא קמח", and
    not an offer ("אפשר ללא גלוטן"), a denial, or what comes beside it ("with
    gluten free ice cream")."""
    for field in fields:
        if NOT_THE_DISH.search(field):
            continue
        for phrase in PHRASES.split(field):
            hit = anywhere(words).search(phrase)
            if hit and (_BESIDE | _NEGATION).isdisjoint(
                phrase[: hit.start()].lower().split()
            ):
                return True
    return False


# --- The marks -------------------------------------------------------------------

_ANY_MARK: Final = "(?:" + "|".join(_spelled(mark.words) for mark in MARKS) + ")"
_END: Final = rf"(?![{HEBREW}A-Za-z])"
_ONE_FORM: Final[tuple[tuple[re.Pattern[str], str], ...]] = tuple(
    (re.compile(pattern, re.IGNORECASE), mark)
    for pattern, mark in (
        (
            rf"(?<![{HEBREW}])(?:מתאי(?:ם|מה|מים|מות)|מותא(?:ם|מת)) (?:גם )?"
            rf"(?:לצמחוני(?:ם|ות) ו)?ל?טבעוני(?:ם|ות){_END}",
            "טבעוני",
        ),
        (
            rf"(?<![{HEBREW}])(?:מתאי(?:ם|מה|מים|מות)|מותא(?:ם|מת)) "
            rf"לצמחוני(?:ם|ות){_END}",
            "צמחוני",
        ),
        (r"\bsuitable for (?:vegetarians (?:and|&) )?vegans\b", "vegan"),
        (r"\bsuitable for vegetarians\b", "vegetarian"),
        (r"\bvegan[ \-]friendly\b", "vegan"),
        (r"\bvegetarian[ \-]friendly\b", "vegetarian"),
        (
            rf"(?<![{HEBREW}])(?:לא|אינו|אינה|אינם|אינן) מכיל(?:ה|ים|ות)? גלוטן{_END}",
            "ללא גלוטן",
        ),
        (r"\b(?:does not contain|contains no) gluten\b", "gluten free"),
    )
)
"""The ways a menu writes a mark, and the one that :data:`MARKS` knows."""
_CODES: Final = {
    "GF": "gluten free",
    "DF": "dairy free",
    "VE": "vegan",
    "VGN": "vegan",
    # Vegan on one menu and vegetarian on the next: only what both mean.
    "VG": "vegetarian",
    "V": "vegetarian",
}
_CODE: Final = "(?:" + "|".join(sorted(_CODES, key=len, reverse=True)) + ")"
_CODES_OF_THE_DISH: Final = re.compile(
    rf"[(\[]\s*{_CODE}(?:[\s,/|&·]+{_CODE})*\s*[)\]]"
)
"""(VG), (V, GF). Capitals only; "(GF*)" is an offer on most menus."""
_LEGEND: Final = re.compile(rf"(?<![A-Za-z]){_CODE}[)\]]?\s*[-–:=]?\s*(?i:{_ANY_MARK})")
"""A line that explains the marks of the menu: "V - טבעוני, GF - ללא גלוטן"."""
_SIGN: Final = re.compile(
    "(?:[*†‡]+|(?![✓✔✅])[\u2600-\u27bf\u2b00-\u2bff\U0001f300-\U0001faff]\ufe0f?)"
    "[ \t]*(?=[^\\W\\d_])"
)
_NO_WORD: Final = (
    rf"(?:(?<![{HEBREW}])(?:לא|אין|אינו|אינה|אינם|אינן|איננו|איננה|אי"
    rf"|כמעט)(?![{HEBREW}])"
    r"|\b(?:not?|non|cannot|never|almost|nearly)\b|n['’]t\b)"
)
_DENIED: Final = re.compile(
    rf"{_NO_WORD}[^.,;:|()\[\]\n]{{0,40}}?(?<![{HEBREW}A-Za-z])[בלכ]?{_ANY_MARK}{_END}"
    rf"(?:\s*/\s*{_ANY_MARK}{_END})*"
    rf"|(?<![{HEBREW}A-Za-z]){_ANY_MARK}{_END}(?:[^.,;:|()\[\]\n]{{0,25}}\s"
    rf"(?:not available|unavailable|לא (?:זמינ?ה?|קיימ?ת?|אפשרית?))"
    rf"|\s*[-–—:]\s*{_NO_WORD}|\s*[❌✗✘✖🚫])",
    re.IGNORECASE,
)
"""A mark that the menu denies, or an offer that it says it does not make."""
_ADDITION: Final = re.compile(
    rf"(?<![{HEBREW}])(?:ניתן|אפשר) להוסיף(?![{HEBREW}])[^.\n]*", re.IGNORECASE
)


@lru_cache(maxsize=4096)
def heard(text: str) -> str:
    """``text`` with its marks in one form ("מתאים לטבעונים" is "טבעוני", "(GF)"
    is "(gluten free)") and without those it denies: "אין לחם ללא גלוטן" says
    nothing of the dish, and is no offer."""
    legend = _LEGEND.search(text) is not None
    for pattern, mark in _ONE_FORM:
        text = pattern.sub(mark, text)
    if not legend:
        text = _CODES_OF_THE_DISH.sub(
            lambda hit: f"({', '.join(_CODES[c] for c in re.findall(_CODE, hit[0]))})",
            text,
        )
    return _DENIED.sub(" ", text)


_CHOICE: Final = re.compile(
    rf"(?<![{HEBREW}])(?:או|גם|יש|קיים|קיימת|זמינ?ה?|בקשו|שאלו|אם|רגילה?|בשרית?"
    rf"|(?<!פיסטוק )חלבית?)(?![{HEBREW}])"
    r"|\b(?:or|also|ask|if|regular|on request|meat)\b",
    re.IGNORECASE,
)
"""Words that make a mark one of several choices. They void the marks of their
own sentence."""
_SENTENCE: Final = re.compile(r"[.;!?\n]")
_BRACKET: Final = re.compile(r"[(\[]([^()\[\]]*)[)\]]")
_PHRASE: Final = re.compile(r"[,:•*–—()\[\]]|(?<=\s)-(?=\s)")
_SLASH: Final = re.compile(r"[/|]")
_LIST: Final = re.compile(
    rf"[/|,&+]|\band\b|\bor\b|\sו(?=[^ו\W][{HEBREW}]{{2}})", re.IGNORECASE
)
_AND_A_MARK: Final = re.compile(rf" ו(?={_ANY_MARK}{_END})", re.IGNORECASE)
_BESIDE_A_MARK: Final = re.compile(
    r"חריף|חריפה|פיקנטי|פיקנטית|כשר|כשרה|פרווה|spicy|hot|kosher|מנת הבית|גרם|גר"
    "|g|gr|grams?",
    re.IGNORECASE,
)
"""What may stand with a mark in one bracket and is no choice."""

_SOFT_PART: Final = (
    r"(?:[ולבהמ]{0,2}(?:גבינ|רוטב|מיונז|איולי|שמנת|חמאה|חמאת|לחמ|לחם|פיתה|פיתות|חלה"
    r"|פוקצ|באגט|טורטי|קצפת|גלידה|גלידת|פרמזן|מוצרלה|צ['’׳]?דר|פטה|בשמל|יוגורט|לבנה"
    r"|לאבנה|נקניק|בייקון|מרגרינה|סירופ|בצק|בסיס)"
    r"|(?:cheeses?|sauce|mayo|mayonnaise|aioli|buns?|bread|pita|tortilla|wrap|cream"
    r"|butter|parmesan|mozzarella|cheddar|feta|ricotta|yogh?urt|bacon|sausages?|egg"
    r"|patty|dressing|syrup|dough|base|crust|b[eé]chamel)$)"
)
_STARCH_PART: Final = (
    r"[ולבהמ]{0,2}(?:פסטה|ספגטי|פנה|נודלס|אטריות|קוסקוס|פתיתים|קרוטונים|פירורי|סויה"
    r"|צ['’׳]?יפס)"
    r"|(?:pasta|spaghetti|penne|noodles|couscous|croutons|crumbs|soy|chips|fries)$"
)
_A_PART: Final = re.compile(_SOFT_PART, re.IGNORECASE)
_A_PART_WITH_FLOUR: Final = re.compile(f"{_SOFT_PART}|{_STARCH_PART}", re.IGNORECASE)
"""What a word before a mark starts with when the mark is about one part of the
dish: "ברוטב טבעוני", "גבינה טבעונית", and of gluten also "פסטה ללא גלוטן". It is
not read on the first word of a name: a dish called "גלידה טבעונית" is a vegan
ice cream."""
_BEFORE_A_PART: Final = frozenset("עם ועם לצד with and & plus on".split())
_HARMLESS_TAIL: Final = re.compile(
    rf"ביתי|ביתית|קלאסי|קלאסית|אישי|אישית|משפחתי|משפחתית|חריף|חריפה|פיקנטי|פיקנטית"
    rf"|של [{HEBREW}'’׳\"״]+(?: [{HEBREW}'’׳\"״]+)?"
    r"|(?:עם|with) (?:טופו|טמפה|סייטן|ירקות|עדשים|פטריות|tofu|tempeh|seitan|vegetables"
    r"|lentils|mushrooms)",
    re.IGNORECASE,
)
"""What may follow the mark of a whole dish: "מוסקה טבעונית של סבתא"."""
_ANIMAL_VALUE: Final = re.compile(
    "בשר|בשרים|עוף|פרגית|בקר|טלה|הודו|דג|דגים|סלמון|טונה|שרימפס|ביצה|chicken|beef"
    "|lamb|turkey"
    "|pork|fish|salmon|tuna|shrimps?|prawns?",
    re.IGNORECASE,
)
"""A phrase of its own that is an animal food: "עוף 62, טבעוני 56"."""


@cache
def _mark_in(words: str) -> re.Pattern[str]:
    return re.compile(rf"(?:^|(?<= ))(?:{_spelled(words)})(?= |$)", re.IGNORECASE)


def _part(mark: Mark) -> re.Pattern[str]:
    return _A_PART_WITH_FLOUR if mark is _NO_GLUTEN else _A_PART


def _is_about(before: list[str], mark: Mark) -> bool:
    """Whether a mark at the end of a name is about all of it: "מוסקה טבעונית",
    and not "קציצות ברוטב טבעוני"."""
    if before[:1] in (["עוגת"], ["עוגות"]):
        before = before[1:]  # "עוגת גבינה טבעונית" is a cake.
    return len(before) < 2 or not (
        (before[-1].startswith("ב") and before[-1] != "ברולה")
        or any(map(_part(mark).match, before[1:]))
        or any(word.lower() in _BEFORE_A_PART for word in before)
    )


def _bracket_is_about(before: list[str], mark: Mark, *, name: bool) -> bool:
    """The same for a mark in a bracket. It is the dish's ("ניוקי ברוטב עגבניות
    (טבעוני)"), unless a part stands right before it or after "with"."""
    beside = [i for i, word in enumerate(before) if word.lower() in _BEFORE_A_PART]
    if beside:
        near = before[beside[0] :]
    elif name:
        near = before[1:][-1:]
    else:
        near = before if len(before) < 3 else before[-1:]
    return not any(map(_part(mark).match, near))


def _said(value: str, *, name: bool) -> frozenset[Group]:
    """What one phrase says is not in the dish. ``name``: the phrase is the
    dish's name or a heading, where a mark may stand beside other words."""
    joined = " ".join(_WORD.findall(re.sub("[&+]", " and ", value)))
    found: set[Group] = set()
    for mark in MARKS:
        for hit in _mark_in(mark.words).finditer(joined):
            before, after = joined[: hit.start()].split(), joined[hit.end() :].strip()
            if not name:
                whole = not after and before in ([], ["מנה"], ["המנה"])
            elif before or not hit[0].isascii():
                whole = _is_about(before, mark) and (
                    not after or _HARMLESS_TAIL.fullmatch(after) is not None
                )
            else:
                whole = _leads(after, mark)
            if whole:
                found |= mark.rules_out
    return frozenset(found)


_OPENS_WITH_A_MARK: Final = re.compile(rf"\s*{_ANY_MARK}\s+[A-Za-z]", re.IGNORECASE)


def _leads(after: str, mark: Mark) -> bool:
    """Whether an English mark that comes first is about the whole name: "Vegan
    lasagna", and not "Vegan cheese pizza" or "Vegan mayo and fries"."""
    words = after.split()
    for i, word in enumerate(words):
        if word.lower() in ("with", "and", "in", "on", "over", "plus"):
            if i == 0 or _HARMLESS_TAIL.fullmatch(" ".join(words[i:])) is None:
                return False
            words = words[:i]
            break
    return not any(map(_part(mark).match, words[:-1]))


def _alone(value: str) -> frozenset[Group] | None:
    """What a mark that stands alone says; None for any other words."""
    if re.search(r"\d(?!\d*\s*%)", value):
        return None  # A price: "עוף 62 / טבעוני 56".
    joined = " ".join(_WORD.findall(value))
    for mark in MARKS:
        if _mark_in(mark.words).fullmatch(joined):
            return mark.rules_out
    return frozenset() if _BESIDE_A_MARK.fullmatch(joined) else None


_FOR_MORE: Final = re.compile(r"\+\s*\d|₪|ש[\"״]ח|\$")
"""A price beside a mark in a bracket: a version that costs more."""
_NOTHING: Final[frozenset[Group]] = frozenset()


def _of_values(text: str, *, name: bool, bracket: bool = False) -> frozenset[Group]:
    """What a phrase says when it may hold several values. Values between
    slashes are a choice: only what each of them says holds. Marks between bars
    or, in a bracket, commas are all the dish's, and count for nothing beside
    a value that is none ("עוף, טופו, טבעוני")."""
    if bracket and _FOR_MORE.search(text):
        return _NOTHING
    values = re.split(r"[/|,&+]" if bracket else r"[/|]", text)
    if len(values) == 1:
        if re.search(r"\d(?!\d*\s*%)", text) and not name:
            return _NOTHING
        return _said(text, name=name)
    alone = [_alone(value) for value in values if _WORD.search(value)]
    marks = [groups for groups in alone if groups is not None]
    if "/" not in text:
        return _NOTHING.union(*marks) if len(marks) == len(alone) else _NOTHING
    said = [_said(value, name=name) for value in values]
    return said[0].intersection(*said[1:])


def _in_heading(text: str) -> frozenset[Group]:
    """A heading of two kinds ("צמחוני / טבעוני") says of its dishes only what
    both say. "עיקריות - טבעוני" is one kind."""
    parts: list[frozenset[Group]] = []
    for part in filter(_WORD.search, _PHRASE_OF_A_HEADING.split(text)):
        values = [_said(v, name=True) for v in _LIST.split(part) if _WORD.search(v)]
        parts.append(values[0].intersection(*values[1:]) if values else _NOTHING)
    marks = [part for part in parts if part]
    if len(marks) == 1 and len(parts) < 3:
        return marks[0]
    return parts[0].intersection(*parts[1:]) if parts else _NOTHING


_PHRASE_OF_A_HEADING: Final = re.compile(r"[:•*–—()\[\]]|(?<=\s)-(?=\s)")


def _in_sentence(text: str, *, name: bool) -> frozenset[Group]:
    """``name``: the sentence opens the dish's name."""
    found: set[Group] = set()
    pieces = _BRACKET.split(text)
    phrases = [
        phrase
        for piece in pieces[::2]
        for phrase in _PHRASE.split(piece)
        if _WORD.search(phrase) and _alone(phrase) is None
    ]
    before: list[str] = []
    for i, piece in enumerate(pieces):
        if i % 2:
            inside = _of_values(piece, name=False, bracket=True)
            for mark in MARKS:
                if not _bracket_is_about(before, mark, name=name):
                    inside -= mark.rules_out
            found |= inside
            before, name = [], name and not before
            continue
        for phrase in filter(_WORD.search, _PHRASE.split(piece)):
            first = name and not before
            # "Vegan bacon, lettuce and tomato" may be about the bacon.
            leads = len(phrases) > 1 and _OPENS_WITH_A_MARK.match(phrase)
            found |= _of_values(phrase, name=first and not leads)
            name, before = first, _WORD.findall(phrase)
    return frozenset(found)


def ruled_out(name: str, description: str, category: str) -> frozenset[Group]:
    """The groups that the menu's own marks say are not in the dish.

    In the name and in a heading the mark stands at the end of the first phrase
    ("מוסקה טבעונית"), or before it in English ("Vegan lasagna"). Anywhere else
    it is a phrase of its own ("טבעוני"). A longer phrase ("קציצות ברוטב טבעוני",
    "המבורגר, לחמנייה ללא גלוטן") is not read as a mark: it is about one part.
    """
    found: frozenset[Group] = _NOTHING
    for field, given in (("name", name), ("heading", category), ("text", description)):
        text = _ADDITION.sub("", heard(given))
        if (
            NOT_THE_DISH.search(text)
            or _LEGEND.search(given)
            or len(_SIGN.findall(text)) > 1
        ):
            continue
        text = _AND_A_MARK.sub(", ", text.replace(" וללא ", ", ללא "))
        said: set[Group] = set()
        for sentence in _SENTENCE.split(text):
            if _CHOICE.search(sentence):
                continue
            if field == "heading":
                said |= _in_heading(sentence)
            else:
                said |= _in_sentence(sentence, name=field == "name")
        words = [" ".join(_WORD.findall(p)) for p in _PHRASE.split(text)]
        if _mark_in(_VEGAN.words).search(" ".join(words)):
            if _mark_in(_VEGETARIAN.words).search(" ".join(words)):
                said -= _VEGAN.rules_out - _VEGETARIAN.rules_out
            if any(map(_ANIMAL_VALUE.fullmatch, words)):
                said -= _VEGAN.rules_out
        found |= said
    return found


def offers(text: str, group: Group) -> bool:
    """Whether the menu's offer is about the whole group ("ניתן ללא גלוטן",
    "אפשר טבעוני") and not about one part, such as the plate version."""
    return any(
        group in mark.rules_out and anywhere(mark.words).search(text) is not None
        for mark in MARKS
    )
