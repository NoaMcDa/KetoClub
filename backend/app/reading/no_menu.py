"""Whether the pages of a scan are a text that is no menu (#931, D111).

The structurer makes a dish of every line that could be one, so a notice from
the house committee opened as a menu. :func:`is_no_menu` answers yes only when
every sign agrees, because a real menu that is refused is worse than a notice
that is opened. The pages, taken together,

* were read well: Tesseract was sure of :data:`WELL_READ` of the words, or they
  are a PDF's own text. A menu read badly has few words anyone would know;
* hold :data:`MIN_WORDS` Hebrew words or more. A text in English has an answer of
  its own (D40);
* name next to no food, drink or section of a menu: under :data:`FOOD_SHARE` of
  their words are in the lists the rules judge dishes by;
* use :data:`MIN_PLAIN_WORDS` different words of a notice or a letter ("please",
  "between", "regards"), which a list of dishes does not; and
* price fewer than :data:`PRICED_LINES` lines. A menu often has no price, so
  having none says nothing. Having some says it may be one.

**What it lets through**: a price list of another business, a text about food (a
recipe, an article), and a notice that was read badly.

Pure: no I/O, never raises.
"""

import re
from collections.abc import Iterable, Sequence
from functools import cache
from typing import Final

from app.keto.vocabulary import vocabulary
from app.reading.readable import sure_share
from app.reading.structure import page_lines, primary_script
from app.reading.words import PageWords

WELL_READ: Final = 0.85
"""The share of the words Tesseract must be sure of, as in
:mod:`app.reading.struggled`."""

MIN_WORDS: Final = 8
"""Fewer Hebrew words than this may be a short list of names nobody here
knows."""

FOOD_SHARE: Final = 0.05
"""The drawn menus that were read well had 0.59 or more, and invented lists of
unusual dishes 0.12 or more; the drawn notices had 0.02 at most (D111)."""

MIN_PLAIN_WORDS: Final = 3
"""How many different words of :data:`_PLAIN` a text that is no menu uses."""

PRICED_LINES: Final = 3
"""This many priced lines are a price list, and may be a menu."""

_WORD: Final = re.compile("[א-ת][א-ת'\"]*[א-ת]")
_PREFIXES: Final = "ושהבכלמ"

_EVERYDAY: Final = frozenset(
    "אדום אדומה אדמה אחרונות אלף בוקר ביתי הבית האש ים ילדים כתום לבן לבנה לשון מים "
    "חמים מלא מעורב מצומצם קר קרה קלה צד בצד ראשונה ראשונות שחורה שלנו שועל תאי עלי "
    "המיוחדים מיוחדים פתיחה חמוץ בן אנד אפ לו מון מק פורט רוקט רול טי קורונה".split()
)
"""Words of the food lists that any text may use."""

_FOOD_TOO: Final = frozenset(
    "תפריט מנות ארוחת ארוחה עסקית עסקיות מסעדה מסעדת שף גריל בגריל טבעוני טבעונית "
    "קינוח בשרי חלבי תבלינים לימון שקדים אגוזים צלויה צלויים "
    "יקב בקבוק ורמוט נגרוני קברנה סוביניון מרלו שרדונה ריזלינג רוזה למברוסקו".split()
)
"""Words of a menu that the lists of the rules do not hold."""

_PLAIN: Final = frozenset(
    "את אין לא כי אנא נא ניתן יש היא הוא אנו אנחנו אתם אתכם שלכם ביום בשעה בשעות השעות "
    "שעות השעה לפני אחרי לאחר עד בין כדי אשר תהיה יהיה תתבצע יתבצע יתקיים תתקיים "
    "להתקשר התקשרו לפרטים נוספים לשאלות שלום תודה בברכה בכבוד רב יקרים הודעה דיירים "
    "דיירי הדיירים ועד חניה החניה רכב הרכב שימו לב בלבד אסור מותר חובה הזמנה להזמינכם "
    "חינם אפשר לשעה לחודש שיעור הורים כניסה הכניסה חשבון תשלום בעלי בעליו".split()
)
"""Words of a notice or a letter."""


def is_no_menu(pages: Sequence[PageWords]) -> bool:
    """Whether every sign says that ``pages`` hold a text and no menu (see the
    module docstring)."""
    photographed = [word for page in pages if not page.styled for word in page.words]
    if photographed and sure_share(photographed) < WELL_READ:
        return False
    words = [
        found
        for page in pages
        for word in page.words
        for found in _WORD.findall(word.text)
    ]
    if len(words) < MIN_WORDS or food_share(words) >= FOOD_SHARE:
        return False
    if len(_PLAIN.intersection(words)) < MIN_PLAIN_WORDS:
        return False
    script = primary_script(pages)
    priced = sum(
        line.priced
        for page in pages
        for block in page_lines(page, script)
        for line in block
    )
    return priced < PRICED_LINES


def food_share(words: Sequence[str]) -> float:
    """The share of the Hebrew ``words`` that a menu is made of."""
    return sum(map(_is_food, words)) / len(words) if words else 0.0


def _is_food(word: str) -> bool:
    food = _food_words()
    if word in _EVERYDAY:
        return False
    # Up to two letters are joined before a word: "and", "the", "with", "in".
    return any(
        word[cut:] in food
        for cut in range(min(3, len(word) - 2))
        if all(letter in _PREFIXES for letter in word[:cut])
        and (cut == 0 or word[cut:] not in _EVERYDAY)
    )


@cache
def _food_words() -> frozenset[str]:
    """Every word of the Hebrew lists of foods, drinks and menu sections."""
    known = vocabulary()
    phrases: Iterable[str] = (
        *known.known_food_words_he,
        *known.non_keto_bases_he,
        *known.non_keto_drink_bases_he,
        *known.carb_modifier_counterparts_he,
        *known.dish_kinds.drink_name_triggers_he,
        *known.plant_triggers_he,
        *known.dairy_triggers_he,
        *known.filling_protein_triggers_he,
        *known.pasted.section_names_he,
    )
    return (
        frozenset(word for phrase in phrases for word in _WORD.findall(phrase))
        | _FOOD_TOO
    ) - _EVERYDAY
