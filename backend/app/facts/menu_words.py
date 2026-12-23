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
  (:func:`ruled_out`): "אופציה טבעונית" (a vegan option), "לא טבעוני" and
  "גבינה טבעונית" (one part of the dish) are none. :func:`called` reads any
  other words in the same way.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Iterator
from dataclasses import dataclass
from enum import Enum
from functools import cache
from typing import Final

from app.facts.names import Group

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


@dataclass(frozen=True)
class Mark:
    """A restaurant's own word on a whole dish."""

    words: str
    """The words, as regex alternatives."""
    rules_out: frozenset[Group]
    """The groups it says are not in the dish."""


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
"""The marks, and what each says is not in the dish."""

NOT_THE_DISH: Final = re.compile(
    rf"(?<![{HEBREW}])[והבל]?(?:אופצי|אפשר|ניתן|גרס|לבחיר|בחיר|תוספת|להוסיף|להמיר)"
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
def find(hebrew: str, english: str) -> re.Pattern[str]:
    """Finds words the dish has, Hebrew ones (group ``he``, with no particle)
    and English ones (group ``en``), each a list of regex alternatives. A
    space also matches a hyphen, and a geresh may be left out."""
    before = rf"(?<!ללא )(?<!בלי )(?<!without )(?<![{HEBREW}])[ושהבכלמ]{{0,3}}"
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


@cache
def _at_the_end(words: str) -> re.Pattern[str]:
    return re.compile(rf"(?:^|(?<= ))(?:{words})$", re.IGNORECASE)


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
_NO: Final = re.compile(rf"(?<![{HEBREW}])לא(?![{HEBREW}])|\bnot\b", re.IGNORECASE)


def sold_as_keto(line: MenuLine) -> bool:
    """Whether the name or the heading sells the dish as keto, which is more
    than an offer ("אפשר בגרסת קטו") and not a denial."""
    return any(
        _KETO.search(field) and not NOT_THE_DISH.search(field) and not _NO.search(field)
        for field in (line.name, line.category)
    )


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


def ruled_out(name: str, description: str, category: str) -> frozenset[Group]:
    """The groups that the menu's own marks say are not in the dish.

    A mark is the end of a phrase: "מוסקה טבעונית" as a name, or a phrase of
    its own, "טבעוני", in a description. A longer phrase of a description
    ("קציצות ברוטב טבעוני") is not read as a mark: it may be about one part.
    """
    found: set[Group] = set()
    for field, whole_only in ((name, False), (category, False), (description, True)):
        if NOT_THE_DISH.search(field):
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


def offers(text: str, group: Group) -> bool:
    """Whether the menu's offer is about the whole group ("ניתן ללא גלוטן",
    "אפשר טבעוני") and not about one part, such as the plate version."""
    return any(
        group in mark.rules_out and anywhere(mark.words).search(text) is not None
        for mark in MARKS
    )
