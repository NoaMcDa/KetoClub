"""The positioned word every reader gives, and what is known about its text.

A reader (the PDF text layer, Tesseract) turns one page into
:class:`PageWords`: words with boxes in the page's own units, ``y`` growing
downwards, each word's text in logical order (a Hebrew word reads right to
left on the page but is stored first letter first). The structurer
(:mod:`app.reading.structure`) reads nothing else, so it can be tested with
synthetic boxes and never needs a real page.

Pure: no I/O, never raises on any input.
"""

import re
from dataclasses import dataclass
from typing import Final, Literal

Script = Literal["he", "la", "none"]
"""The script a text is written in: Hebrew, Latin, or neither (digits,
symbols)."""


@dataclass(frozen=True, slots=True)
class Word:
    """One word on a page.

    ``x0 <= x1`` and ``y0 <= y1``, in the page's units (PDF points or image
    pixels), ``y`` growing downwards. ``size`` is the word's height in the
    same units: for a PDF, the font's loose box (ascent to descent), for
    OCR the word's own box. ``bold`` is ``None`` when the reader cannot tell
    (OCR). ``line`` is the reader's own line the word sits on, when it has
    one (Tesseract's block, paragraph and line, which follow a tilted
    photograph's slant); two words on different lines are never one
    segment. ``confidence`` is how sure an OCR reader was of the word
    (Tesseract's 0-100), ``None`` for a text layer's word or a word the
    structurer rebuilt; only the readability check reads it
    (:mod:`app.reading.readable`, #565).
    """

    text: str
    x0: float
    y0: float
    x1: float
    y1: float
    size: float
    bold: bool | None = None
    line: int | None = None
    confidence: float | None = None

    @property
    def height(self) -> float:
        """The box's height, at least a hair so ratios never divide by 0."""
        return max(self.y1 - self.y0, 1e-3)

    @property
    def center_y(self) -> float:
        """The box's vertical centre."""
        return (self.y0 + self.y1) / 2


@dataclass(frozen=True, slots=True)
class PageWords:
    """The words one reader found on one page of a scan.

    ``page`` is the 1-based number of the scan page (the request's
    ``pages`` item) the words came from, which every dish read from them
    keeps (``Dish.page``, D22): a PDF of several pages is one scan page.
    ``styled`` says whether ``size`` and ``bold`` come from the page's own
    fonts (a PDF text layer) or are guessed from pixels (OCR). ``scale`` is
    how many of the words' units make one pixel of the picture that was
    sent: the factor a small photograph was scaled up by before Tesseract
    read it, 1.0 otherwise (#565: a letter's height is judged in the
    photograph's own pixels). ``turned`` is how many quarters, against the
    clock, the picture was turned to be read (#931,
    :mod:`app.reading.turned`).
    """

    page: int
    width: float
    height: float
    words: tuple[Word, ...]
    styled: bool
    scale: float = 1.0
    turned: int = 0


_HEBREW_LETTER: Final = re.compile("[א-ת]")
_LATIN_LETTER: Final = re.compile("[A-Za-zÀ-ɏ]")
_BIDI_MARKS: Final = re.compile("[‎‏‪-‮⁦-⁩؜]")


def script_of(text: str) -> Script:
    """The script most of ``text``'s letters are in: ``he`` when Hebrew
    letters are at least as many as Latin ones, ``la`` when Latin ones
    outnumber them, ``none`` when it has neither."""
    hebrew = len(_HEBREW_LETTER.findall(text))
    latin = len(_LATIN_LETTER.findall(text))
    if hebrew == 0 and latin == 0:
        return "none"
    return "he" if hebrew >= latin else "la"


def letter_counts(text: str) -> tuple[int, int]:
    """How many Hebrew and how many Latin letters ``text`` holds."""
    return len(_HEBREW_LETTER.findall(text)), len(_LATIN_LETTER.findall(text))


def other_letter_count(text: str) -> int:
    """How many letters of ``text`` are neither Hebrew nor Latin: Cyrillic,
    Arabic, Greek (#632, R5 T5)."""
    return sum(
        1
        for char in text
        if char.isalpha()
        and _HEBREW_LETTER.match(char) is None
        and _LATIN_LETTER.match(char) is None
    )


def has_hebrew(text: str) -> bool:
    """Whether ``text`` holds a Hebrew letter."""
    return _HEBREW_LETTER.search(text) is not None


def without_bidi_marks(text: str) -> str:
    """``text`` without directional marks and embeddings (U+200E, U+200F,
    U+202A-U+202E, U+2066-U+2069, U+061C): Tesseract starts many Hebrew
    words with U+200F."""
    return _BIDI_MARKS.sub("", text)


# --- prices -------------------------------------------------------------------

CURRENCY: Final = r"(?:₪|NIS|ILS|ש(?:׳׳|''|[\"״׳'’])?ח|שקלים|שקל|shekels?)"
"""A currency sign or word a menu prints beside a price (``ש׳׳ח`` with
two gereshes too, a PDF's spelling of ``ש״ח``; #633)."""

_NUMBER: Final = r"[0-9]{1,4}(?:[.,][0-9]{1,2})?"
_ONE_PRICE: Final = rf"(?:{CURRENCY}\.?)?{_NUMBER}(?:[.,]-)?(?:{CURRENCY}\.?)?"

_PRICE_TOKEN: Final = re.compile(
    rf"^[(\[]?{_ONE_PRICE}(?:/{_ONE_PRICE})*[)\]]?[.:,;]?$", re.IGNORECASE
)
_CURRENCY_TOKEN: Final = re.compile(rf"^[(\[]?{CURRENCY}[.:]?[)\]]?$", re.IGNORECASE)
_SEPARATOR_TOKEN: Final = re.compile(r"^(?:[/|\\•·∙.…_\-–—=~*]+)$")
_UNIT_AFTER_NUMBER: Final = re.compile(
    r"^(?:g|gr|grams?|kg|ml|cl|l|oz|pcs?|pieces?|cm|ג|גר|גרם|גרם'|ק\"ג|ק״ג|"
    r"מ\"ל|מ״ל|יח'?|יחידות|ליטר|ס\"מ|ס״מ)[.,)]?$",
    re.IGNORECASE,
)
_LEADER: Final = re.compile(r"^[.…_·∙\-–—=~]{2,}$")


def is_price_token(text: str) -> bool:
    """Whether ``text`` (one word) is a price: ``65``, ``65₪``, ``₪65``,
    ``29/48``, ``(45)``, ``18.50``. A number of one digit is a price only
    with a currency sign: a lone ``4`` is more often a count."""
    token = text.strip()
    if not _PRICE_TOKEN.match(token):
        return False
    if token.count("(") != token.count(")") or token.count("[") != token.count("]"):
        return False
    digits = sum(1 for char in token if char.isdigit())
    has_currency = re.search(CURRENCY, token, re.IGNORECASE) is not None
    return digits >= 2 or has_currency


def is_currency_token(text: str) -> bool:
    """Whether ``text`` (one word) is only a currency sign or word."""
    return _CURRENCY_TOKEN.match(text.strip()) is not None


def is_separator_token(text: str) -> bool:
    """Whether ``text`` (one word) is only punctuation that separates parts
    of a line: ``/``, ``//``, ``|``, a dash, dots, a bullet."""
    return _SEPARATOR_TOKEN.match(text.strip()) is not None


def is_leader(text: str) -> bool:
    """Whether ``text`` (one word) is a dot or dash leader: ``.....``."""
    return _LEADER.match(text.strip()) is not None


def is_unit_token(text: str) -> bool:
    """Whether ``text`` (one word) is a unit that makes the number before
    it a weight or a count, not a price: ``גרם``, ``g``, ``ml``."""
    return _UNIT_AFTER_NUMBER.match(text.strip()) is not None


def is_price_only(tokens: list[str]) -> bool:
    """Whether ``tokens`` (the words of one run, any order) are a price and
    nothing else: at least one price token, and otherwise only currency
    words and separators."""
    has_price = False
    for token in tokens:
        if is_price_token(token):
            has_price = True
        elif not (is_currency_token(token) or is_separator_token(token)):
            return False
    return has_price
