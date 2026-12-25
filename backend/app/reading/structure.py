"""The structurer: positioned words to a scanned ``Menu`` (#506, D33).

#505 measured that a menu's letters are the easy part: a PDF's text layer is
near perfect and Tesseract is usable, but the paste parser, fed their plain
text, loses the structure. A price prints on its own line or in its own
column, a description wraps over two or three lines, two columns or two
languages sit side by side, and every fragment then becomes a "dish". This
module reads the layout instead of the text, in seven steps per page:

1. **Words to segments.** Words on one row (vertical overlap) and close to
   each other (a gap under :data:`SEGMENT_GAP` heights) are one segment, in
   reading order: right to left when it holds Hebrew, with Latin words and
   numbers kept left to right inside it (word-level bidi).
2. **Prices.** A segment that is only a price is joined to the text it
   prices: on its row or within :data:`PRICE_REACH_Y` heights of it, on the
   side a price is printed for that script (left of Hebrew, right of
   Latin). A price inside a segment (``name /// 57 NIS``,
   ``פוקלה // ₪68 // Focalla``) is cut out. A price with no text near it is
   kept as a *lone price*: it closes the dish above it. On a photograph,
   where prices stand in a column, a price joins the name level with it
   however far that is, and a scrap in the column (``4`` for ``84``) marks
   its name as priced and is then dropped (D106).
3. **Two languages.** On a page that holds Hebrew, Hebrew is the menu's
   language. A Latin segment level with a Hebrew one (``SALMON 51 סלמון``)
   is that segment's translation and is dropped, as is the Latin half of a
   segment split by ``/``, ``//`` or ``|``.
4. **Columns.** Recursive cuts: a vertical gutter at least :data:`GUTTER`
   heights wide splits the page into columns, read right to left on a
   Hebrew page; with none, the page is cut into bands at empty rows and the
   bands that share a gutter are put back together, so a heading across
   the page does not hide the columns under it. A gutter with prices on one
   side only is a table (name | description | price), not two columns, and
   is not cut.
5. **Rows.** In each block, segments level with each other are one line.
6. **Lines to dishes.** Lines split into paragraphs at gaps wider than the
   block's usual line gap. In a paragraph with two or more prices each
   priced line starts a dish; otherwise a bold or larger line after a plain
   one does (a PDF's fonts), and the first line is the name. On a photograph
   an unpriced line set like the priced names, larger or further from the
   line above, is a name whose price was lost, and one set like their
   descriptions is a description (:mod:`app.reading.rhythm`, D106). The
   other lines are the description, joined. A heading is a short unpriced line
   that ends with ``:``, is a section's name or the menu's title
   (:func:`app.keto.text_menu.is_section_name`: ``מנות ראשונות``,
   ``תפריט פסח``; #612), is clearly larger than the dish names, or stands
   alone on a page whose dishes have prices.
7. **Not dishes.** Phone numbers, addresses, web addresses, opening hours,
   VAT and allergen notes, page numbers, lines with no word, and a priced
   page's unpriced sentences are dropped; a sentence right under a heading
   is that section's description and goes to its first dish.

Each dish keeps the scan page it was read from (``Dish.page``, D22). The menu
is addressed ``scan/<fingerprint hex>`` (D18, D23), its dishes are
``v1..vN`` and its categories ``scanned``, ``scanned-1``... (the shared
vocabulary's scanned names).

Pure: no I/O, no clock, and :func:`read_dishes` never raises on any input.
"""

import math
import re
import statistics
from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field
from datetime import datetime
from operator import attrgetter
from typing import Final

from app.keto.fingerprint import scan_ref
from app.keto.models import Dish, Menu, MenuCategory, VenueRef
from app.keto.text_menu import (
    dart_iso8601,
    heads_its_dishes,
    is_section_name,
    unwrap_heading,
)
from app.keto.vocabulary import vocabulary
from app.reading.rhythm import MIN_SAMPLES, Core, Rhythm, core_of, rhythm_of
from app.reading.words import (
    PageWords,
    Script,
    Word,
    has_hebrew,
    is_currency_token,
    is_leader,
    is_price_only,
    is_price_token,
    is_separator_token,
    is_unit_token,
    letter_counts,
    script_of,
    without_bidi_marks,
)

# --- tunables, in heights of the text unless said otherwise -------------------

SEGMENT_GAP: Final = 0.9
"""Words on one row join while the gap between them is under this many
heights; a wider gap is a new segment (a column, a price apart)."""

ROW_OVERLAP: Final = 0.5
"""Two boxes are on one row when they overlap vertically by this share of the
smaller one."""

GUTTER: Final = 1.2
"""A column gutter is at least this many median heights wide."""

BAND_GAP: Final = 0.45
"""An empty row band at least this many median heights tall separates two
bands of the page."""

PRICE_REACH_X: Final = 0.75
"""A price joins text at most this share of the page width away from it (a
table's price column can sit across the page from a short name)."""

PRICE_COLUMN_MIN: Final = 3
"""This many prices one above the other are a price column (D106)."""

PRICE_COLUMN_SLACK: Final = 0.75
"""Prices are one above the other when their left or right edges are at most
this many heights apart."""

PRICE_COLUMN_CLEAR: Final = 4.0
"""A price of a column joins the text level with it however far that is,
when no other text stands between them this many heights up or down: a
second column of dishes would."""

DAMAGED_PRICE_CHARS: Final = 4
"""What is left of a price has at most this many characters."""

PRICE_REACH_Y: Final = 0.8
"""A price joins text whose centre is at most this many heights above or
below its own."""

PAIR_REACH_X: Final = 0.4
"""A translation pairs with text at most this share of the page width away."""

PARAGRAPH_EXTRA: Final = 0.35
"""A paragraph break is a line gap wider than the block's usual gap plus this
many heights. The usual gap may be negative: a PDF's loose boxes overlap."""

HEADING_MAX_WORDS: Final = 6
"""A heading has at most this many words."""

HEADING_SIZE_STYLED: Final = 1.08
"""On a PDF page, a heading is at least this much larger than the dish
names."""

HEADING_SIZE_OCR: Final = 1.3
"""On a photographed page, a heading is at least this much taller than the
dish names."""

HEADING_SHARE: Final = 0.35
"""When more than this share of a page's lines are larger than its usual
line, they are the dish names, not headings."""

NAME_SIZE: Final = 1.1
"""On a PDF page, a line this much larger than the block's plain text reads as
a name."""

MIN_SKEW: Final = 0.005
"""A photograph whose lines slope less than this (about 0.3 degrees) is
read as it is."""

FEW_SLOPES: Final = 6
"""Under this many lines of three words or more, a page of short names, the
price column shows the tilt better than they do."""

PRICE_SLOPE_MIN: Final = 5
"""A page's tilt is read off its price column from this many prices."""

MAX_SLOPE_PRICES: Final = 300
"""... and from at most this many: every pair of them is looked at."""

MAX_SKEW: Final = 0.2
"""A slope steeper than this (about 11 degrees) is not a tilt to level."""

FULL_LINE: Final = 0.8
"""A line at least this share of its block's widest line is full: the line
after it may be its text wrapping."""

NAME_WORDS: Final = 5
"""On a photographed page, an unpriced line of at most this many words, with
no comma, reads as a dish name."""

SENTENCE_WORDS: Final = 7
"""An unpriced line of more words than this, on a priced page, is a sentence,
not a dish name."""

BRACKET_GAP: Final = 0.12
"""A PDF's bracket drawn apart from its word is joined to it when the gap
between them is under this many heights (R5 T20): a browser's PDF leaves
about 0.06 there, while a space the menu printed is 0.2 or more."""

_SPLIT_SEPARATORS: Final = frozenset({"/", "//", "///", "|", "||", "\\"})
"""The separators a line's parts are split at: two languages, or a price."""

_EDGE_PUNCTUATION: Final = re.compile(
    r"^[\s•·∙*\-–—:|/\\.,;_~=]+|[\s•·∙*\-–—:|/\\,;_~=]+$"
)
_SPACES: Final = re.compile(r"\s+")
_LEADING_SEPARATORS: Final = re.compile(r"^([/|\\]+)(.+)$")
_TRAILING_SEPARATORS: Final = re.compile(r"^(.+?)([/|\\]+)$")

_STATEMENT: Final = re.compile(
    r"עשוי(?:ה|ות|ים)?\s+להכיל|העשויים\s+להכיל|להמחשה\s+בלבד"
    r"|may contain|for illustration",
    re.IGNORECASE,
)
"""A menu's allergy or legal statement (``המנות בתפריט עשויות להכיל
חלב...``, ``התמונות להמחשה בלבד``): a dish whose name says so is a note and
is dropped with its wrapped lines (#633)."""

_JUNK_PATTERNS: Final = tuple(
    re.compile(source, re.IGNORECASE)
    for source in (
        # phone numbers: a run of 7 digits or more, with or without dashes
        r"(?:\d[\s\-.]?){7,}",
        r"(?:^|\s)(?:tel|phone|fax|טל|טלפון|פקס|הזמנות)[\s.:]",
        # web and mail addresses, social handles
        r"www\.|https?:|\.co\.il|\.com\b|\.net\b|@|facebook|instagram|tiktok",
        # opening hours
        r"\d{1,2}[:.]\d{2}\s*[-–—]\s*\d{1,2}[:.]\d{2}",
        r"שעות\s+(?:פתיחה|הפעילות)|opening hours|open daily|פתוח\s+(?:בימים|מ)",
        # VAT, service, allergens, prices notes
        r"מע[\"״׳']?מ|\bvat\b|service charge|דמי שירות|prices? (?:include|are)",
        r"המחירים|מחירים\s+(?:כוללים|נקובים)|אלרגנ|allergen|כשרות|kosher",
        # page furniture
        r"^(?:עמוד|page)\s*\d+$",
        r"^(?:בתיאבון|bon app[ée]tit|enjoy)!?$",
        # an icon legend: "מנה טבעונית מנה צמחונית" (#633)
        r"^(?:מנה\s+(?:טבעונית|צמחונית|פיקנטית|חריפה)\s*)+$",
    )
)

# --- the result ----------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class ReadDish:
    """One dish the structurer read: its heading (``None`` above any), its
    name and description in the menu's language, and its scan page.
    ``copied``: a model copied it off a photograph. ``unsure``: and it may be
    wrong (D107)."""

    category: str | None
    name: str
    description: str
    page: int
    unsure: bool = False
    copied: bool = False


# --- segments ------------------------------------------------------------------


@dataclass
class _Seg:
    """A run of words on one row, in reading order, and what was joined to
    it."""

    words: list[Word]
    x0: float
    y0: float
    x1: float
    y1: float
    price: str | None = None
    price_x: float | None = None
    alt: list[str] = field(default_factory=list)
    lone_price: bool = False
    damaged_price: bool = False
    """What is left of a price that was not read whole (``84`` read as
    ``4``, D106): on the segment that holds it, and on the text it was
    joined to. It says a price stands there, never which."""
    trailing_number: list[Word] = field(default_factory=list)
    """A bare number cut off the segment's end as its price, kept in case
    the next line shows it was a quantity (``250`` then ``grams ...``)."""

    @property
    def text(self) -> str:
        return " ".join(word.text for word in self.words)

    @property
    def height(self) -> float:
        return max(self.y1 - self.y0, 1e-3)

    @property
    def size(self) -> float:
        return statistics.median(word.size for word in self.words)

    @property
    def center_y(self) -> float:
        return (self.y0 + self.y1) / 2

    @property
    def script(self) -> Script:
        return script_of(self.text)

    @property
    def priced(self) -> bool:
        return self.price is not None or self.lone_price or self.damaged_price


def _box(words: Sequence[Word]) -> tuple[float, float, float, float]:
    return (
        min(word.x0 for word in words),
        min(word.y0 for word in words),
        max(word.x1 for word in words),
        max(word.y1 for word in words),
    )


def _vertical_overlap(a0: float, a1: float, b0: float, b1: float) -> float:
    return min(a1, b1) - max(a0, b0)


def _same_row(a: tuple[float, float], b: tuple[float, float]) -> bool:
    """Whether two vertical extents are one row: they overlap by
    :data:`ROW_OVERLAP` of the smaller."""
    overlap = _vertical_overlap(a[0], a[1], b[0], b[1])
    smaller = max(min(a[1] - a[0], b[1] - b[0]), 1e-3)
    return overlap >= ROW_OVERLAP * smaller


def _is_ltr_strong(word: Word) -> bool:
    """Whether ``word`` reads left to right inside a right-to-left line: a
    Latin word or a number."""
    hebrew, latin = letter_counts(word.text)
    if hebrew:
        return False
    return latin > 0 or any(char.isdigit() for char in word.text)


_MIRRORED: Final = str.maketrans("()[]{}", ")(][}{")
"""The paired brackets a right-to-left run draws mirrored (#634)."""


def _mirrored(word: Word) -> Word:
    """``word`` with its brackets turned the other way, when it has any."""
    text = word.text.translate(_MIRRORED)
    return word if text == word.text else _with_text(word, text)


def reading_order(words: Sequence[Word], rtl: bool, mirror: bool = False) -> list[Word]:
    """``words`` of one row in logical order.

    Left to right for a Latin row. For a right-to-left row the words are
    taken right to left, and each run of Latin words and numbers (with the
    punctuation between them) is put back left to right, as the Unicode
    bidi algorithm reads them inside Hebrew text.

    ``mirror`` is for a PDF's text layer, which gives each bracket as the
    shape drawn: a right-to-left run draws ``(`` as ``)``, so its words'
    brackets are turned back (``)חיטה(`` reads ``(חיטה)``, #634). A run of
    Latin words and numbers keeps its own. OCR gives brackets as read, so
    its words are never mirrored.
    """
    visual = sorted(words, key=lambda word: (word.x0, word.x1))
    if not rtl:
        return visual
    flipped = list(reversed(visual))
    ordered: list[Word] = []
    index = 0
    while index < len(flipped):
        if not _is_ltr_strong(flipped[index]):
            ordered.append(_mirrored(flipped[index]) if mirror else flipped[index])
            index += 1
            continue
        end = index
        last_strong = index
        while end + 1 < len(flipped):
            following = flipped[end + 1]
            if _is_ltr_strong(following):
                end += 1
                last_strong = end
            elif not has_hebrew(following.text):
                end += 1
            else:
                break
        ordered.extend(reversed(flipped[index : last_strong + 1]))
        index = last_strong + 1
    return ordered


_OPENING: Final = "([{"
_CLOSING: Final = ")]}"
_EDGE_BRACKETS: Final = re.compile(r"^([()\[\]{}]*)(.*?)([()\[\]{}]*)$", re.DOTALL)


def bracket_errors(words: Iterable[Word]) -> int:
    """How many brackets of ``words``, read in order, are not paired: a
    closing one with nothing open, and an opening one never closed. Which
    bracket closes which is not checked: a menu does not nest them."""
    depth = errors = 0
    for word in words:
        for char in word.text:
            if char in _OPENING:
                depth += 1
            elif char in _CLOSING:
                if depth:
                    depth -= 1
                else:
                    errors += 1
    return errors + depth


def _unbalanced(text: str) -> bool:
    return text.count("(") != text.count(")") or text.count("[") != text.count("]")


def split_number_brackets(word: Word) -> list[Word]:
    """A PDF's number glued to one bracket of a pair (``2/4)``, ``(300``)
    split into the number and the bracket, each with its share of the box
    (R5 T20). Inside right-to-left text such a bracket belongs to the
    Hebrew around it, not to the number's left-to-right run, so it must be
    ordered (and mirrored) on its own. A word with a letter, with no digit
    or with its brackets paired (``(45)``) comes back whole. The word's
    text is in drawn order, left to right (:func:`app.reading.pdf`)."""
    text = word.text
    hebrew, latin = letter_counts(text)
    if hebrew or latin or not any(char.isdigit() for char in text):
        return [word]
    if not _unbalanced(text):
        return [word]
    match = _EDGE_BRACKETS.match(text)
    if match is None:  # pragma: no cover - the pattern matches any text
        return [word]
    lead, core, trail = match.groups()
    if not core or not (lead or trail):
        return [word]
    share = (word.x1 - word.x0) / len(text)
    pieces: list[Word] = []
    x = word.x0
    for piece in (lead, core, trail):
        if piece:
            right = x + share * len(piece)
            pieces.append(
                Word(piece, x, word.y0, right, word.y1, word.size, word.bold, word.line)
            )
            x = right
    return pieces


def glue_brackets(words: Sequence[Word]) -> list[Word]:
    """``words`` (in reading order) with each lone bracket joined to the
    word it encloses: an opening one to the word after it when a closing
    one follows, a closing one to the word before it when an opening one
    came before (R5 T20). A PDF that draws a bracket apart from its word (a
    browser's print to PDF) otherwise reads ``( עם פטה)``. A bracket that
    pairs with nothing is left apart: it may be a reversed one, and must
    not swallow a price (``(spicy ( 28``)."""
    texts = [word.text for word in words]
    glued: list[Word] = []
    for index, word in enumerate(words):
        if glued and _touching(glued[-1], word):
            opens = _is_lone(glued[-1], _OPENING) and _closes_later(texts[index:])
            closes = _is_lone(word, _CLOSING) and _opened_before(texts[:index])
            if opens or closes:
                glued[-1] = _joined(glued[-1], word)
                continue
        glued.append(word)
    return glued


def _closes_later(texts: Sequence[str]) -> bool:
    return any(char in _CLOSING for text in texts for char in text)


def _opened_before(texts: Sequence[str]) -> bool:
    return any(char in _OPENING for text in texts for char in text)


def _is_lone(word: Word, brackets: str) -> bool:
    return len(word.text) == 1 and word.text in brackets


def _touching(a: Word, b: Word) -> bool:
    """Whether ``a`` and ``b`` are close enough to be one word with a
    bracket: under :data:`BRACKET_GAP` heights apart, and neither a
    separator (``/``), which keeps its own word."""
    if is_separator_token(a.text) or is_separator_token(b.text):
        return False
    gap = max(b.x0 - a.x1, a.x0 - b.x1)
    return gap <= BRACKET_GAP * min(a.height, b.height)


def _joined(first: Word, second: Word) -> Word:
    """``first`` and ``second`` as one word, their texts run together."""
    return Word(
        first.text + second.text,
        min(first.x0, second.x0),
        min(first.y0, second.y0),
        max(first.x1, second.x1),
        max(first.y1, second.y1),
        max(first.size, second.size),
        first.bold if first.bold == second.bold else None,
        first.line,
    )


def _split_word(word: Word) -> list[Word]:
    """``word`` with separators glued to it cut off: ``///76`` is ``///``
    and ``76``, ``57/`` is ``57`` and ``/``. The pieces share the box."""
    leading = _LEADING_SEPARATORS.match(word.text)
    if leading is not None and not is_separator_token(word.text):
        return [
            _with_text(word, leading.group(1)),
            *_split_word(_with_text(word, leading.group(2))),
        ]
    trailing = _TRAILING_SEPARATORS.match(word.text)
    if (
        trailing is not None
        and not is_separator_token(word.text)
        and not is_price_token(word.text)
    ):
        return [
            _with_text(word, trailing.group(1)),
            _with_text(word, trailing.group(2)),
        ]
    return [word]


def _with_text(word: Word, text: str) -> Word:
    return Word(
        text, word.x0, word.y0, word.x1, word.y1, word.size, word.bold, word.line
    )


def _price_slope(words: Sequence[Word]) -> float | None:
    """The slope of a page whose lines are too short to show it, from its
    column of prices: a page tilted by an angle leans its columns by the same
    one. ``None`` when the page has no straight column of at least
    :data:`PRICE_SLOPE_MIN` prices (D106)."""
    prices = [word for word in words if is_price_token(word.text)][:MAX_SLOPE_PRICES]
    lean = [
        (b.x0 - a.x0) / (b.center_y - a.center_y)
        for i, a in enumerate(prices)
        for b in prices[i + 1 :]
        if abs(b.center_y - a.center_y) > 3 * a.height
    ]
    if len(prices) < PRICE_SLOPE_MIN or not lean:
        return None
    usual = statistics.median(lean)
    middle_y = statistics.median(word.center_y for word in prices)
    feet = [word.x0 - usual * (word.center_y - middle_y) for word in prices]
    foot = statistics.median(feet)
    straight = sum(
        1
        for x, word in zip(feet, prices, strict=True)
        if abs(x - foot) <= 0.5 * word.height
    )
    return -usual if straight * 4 >= 3 * len(prices) else None


def deskew(words: Sequence[Word]) -> list[Word]:
    """``words`` of a tilted photograph levelled: the slant of the reader's
    own lines (the median slope of where their words stand, over lines of three
    words or more; with under :data:`FEW_SLOPES` of them, the lean of the price
    column when there is one, :func:`_price_slope`) is rotated out, each word's
    box turned about the middle of the words with its size kept, so rows come
    level and column gutters upright. Words with no ``line``, or a slope under
    :data:`MIN_SKEW`, come back as they are."""
    by_line: dict[int, list[Word]] = {}
    for word in words:
        if word.line is not None:
            by_line.setdefault(word.line, []).append(word)
    if not by_line:
        return list(words)
    slopes: list[float] = []
    for line in by_line.values():
        if len(line) < 3:
            continue
        # The middle of a Hebrew word moves with its letters (``ל``, ``ק``),
        # which on a short line looks like a tilt; where they stand does not.
        standing = [(word, core) for word in line if (core := core_of([word]))]
        if len(standing) >= 3:
            xs = [(word.x0 + word.x1) / 2 for word, _ in standing]
            ys = [core.base for _, core in standing]
        else:
            xs = [(word.x0 + word.x1) / 2 for word in line]
            ys = [word.center_y for word in line]
        mean_x = statistics.fmean(xs)
        mean_y = statistics.fmean(ys)
        spread = sum((x - mean_x) ** 2 for x in xs)
        if spread <= 0:
            continue
        slope = sum((x - mean_x) * (y - mean_y) for x, y in zip(xs, ys, strict=True))
        slopes.append(slope / spread)
    column = _price_slope(words) if len(slopes) < FEW_SLOPES else None
    if column is not None:
        slope = column
    elif len(slopes) >= 3:
        slope = statistics.median(slopes)
    else:
        return list(words)
    if abs(slope) < MIN_SKEW or abs(slope) > MAX_SKEW:
        return list(words)
    angle = math.atan(slope)
    cos, sin = math.cos(angle), math.sin(angle)
    middle_x = statistics.fmean((word.x0 + word.x1) / 2 for word in words)
    middle_y = statistics.fmean(word.center_y for word in words)
    levelled: list[Word] = []
    for word in words:
        dx = (word.x0 + word.x1) / 2 - middle_x
        dy = word.center_y - middle_y
        x = middle_x + dx * cos + dy * sin
        y = middle_y - dx * sin + dy * cos
        half_w = (word.x1 - word.x0) / 2
        half_h = (word.y1 - word.y0) / 2
        levelled.append(
            Word(
                word.text,
                x - half_w,
                y - half_h,
                x + half_w,
                y + half_h,
                word.size,
                word.bold,
                word.line,
            )
        )
    return levelled


def _clean_words(words: Iterable[Word]) -> list[Word]:
    """Words with bidi marks removed, empty words and leaders dropped, and
    glued separators cut off."""
    cleaned: list[Word] = []
    for word in words:
        text = without_bidi_marks(word.text).strip()
        if not text or is_leader(text):
            continue
        if word.x1 < word.x0 or word.y1 < word.y0:
            continue
        cleaned.extend(_split_word(_with_text(word, text)))
    return cleaned


def segments(words: Sequence[Word], mirror: bool = False) -> list[_Seg]:
    """``words`` grouped into segments: words level with each other and at
    most :data:`SEGMENT_GAP` heights apart, each segment in reading order.

    ``mirror`` is for a PDF's text layer (see :func:`reading_order`): its
    right-to-left brackets are turned back when the page gives them as the
    shapes drawn (:func:`_draws_mirrored`), a number's lone bracket is
    ordered on its own (:func:`split_number_brackets`) and a bracket drawn
    apart from its word is joined to it (:func:`glue_brackets`; R5 T20)."""
    items = sorted(_clean_words(words), key=lambda word: (word.y0, word.x0))
    parent = list(range(len(items)))

    def find(index: int) -> int:
        while parent[index] != index:
            parent[index] = parent[parent[index]]
            index = parent[index]
        return index

    for i, first in enumerate(items):
        for j in range(i + 1, len(items)):
            second = items[j]
            if second.y0 > first.y1:
                break
            if not _same_row((first.y0, first.y1), (second.y0, second.y1)):
                continue
            if first.line != second.line:
                continue
            gap = max(second.x0 - first.x1, first.x0 - second.x1)
            if gap <= SEGMENT_GAP * max(first.height, second.height):
                parent[find(j)] = find(i)

    groups: dict[int, list[Word]] = {}
    for index, word in enumerate(items):
        groups.setdefault(find(index), []).append(word)
    rows_read: list[tuple[list[Word], bool]] = []
    for group in groups.values():
        rtl = script_of(" ".join(word.text for word in group)) == "he"
        if mirror and rtl:
            group = [piece for word in group for piece in split_number_brackets(word)]
        rows_read.append((group, rtl))
    drawn = mirror and _draws_mirrored(rows_read)
    result: list[_Seg] = []
    for group, rtl in rows_read:
        ordered = reading_order(group, rtl, drawn)
        if mirror:
            ordered = glue_brackets(ordered)
        x0, y0, x1, y1 = _box(ordered)
        result.append(_Seg(ordered, x0, y0, x1, y1))
    return sorted(result, key=lambda seg: (seg.y0, seg.x0))


def _draws_mirrored(rows_read: Sequence[tuple[list[Word], bool]]) -> bool:
    """Whether a PDF page's text layer gives its right-to-left brackets as
    the shapes drawn (``)חיטה(``, #634) rather than as the characters
    meant (``(2/4 יח׳)``, R5 T20): PDFs differ, but one page is made one
    way. The reading whose brackets pair up better wins; on a tie (no
    bracket at all) the shapes drawn, as before."""
    drawn = stored = 0
    for group, rtl in rows_read:
        if not rtl:
            continue
        drawn += bracket_errors(reading_order(group, rtl, mirror=True))
        stored += bracket_errors(reading_order(group, rtl, mirror=False))
    return drawn <= stored


# --- prices and languages inside a segment ---------------------------------------


def _parts(words: Sequence[Word]) -> list[list[Word]]:
    """``words`` split at the separators that divide a line's parts."""
    parts: list[list[Word]] = [[]]
    for word in words:
        if word.text in _SPLIT_SEPARATORS:
            if parts[-1]:
                parts.append([])
            continue
        parts[-1].append(word)
    return [part for part in parts if part]


def _strip_price_edges(
    words: list[Word],
) -> tuple[list[Word], str | None, list[Word]]:
    """``words`` without a price at their logical end (``... 65 ₪``,
    ``... ₪ 65``) and without currency words at either end, the price, and
    the price's word when it is a bare number (which may yet prove a
    quantity, see :func:`restore_quantities`). A count of pieces after the
    price (``OTORO CRISPY RICE 56 2p``, #633) stays with the name."""
    if (
        len(words) >= 3
        and _PIECE_COUNT.match(words[-1].text)
        and is_price_token(words[-2].text)
    ):
        rest, price, _ = _strip_price_edges(words[:-1])
        if price is not None:
            return [*rest, words[-1]], price, []
        return list(words), None, []
    end = len(words)
    taken: list[Word] = []
    while end > 0:
        token = words[end - 1].text
        if is_currency_token(token) or is_separator_token(token):
            if not taken and not any(is_price_token(w.text) for w in words[:end]):
                break
            taken.insert(0, words[end - 1])
            end -= 1
            continue
        if is_price_token(token) and not _price_is_a_quantity(words, end - 1):
            taken.insert(0, words[end - 1])
            end -= 1
            continue
        break
    prices = [word for word in taken if is_price_token(word.text)]
    rest = words[:end] if prices else list(words)
    while rest and (
        is_separator_token(rest[-1].text) or is_currency_token(rest[-1].text)
    ):
        rest = rest[:-1]
    while rest and is_currency_token(rest[0].text):
        rest = rest[1:]
    if not prices:
        return rest, None, []
    bare = len(taken) == 1 and taken[0].text.isdigit()
    return rest, " ".join(word.text for word in taken), taken if bare else []


def _price_is_a_quantity(words: Sequence[Word], index: int) -> bool:
    """Whether the number at ``index`` is a weight or count: a unit
    follows it."""
    return index + 1 < len(words) and is_unit_token(words[index + 1].text)


_PIECE_COUNT: Final = re.compile(r"^\d{1,2}(?:p|pc|pcs)\.?$", re.IGNORECASE)
"""A count of pieces printed after a price: ``2p``, ``4pc``."""

_YEAR: Final = re.compile(r"^(?:19|20)\d\d$")


def _holds_price(line: "_Line") -> bool:
    """Whether a price stands among ``line``'s words, wherever it was left
    (``OTORO CRISPY RICE 56 2p``): a price token that is no weight or count
    (no unit follows it) and no year. Such a line is never a heading
    (#633)."""
    words = line.words
    return any(
        is_price_token(word.text)
        and not _price_is_a_quantity(words, index)
        and not _YEAR.match(word.text.strip())
        for index, word in enumerate(words)
    )


def _settle_segment(seg: _Seg, primary: Script) -> _Seg | None:
    """``seg`` with its own price cut out and, on a page in ``primary``'s
    script, the other language's parts moved to ``alt``. ``None`` when
    nothing but punctuation is left. A segment that is only a price comes
    back marked as one (``lone_price``) until it is joined."""
    tokens = [word.text for word in seg.words]
    if is_price_only(tokens):
        return _Seg(
            seg.words,
            seg.x0,
            seg.y0,
            seg.x1,
            seg.y1,
            price=" ".join(tokens),
            lone_price=True,
        )
    kept: list[list[Word]] = []
    alt: list[str] = []
    price: str | None = None
    trailing: list[Word] = []
    parts = _parts(seg.words)
    scripts = [script_of(" ".join(word.text for word in part)) for part in parts]
    bilingual = "he" in scripts and "la" in scripts
    for index, (part, script) in enumerate(zip(parts, scripts, strict=True)):
        texts = [word.text for word in part]
        if is_price_only(texts):
            price = price or " ".join(texts)
            continue
        part_words, part_price, bare = _strip_price_edges(part)
        if part_price is not None and price is None:
            price = part_price
            if index == len(parts) - 1:
                trailing = bare
        if not part_words:
            continue
        if bilingual and script not in (primary, "none"):
            alt.append(" ".join(word.text for word in part_words))
            continue
        kept.append(part_words)
    if not kept:
        if alt:
            # Only the other language: keep it as the text, there is no other.
            kept = [
                [
                    word
                    for part in parts
                    for word in part
                    if not is_price_token(word.text)
                ]
            ]
            alt = []
        else:
            return None
    words: list[Word] = []
    for index, part in enumerate(kept):
        if index:
            slash = part[0]
            words.append(_with_text(slash, "/"))
        words.extend(part)
    if price is None and not any(char.isalnum() for w in words for char in w.text):
        return None
    x0, y0, x1, y1 = _box(seg.words)
    return _Seg(words, x0, y0, x1, y1, price=price, alt=alt, trailing_number=trailing)


def _has_letters(seg: _Seg) -> bool:
    return letter_counts(seg.text) != (0, 0) or seg.priced


def restore_quantities(lines: Sequence["_Line"]) -> None:
    """Put back a bare number cut off a line's end as its price when the
    next line starts with a unit (``... entrecôte, 250`` then ``grams
    ...``): it was a weight that wrapped. Changes ``lines`` in place."""
    for line, following in zip(lines, lines[1:], strict=False):
        last = line.parts[-1]
        words = following.words
        if not last.trailing_number or not words or not is_unit_token(words[0].text):
            continue
        last.words = [*last.words, *last.trailing_number]
        last.price = None
        last.trailing_number = []


# --- joining prices and translations ----------------------------------------------


def _between(seg: _Seg, a: _Seg, b: _Seg) -> bool:
    """Whether ``seg`` sits horizontally between ``a`` and ``b`` on their
    row."""
    left, right = (a, b) if a.x1 <= b.x0 else (b, a)
    return (
        seg.x0 >= left.x1 - 1e-3
        and seg.x1 <= right.x0 + 1e-3
        and _same_row((seg.y0, seg.y1), (a.y0, a.y1))
    )


def _in_column(seg: _Seg, prices: Sequence[_Seg]) -> bool:
    """Whether ``seg`` stands in a column of prices: at least
    :data:`PRICE_COLUMN_MIN` of ``prices``, itself among them when it is one,
    have its left edge or its right one."""
    slack = PRICE_COLUMN_SLACK * seg.height
    return any(
        sum(1 for price in prices if abs(edge(price) - edge(seg)) <= slack)
        >= PRICE_COLUMN_MIN
        for edge in (attrgetter("x0"), attrgetter("x1"))
    )


def _runs(texts: Sequence[_Seg]) -> list[tuple[float, float, float]]:
    """``texts`` level with each other and closer than a gutter, as one run
    each: its left and right edges and its vertical middle."""
    left = sorted(texts, key=lambda seg: seg.x0)
    runs: list[list[_Seg]] = []
    for seg in left:
        for run in runs:
            last = run[-1]
            if _same_row(
                (last.y0, last.y1), (seg.y0, seg.y1)
            ) and seg.x0 - last.x1 <= GUTTER * max(last.height, seg.height):
                run.append(seg)
                break
        else:
            runs.append([seg])
    return [(run[0].x0, max(seg.x1 for seg in run), run[0].center_y) for run in runs]


def _clear_between(
    text: _Seg, price: _Seg, runs: Sequence[tuple[float, float, float]]
) -> bool:
    """Whether no second column stands between ``price`` and ``text`` in the
    rows around them (:data:`PRICE_COLUMN_CLEAR`): at most one row with text
    wholly between them, which a line read in pieces also leaves."""
    left, right = (price.x1, text.x0) if price.x1 <= text.x0 else (text.x1, price.x0)
    reach = PRICE_COLUMN_CLEAR * text.height
    between = sum(
        1
        for x0, x1, middle in runs
        if x0 >= left and x1 <= right and abs(middle - price.center_y) <= reach
    )
    return between <= 1


def _is_damaged_price(seg: _Seg, primary: Script) -> bool:
    """Whether ``seg`` could be what Tesseract left of a price: one short
    word with no Hebrew letter (``4``, ``ay``) on a Hebrew page, or with no
    letter at all on another."""
    if len(seg.words) != 1 or not any(char.isalnum() for char in seg.text):
        return False
    return len(seg.text) <= DAMAGED_PRICE_CHARS and (
        seg.script == "none" or (primary == "he" and seg.script == "la")
    )


def join_prices(
    segs: list[_Seg], width: float, primary: Script, styled: bool = False
) -> list[_Seg]:
    """Each lone price joined to the text it prices (see the module
    docstring, step 2); a price nothing claims stays a lone price. On a
    photographed page (not ``styled``) a short scrap that stands in a column
    of prices is a price that was not read whole: the text level with it is
    marked as priced and the scrap is dropped (D106)."""
    columns = [] if styled else [seg for seg in segs if seg.lone_price]
    scraps = [
        seg
        for seg in segs
        if not seg.priced
        and _is_damaged_price(seg, primary)
        and _in_column(seg, columns)
    ]
    for scrap in scraps:
        scrap.lone_price = scrap.damaged_price = True
    segs = [seg for seg in segs if seg.lone_price or _has_letters(seg)]
    texts = [seg for seg in segs if not seg.lone_price]
    prices = [seg for seg in segs if seg.lone_price]
    runs = _runs(texts) if columns else []
    left_over: list[_Seg] = []
    for price in sorted(prices, key=lambda seg: (seg.y0, seg.x0)):
        best: tuple[tuple[float, ...], _Seg] | None = None
        for text in texts:
            if text.priced:
                continue
            reach_y = PRICE_REACH_Y * max(text.height, price.height)
            if abs(text.center_y - price.center_y) > reach_y:
                continue
            gap = max(text.x0 - price.x1, price.x0 - text.x1)
            level = _same_row((text.y0, text.y1), (price.y0, price.y1))
            if gap > PRICE_REACH_X * width and not (
                level
                and _in_column(price, columns)
                and _clear_between(text, price, runs)
            ):
                continue
            if any(
                other is not text and _between(other, text, price) for other in texts
            ):
                continue
            rtl = text.script == "he"
            tolerance = 0.5 * text.height
            preferred = (
                text.x0 >= price.x1 - tolerance
                if rtl
                else text.x1 <= price.x0 + tolerance
            )
            key = (
                0.0 if preferred else 1.0,
                0.0 if level else 1.0,
                0.0 if text.script in (primary, "none") else 1.0,
                round(abs(text.center_y - price.center_y) / max(text.height, 1e-3), 1),
                max(gap, 0.0),
            )
            if best is None or key < best[0]:
                best = (key, text)
        if best is None:
            if not price.damaged_price:
                left_over.append(price)
            continue
        if price.damaged_price:
            best[1].damaged_price = True
            continue
        best[1].price = price.price
        best[1].price_x = (price.x0 + price.x1) / 2
    return sorted(texts + left_over, key=lambda seg: (seg.y0, seg.x0))


def pair_translations(segs: list[_Seg], width: float, primary: Script) -> list[_Seg]:
    """Each segment in the other language, level with a segment in the
    menu's language, dropped as its translation (step 3)."""
    if primary != "he":
        return segs
    kept = list(segs)
    for seg in segs:
        if seg.lone_price or seg.script != "la":
            continue
        best: tuple[tuple[float, ...], _Seg] | None = None
        for other in kept:
            if other is seg or other.lone_price or other.script != "he":
                continue
            if not _same_row((seg.y0, seg.y1), (other.y0, other.y1)):
                continue
            gap = max(other.x0 - seg.x1, seg.x0 - other.x1)
            if gap > PAIR_REACH_X * width:
                continue
            if any(
                third is not seg
                and third is not other
                and not third.lone_price
                and _between(third, seg, other)
                for third in kept
            ):
                continue
            price_between = other.price_x is not None and (
                min(seg.x1, other.x1) - 1 <= other.price_x <= max(seg.x0, other.x0) + 1
            )
            key = (0.0 if price_between else 1.0, max(gap, 0.0))
            if best is None or key < best[0]:
                best = (key, other)
        if best is not None:
            best[1].alt.append(seg.text)
            if best[1].price is None and seg.price is not None:
                best[1].price = seg.price
            kept.remove(seg)
    return kept


# --- layout: columns and bands ---------------------------------------------------


def _median_height(segs: Sequence[_Seg]) -> float:
    heights = [seg.height for seg in segs if not seg.lone_price] or [
        seg.height for seg in segs
    ]
    return statistics.median(heights) if heights else 1.0


def _gutters(segs: Sequence[_Seg], unit: float) -> list[tuple[float, float]]:
    """The empty vertical strips at least :data:`GUTTER` ``unit`` wide that
    have text on both sides."""
    spans = sorted((seg.x0, seg.x1) for seg in segs)
    merged: list[list[float]] = []
    for x0, x1 in spans:
        if merged and x0 <= merged[-1][1]:
            merged[-1][1] = max(merged[-1][1], x1)
        else:
            merged.append([x0, x1])
    return [
        (merged[i][1], merged[i + 1][0])
        for i in range(len(merged) - 1)
        if merged[i + 1][0] - merged[i][1] >= GUTTER * unit
    ]


TABLE_NAME_WORDS: Final = 4
"""A table's name column has rows of at most this many words (four rows in
five, at least): it holds no description."""


def _is_table(names: Sequence[_Seg], rest: Sequence[_Seg]) -> bool:
    """Whether ``names`` and ``rest``, either side of a gutter, are a
    table's name column and the rest of its rows: no price among
    ``names``, a price among ``rest``, ``names`` narrower and its rows
    short."""
    if not names or not rest:
        return False
    if any(seg.priced for seg in names) or not any(seg.priced for seg in rest):
        return False
    names_width = max(seg.x1 for seg in names) - min(seg.x0 for seg in names)
    rest_width = max(seg.x1 for seg in rest) - min(seg.x0 for seg in rest)
    if names_width >= rest_width:
        return False
    rows_of: list[list[_Seg]] = []
    for seg in sorted(names, key=lambda seg: seg.center_y):
        if rows_of and _same_row(
            (min(s.y0 for s in rows_of[-1]), max(s.y1 for s in rows_of[-1])),
            (seg.y0, seg.y1),
        ):
            rows_of[-1].append(seg)
        else:
            rows_of.append([seg])
    counts = sorted(sum(_word_count(seg.text) for seg in row) for row in rows_of)
    return counts[int(0.8 * (len(counts) - 1))] <= TABLE_NAME_WORDS


def _columns(segs: Sequence[_Seg], unit: float, rtl: bool) -> list[list[_Seg]] | None:
    """``segs`` cut at every gutter that separates two columns of dishes, in
    reading order; ``None`` when no gutter does. A gutter with prices on one
    side only, and short names on the other, narrower side, is a table's
    (names | descriptions and prices), not cut."""
    cuts: list[float] = []
    for left_edge, right_edge in _gutters(segs, unit):
        left = [seg for seg in segs if seg.x1 <= left_edge]
        right = [seg for seg in segs if seg.x0 >= right_edge]
        if _is_table(left, right) or _is_table(right, left):
            continue
        cuts.append((left_edge + right_edge) / 2)
    if not cuts:
        return None
    columns: list[list[_Seg]] = [[] for _ in range(len(cuts) + 1)]
    for seg in segs:
        center = (seg.x0 + seg.x1) / 2
        columns[sum(1 for cut in cuts if center > cut)].append(seg)
    ordered = [column for column in columns if column]
    return list(reversed(ordered)) if rtl else ordered


def _bands(segs: Sequence[_Seg], unit: float) -> list[list[_Seg]]:
    """``segs`` cut at every empty row band at least :data:`BAND_GAP`
    ``unit`` tall, top to bottom."""
    ordered = sorted(segs, key=lambda seg: seg.y0)
    bands: list[list[_Seg]] = []
    bottom = float("-inf")
    for seg in ordered:
        if not bands or seg.y0 - bottom >= BAND_GAP * unit:
            bands.append([seg])
        else:
            bands[-1].append(seg)
        bottom = max(bottom, seg.y1)
    return bands


def layout(
    segs: Sequence[_Seg], rtl: bool, unit: float | None = None
) -> list[list[_Seg]]:
    """``segs`` as blocks in reading order (step 4): each block one column
    of one band, read top to bottom."""
    if len(segs) <= 1:
        return [list(segs)] if segs else []
    unit = unit or _median_height(segs)
    columns = _columns(segs, unit, rtl)
    if columns is not None:
        return [block for column in columns for block in layout(column, rtl, unit)]
    bands = _bands(segs, unit)
    if len(bands) <= 1:
        return [list(segs)]
    groups: list[list[_Seg]] = []
    group_has_columns = False
    for band in bands:
        band_has_columns = _columns(band, unit, rtl) is not None
        if groups:
            union = groups[-1] + band
            if group_has_columns and _columns(union, unit, rtl) is not None:
                groups[-1] = union
                continue
            if not group_has_columns and not band_has_columns:
                groups[-1] = union
                continue
        groups.append(list(band))
        group_has_columns = band_has_columns
    if len(groups) == 1:
        return [list(segs)]
    return [block for group in groups for block in layout(group, rtl, unit)]


# --- lines -----------------------------------------------------------------------


@dataclass
class _Line:
    """One row of one block: its segments in reading order."""

    parts: list[_Seg]

    @property
    def words(self) -> list[Word]:
        return [word for part in self.parts for word in part.words]

    @property
    def text(self) -> str:
        return " ".join(part.text for part in self.parts if not part.lone_price)

    @property
    def priced(self) -> bool:
        return any(part.priced for part in self.parts)

    @property
    def lone_price(self) -> bool:
        return all(part.lone_price for part in self.parts)

    @property
    def core(self) -> Core | None:
        """Where the line's letters stand and how tall they are."""
        return core_of(self.words)

    @property
    def left(self) -> float:
        return min(part.x0 for part in self.parts)

    @property
    def right(self) -> float:
        return max(part.x1 for part in self.parts)

    @property
    def top(self) -> float:
        return min(part.y0 for part in self.parts)

    @property
    def bottom(self) -> float:
        return max(part.y1 for part in self.parts)

    @property
    def height(self) -> float:
        return statistics.median(part.height for part in self.parts)

    @property
    def size(self) -> float:
        sizes = [word.size for part in self.parts for word in part.words]
        return statistics.median(sizes) if sizes else 1.0

    @property
    def bold_share(self) -> float:
        """The share of the line's letters set in a bold font (0 when the
        reader cannot tell)."""
        total = bold = 0
        for word in self.words:
            letters = sum(1 for char in word.text if char.isalpha())
            total += letters
            if word.bold:
                bold += letters
        return bold / total if total else 0.0

    @property
    def alt(self) -> list[str]:
        return [text for part in self.parts for text in part.alt]

    @property
    def script(self) -> Script:
        return script_of(self.text)


def rows(block: Sequence[_Seg], rtl: bool) -> list[_Line]:
    """``block``'s segments as lines, top to bottom (step 5)."""
    lines: list[list[_Seg]] = []
    for seg in sorted(block, key=lambda seg: (seg.center_y, seg.x0)):
        if lines:
            last = lines[-1]
            top = min(part.y0 for part in last)
            bottom = max(part.y1 for part in last)
            if _same_row((top, bottom), (seg.y0, seg.y1)):
                last.append(seg)
                continue
        lines.append([seg])
    result: list[_Line] = []
    for line in lines:
        ordered = sorted(line, key=lambda seg: -seg.x1 if rtl else seg.x0)
        result.append(_Line(ordered))
    return result


# --- what is not a dish ----------------------------------------------------------


def is_junk(text: str) -> bool:
    """Whether a line's text is no dish and no heading: a phone number, a web
    address, opening hours, a VAT or allergen note, a page number, or no word
    of two letters."""
    stripped = text.strip()
    if not stripped:
        return True
    # A heading between marks (``*** שתייה ***``, #621) is judged by its
    # name: the marks would outnumber the letters.
    stripped = unwrap_heading(_SPACES.sub(" ", stripped)) or stripped
    if all(
        is_currency_token(token) or is_separator_token(token)
        for token in stripped.split()
    ):
        return True
    if not any(
        sum(1 for char in token if char.isalpha()) >= 2 for token in stripped.split()
    ):
        return True
    visible = [char for char in stripped if not char.isspace()]
    letters = sum(1 for char in visible if char.isalpha())
    if visible and letters / len(visible) < 0.5:
        return True
    return any(pattern.search(stripped) for pattern in _JUNK_PATTERNS)


def clean_name(text: str) -> str:
    """A dish or heading name without edge punctuation (bullets, stars,
    leaders, a trailing colon) and with single spaces."""
    collapsed = _SPACES.sub(" ", text).strip()
    return _EDGE_PUNCTUATION.sub("", collapsed).strip()


def _word_count(text: str) -> int:
    return sum(1 for token in text.split() if any(char.isalpha() for char in token))


_HEADING_NOISE: Final = re.compile(r"[*=_~#|\\<>^{}\[\]@]|[.,;:!?…][ ]?[.,;:!?…]")
"""What a section's name never holds: a mark of decoration inside it, or
two punctuation marks in a row."""

_HEADING_TRAILING: Final = ".…!"

BILINGUAL_LATIN_LETTERS: Final = 4
"""A Latin word beside Hebrew ones in a heading on a Hebrew page is the
heading's translation (``פיצות PIZZA``) at this many letters or more;
shorter, it is what the reader made of a mark or a picture (``oO``)."""

LATIN_HEADING_LETTERS: Final = 5
"""A lone Latin word on a Hebrew page is a heading the menu printed
(``RAMEN``, ``CHIRASHI``) when it is in capitals and has this many letters
or more; lower-case or shorter (``ranch``, ``oe``, ``LATE``), it is what the
reader made of something else."""

REAL_WORD_LETTERS: Final = 3
"""A heading holds a word of at least this many letters, unless it is a
section's own name. Of the 1,511 distinct headings of the #602 pastes, five
do not."""


def is_wrapped_heading(text: str) -> bool:
    """Whether ``text`` is a name between two runs of one mark (``== דגים
    ==``, ``--- תוספות ---``, ``*** שתייה ***``), by the paste parser's own
    rule (#621)."""
    return unwrap_heading(_SPACES.sub(" ", text).strip()) is not None


def heading_name(text: str, primary: Script) -> str | None:
    """The section name the heading line ``text`` carries, or ``None`` when
    it names no section (#621, #622).

    A name between two runs of one mark is read without them. A section's
    own name (:func:`~app.keto.text_menu.is_section_name`) is always one.
    Any other line is no heading when it holds a mark of decoration or two
    punctuation marks in a row (``דוו.. יהסצא.``), unless what stands before
    the mark is a section's name (``תוספות *** לאחר הזמנת עיקרית`` heads
    ``תוספות``); when a word of it mixes Hebrew and Latin letters; when no
    word of it has :data:`REAL_WORD_LETTERS` letters (``זו ו``, ``וו``);
    and, on a Hebrew page, when it is a lone Latin word
    (``ranch``) that is not in capitals with
    :data:`LATIN_HEADING_LETTERS` letters or more (``RAMEN``). A Latin word
    shorter than :data:`BILINGUAL_LATIN_LETTERS` letters beside Hebrew ones
    is left out when the Hebrew words are a section's name (``שתיה ann``
    heads ``שתיה``), and the line is no heading when they are not.
    """
    collapsed = _SPACES.sub(" ", text).strip()
    name = clean_name(unwrap_heading(collapsed) or collapsed)
    if not name:
        return None
    if is_section_name(name):
        return name
    name = name.rstrip(_HEADING_TRAILING).rstrip()
    noise = _HEADING_NOISE.search(name)
    if noise is not None:
        head = clean_name(name[: noise.start()])
        return head if head and is_section_name(head) else None
    words = [token for token in name.split() if any(c.isalpha() for c in token)]
    if not words:
        return None
    counts = [letter_counts(word) for word in words]
    if any(hebrew and latin for hebrew, latin in counts):
        return None
    if max(sum(1 for char in word if char.isalpha()) for word in words) < (
        REAL_WORD_LETTERS
    ):
        return None
    if primary == "he":
        hebrew_words = [word for word, (he, _) in zip(words, counts, strict=True) if he]
        latin_words = [word for word, (_, la) in zip(words, counts, strict=True) if la]
        if not hebrew_words and len(latin_words) == 1:
            word = latin_words[0]
            printed = word.isupper() and letter_counts(word)[1] >= LATIN_HEADING_LETTERS
            return name if printed else None
        if hebrew_words and any(
            letter_counts(word)[1] < BILINGUAL_LATIN_LETTERS for word in latin_words
        ):
            hebrew = " ".join(hebrew_words)
            return hebrew if is_section_name(hebrew) else None
    return name


# --- lines to dishes ---------------------------------------------------------------


@dataclass
class _Draft:
    """A dish being read: its name lines, description lines in the menu's
    language and in the other one, and whether a price was seen."""

    name: list[str]
    description: list[str] = field(default_factory=list)
    other_description: list[str] = field(default_factory=list)
    priced: bool = False
    name_lines: int = 1


@dataclass
class _PageStats:
    """What a page's lines say about its style."""

    styled: bool
    primary: Script
    priced_page: bool
    name_size: float
    rhythm: Rhythm = Rhythm()
    """How a photographed page sets its names apart (D106)."""
    colon_names: bool = False
    """Whether the page prints its dish names ``Name:`` (#633): then a
    colon marks a dish's name, not a heading."""


def _name_like(line: _Line, body_size: float, styled: bool) -> bool | None:
    """Whether ``line`` is set like a dish name (bold, or larger than the
    block's plain text); ``None`` when the page has no fonts."""
    if not styled:
        return None
    return line.bold_share >= 0.6 or line.size >= NAME_SIZE * body_size


_CONTINUATIONS: Final = frozenset(
    {
        "with",
        "served",
        "and",
        "or",
        "on",
        "in",
        "&",
        "+",
        "עם",
        "מוגש",
        "מוגשת",
        "מוגשים",
        "בתוספת",
        "לצד",
        "על",
        "של",
        "או",
        "וגם",
    }
)
"""Words a description line starts with and a dish name does not."""


NAME_VOTE: Final = 0.8
"""A photographed line is set like a name, or like a description, from this
:meth:`~app.reading.rhythm.Rhythm.vote` up, or down from its opposite."""


def _set_like(
    line: _Line | None, above: _Line | None, stats: _PageStats
) -> bool | None:
    """Whether a line of a photographed page is set like the names whose
    price was read (``True``) or like their descriptions (``False``);
    ``None`` when the page does not say."""
    if line is None or stats.styled or not stats.rhythm.known:
        return None
    vote = stats.rhythm.vote(line.core, above.core if above is not None else None)
    if abs(vote) < NAME_VOTE:
        return None
    return vote > 0


def _shaped_like_name(line: _Line) -> bool:
    """Whether a line of a page without fonts reads like a dish name: at
    most :data:`NAME_WORDS` words, no comma, not starting in lower case or
    with a joining word (``with``, ``עם``)."""
    text = line.text.strip()
    words = text.split()
    if not words or _word_count(text) > NAME_WORDS or "," in text or "،" in text:
        return False
    first = words[0]
    if first[:1].islower() or first.lower() in _CONTINUATIONS:
        return False
    return True


def _names_lead(lines: Sequence[_Line], body_size: float, styled: bool) -> bool:
    """Whether ``lines`` (a PDF paragraph) set their dish names apart: at
    least two name-like lines, each right after a plain one or first, at
    least one plain line, and no more priced lines than names (one price a
    dish). A list whose every line is priced is read a dish a price."""
    if not styled:
        return False
    flags = [_name_like(line, body_size, styled) is True for line in lines]
    if all(flags):
        return False
    leaders = sum(
        1
        for index, flag in enumerate(flags)
        if flag and (index == 0 or not flags[index - 1])
    )
    priced = sum(1 for line in lines if line.priced and not line.lone_price)
    return leaders >= 2 and priced <= leaders + 1


def _paragraphs(lines: Sequence[_Line]) -> list[list[_Line]]:
    """``lines`` split at gaps wider than the block's usual line gap."""
    if not lines:
        return []
    gaps = [lines[i].top - lines[i - 1].bottom for i in range(1, len(lines))]
    usual = statistics.median(gaps) if gaps else 0.0
    unit = statistics.median(line.height for line in lines)
    paragraphs: list[list[_Line]] = [[lines[0]]]
    for gap, line in zip(gaps, lines[1:], strict=True):
        if gap > usual + PARAGRAPH_EXTRA * unit:
            paragraphs.append([line])
        else:
            paragraphs[-1].append(line)
    return paragraphs


def _with_descriptions(
    paragraphs: Sequence[list[_Line]], stats: _PageStats
) -> list[list[_Line]]:
    """``paragraphs`` of a photographed page, one that starts with a line set
    like a description right under a priced name joined to it: the gap was
    the page's bend, not a new dish (D106)."""
    joined: list[list[_Line]] = []
    for paragraph in paragraphs:
        first = paragraph[0]
        if (
            joined
            and not first.priced
            and joined[-1][-1].priced
            and _set_like(first, joined[-1][-1], stats) is False
        ):
            joined[-1].extend(paragraph)
        else:
            joined.append(list(paragraph))
    return joined


def _is_heading(
    line: _Line,
    paragraph: Sequence[_Line],
    stats: _PageStats,
    following: _Line | None = None,
    after: _Line | None = None,
) -> bool:
    """Whether ``line`` is a section heading (step 6). A short line ending
    in ``:`` is one when a dish follows it (a priced line, a name), and a
    dish named ``Name:`` when an unpriced description does. ``following`` is
    the next line of its paragraph, ``after`` the next of its block."""
    if line.priced or _holds_price(line):
        return False  # a price is a dish's, wherever it stands (#633)
    text = line.text.strip()
    if is_wrapped_heading(text):
        return True  # ``== דגים ==``: a heading wherever it stands (#621)
    words = _word_count(text)
    if words == 0 or words > HEADING_MAX_WORDS:
        return False
    if text.endswith(":") and stats.colon_names:
        # On a page whose dish names end in ``:``, only a section's own
        # name is a heading (#633).
        return is_section_name(clean_name(text))
    if text.endswith(":"):
        return (
            following is None
            or following.priced
            or _shaped_like_name(following)
            or (stats.styled and following.bold_share >= 0.6)
        )
    if is_section_name(text):
        # A section's own name (``מנות ראשונות``) or the menu's title
        # (``תפריט פסח``), whatever its size: a photograph's headings are
        # often set no larger than its dish names (#612).
        return True
    if after is not None and heads_its_dishes(
        text, after.text, or_any=stats.priced_page and after.priced
    ):
        # ``סלטים`` over ``סלט יווני``, as in a pasted menu; and, on a page
        # that prices its dishes, over any priced dish.
        return True
    if _is_name_without_price(line, after, stats):
        return False
    if stats.colon_names and not stats.styled:
        # A photographed page that prints its names ``Name:``: a name whose
        # colon was not read is set no differently, and OCR heights are too
        # rough to tell it from a heading (#633).
        return False
    ratio = HEADING_SIZE_STYLED if stats.styled else HEADING_SIZE_OCR
    if stats.name_size > 0 and line.size >= ratio * stats.name_size:
        return True
    return stats.priced_page and len(paragraph) == 1


def _is_name_without_price(line: _Line, after: _Line | None, stats: _PageStats) -> bool:
    """Whether an unpriced line of a photographed page is a dish whose price
    was not read, and no heading: its letters are the size of the names', and
    the line under it is set like a description (D106)."""
    return (
        after is not None
        and not after.priced
        and _set_like(after, line, stats) is False
        and not stats.rhythm.larger_than_a_name(line.core)
    )


def _is_colon_name(line: _Line) -> bool:
    """Whether ``line`` is a short line ending in ``:`` (``Name:``)."""
    text = line.text.strip()
    return text.endswith(":") and 0 < _word_count(text) <= HEADING_MAX_WORDS


def _split_bold_prefix(line: _Line) -> tuple[str, str] | None:
    """A PDF line set as a bold name followed by plain text, as its name and
    description; ``None`` when it is not one."""
    words = line.words
    count = 0
    while count < len(words) and words[count].bold:
        count += 1
    if count == 0 or count == len(words):
        return None
    head = " ".join(word.text for word in words[:count])
    tail = " ".join(word.text for word in words[count:])
    if _word_count(head) == 0 or _word_count(tail) < 2:
        return None
    return head, tail


def _is_full(line: _Line, width: float) -> bool:
    """Whether ``line`` runs the width of its block (at least
    :data:`FULL_LINE` of the widest line) with more words than a name: the
    line after it may be its text wrapping."""
    return (
        line.right - line.left >= FULL_LINE * width
        and _word_count(line.text) > NAME_WORDS
    )


def _split_first_comma(text: str) -> tuple[str, str] | None:
    """A photographed dish line that runs on past its name (``Name, this,
    that, ...``, more than :data:`NAME_WORDS` words), as the name before its
    first comma and the rest; ``None`` when it is not one."""
    if _word_count(text) <= NAME_WORDS or "," not in text:
        return None
    head, _, tail = text.partition(",")
    if _word_count(head) == 0 or _word_count(tail) == 0:
        return None
    return head.strip(), tail.strip()


class _Reader:
    """Lines to headings and dishes, across the blocks and pages of one
    scan (the current heading carries over)."""

    def __init__(self) -> None:
        self.dishes: list[ReadDish] = []
        self.category: str | None = None
        self.pending_description: str | None = None

    def read_block(self, lines: Sequence[_Line], page: int, stats: _PageStats) -> None:
        kept = [line for line in lines if line.lone_price or not is_junk(line.text)]
        if not kept:
            return
        restore_quantities(kept)
        plain_sizes = [
            line.size for line in kept if not line.lone_price and line.bold_share < 0.4
        ]
        body_size = (
            statistics.median(plain_sizes)
            if plain_sizes
            else statistics.median(line.size for line in kept)
        )
        widths = [line.right - line.left for line in kept if not line.lone_price]
        width = max(widths, default=0.0)
        start = 0
        for paragraph in _with_descriptions(_paragraphs(kept), stats):
            start += len(paragraph)
            after = kept[start] if start < len(kept) else None
            self._read_paragraph(paragraph, page, stats, body_size, width, after)

    def _read_paragraph(
        self,
        paragraph: Sequence[_Line],
        page: int,
        stats: _PageStats,
        body_size: float,
        width: float,
        after: _Line | None,
    ) -> None:
        """``after`` is the block's first line past ``paragraph``."""
        priced_lines = sum(
            1 for line in paragraph if line.priced and not line.lone_price
        )
        # On a PDF page whose names are set bold or larger, a name starts a
        # dish and a price belongs to the dish it is level with, wherever in
        # the dish that is (a price centred on a three-line description).
        names_lead = _names_lead(paragraph, body_size, stats.styled)
        draft: _Draft | None = None
        previous: _Line | None = None
        for index, line in enumerate(paragraph):
            following = paragraph[index + 1] if index + 1 < len(paragraph) else None
            if line.lone_price:
                if draft is not None:
                    draft.priced = True
                    self._finish(draft, page, stats)
                    draft = None
                previous = None
                continue
            if _is_heading(line, paragraph, stats, following, following or after):
                self._finish(draft, page, stats)
                draft = None
                self._heading(line, stats)
                previous = None
                continue
            if draft is None:
                draft = self._start(line, stats)
                previous = line
                continue
            name_like = _name_like(line, body_size, stats.styled)
            set_like = _set_like(line, previous, stats)
            starts = False
            if stats.colon_names and _is_colon_name(line):
                # ``Name:`` on a page that prints its names so: a new dish
                # (#633), and the line after it is its description.
                starts = True
            elif (
                line.priced
                and set_like
                and (
                    draft.description
                    or _set_like(previous, None, stats) is False
                    or (previous is not None and not _shaped_like_name(previous))
                )
            ):
                # The dish above it lost its price, or its name, and this one
                # did not.
                starts = True
            elif line.priced and not names_lead and (draft.priced or priced_lines >= 2):
                # On a photograph a price can land one line low: a
                # description under a name that has no price yet keeps it.
                starts = not (
                    name_like is None
                    and not draft.priced
                    and not draft.description
                    and previous is not None
                    and _shaped_like_name(previous)
                    and not _shaped_like_name(line)
                )
            elif (
                name_like
                and previous is not None
                and _name_like(previous, body_size, stats.styled) is False
            ):
                starts = True
            elif set_like is not None and not line.priced:
                # A photographed name whose price was lost starts its own
                # dish, and a short description does not (D106).
                starts = set_like
            elif (
                name_like is None
                and previous is not None
                and not (stats.colon_names and _is_colon_name(previous))
                and _shaped_like_name(line)
                and (bool(draft.description) or _shaped_like_name(previous))
                and not _is_full(previous, width)
            ):
                # A photograph has no fonts: a short line with no comma after
                # a description, or after another such line (a list of
                # names), is the next dish; unless the line before it is
                # full, when it is that line's text wrapping.
                starts = True
            if starts:
                self._finish(draft, page, stats)
                draft = self._start(line, stats)
            else:
                self._continue(draft, line, name_like, stats)
            previous = line
        self._finish(draft, page, stats)

    def _heading(self, line: _Line, stats: _PageStats) -> None:
        # A line set as a heading that names no section (marks, a fragment
        # of two scripts, a lone Latin word on a Hebrew page) is dropped:
        # it is no dish either (#622).
        name = heading_name(line.text, stats.primary)
        if name:
            self.category = name
            self.pending_description = None

    def _start(self, line: _Line, stats: _PageStats) -> _Draft:
        text = line.text
        split = _split_bold_prefix(line) if stats.styled else _split_first_comma(text)
        if split is not None:
            name, rest = split
            draft = _Draft(name=[name], priced=line.priced)
            self._describe(draft, rest, stats)
            return draft
        return _Draft(name=[text], priced=line.priced)

    def _continue(
        self, draft: _Draft, line: _Line, name_like: bool | None, stats: _PageStats
    ) -> None:
        draft.priced = draft.priced or line.priced
        if (
            name_like
            and not draft.description
            and not draft.other_description
            and draft.name_lines < 2
        ):
            draft.name.append(line.text)
            draft.name_lines += 1
            return
        self._describe(draft, line.text, stats)

    @staticmethod
    def _describe(draft: _Draft, text: str, stats: _PageStats) -> None:
        if stats.primary == "he" and script_of(text) == "la":
            draft.other_description.append(text)
        else:
            draft.description.append(text)

    def _finish(self, draft: _Draft | None, page: int, stats: _PageStats) -> None:
        if draft is None:
            return
        name = clean_name(_join_lines(draft.name))
        if not name or is_junk(name):
            return
        if _STATEMENT.search(name):
            return  # the menu's allergy or legal statement, no dish (#633)
        description = _join_lines(draft.description) or _join_lines(
            draft.other_description
        )
        if stats.priced_page and not draft.priced:
            # On a priced page an unpriced run of text is a sentence (a
            # section's description, a note), or a name the price was lost
            # from: keep the short ones as dishes.
            if _word_count(name) > SENTENCE_WORDS or (
                stats.primary == "he" and script_of(name) == "la"
            ):
                if not self._has_dish_in_category():
                    self.pending_description = _join_lines([name, description])
                return
        if self.pending_description:
            description = _join_lines([self.pending_description, description])
            self.pending_description = None
        self.dishes.append(
            ReadDish(
                category=self.category,
                name=name,
                description=clean_description(description),
                page=page,
            )
        )

    def _has_dish_in_category(self) -> bool:
        return bool(self.dishes) and self.dishes[-1].category == self.category


def _join_lines(lines: Sequence[str]) -> str:
    """Wrapped lines as one text: a line ending in a hyphen joins the next
    without a space when the next starts in lower case."""
    text = ""
    for line in lines:
        part = line.strip()
        if not part:
            continue
        if not text:
            text = part
        elif text.endswith("-") and part[:1].islower():
            text = text[:-1] + part
        else:
            text = f"{text} {part}"
    return text


def clean_description(text: str) -> str:
    """A description with single spaces and no edge separators."""
    collapsed = _SPACES.sub(" ", text).strip()
    return collapsed.strip(" |/\\•·*")


# --- the scan --------------------------------------------------------------------


def primary_script(pages: Sequence[PageWords]) -> Script:
    """The menu's language: Hebrew when a fifth of the scan's letters or
    more are Hebrew, else Latin (``none`` with no letter at all)."""
    hebrew = latin = 0
    for page in pages:
        for word in page.words:
            he, la = letter_counts(word.text)
            hebrew += he
            latin += la
    if hebrew == 0 and latin == 0:
        return "none"
    return "he" if hebrew * 5 >= hebrew + latin else "la"


def page_lines(page: PageWords, primary: Script) -> list[list[_Line]]:
    """One page's blocks, each as its lines, in reading order (steps 1-5)."""
    raw = (
        segments(page.words, mirror=True)
        if page.styled
        else segments(deskew(page.words))
    )
    settled = [seg for seg in (_settle_segment(seg, primary) for seg in raw) if seg]
    joined = join_prices(settled, page.width, primary, page.styled)
    paired = pair_translations(joined, page.width, primary)
    rtl = primary == "he"
    return [rows(block, rtl) for block in layout(paired, rtl)]


def _page_stats(
    blocks: Sequence[Sequence[_Line]], styled: bool, primary: Script
) -> _PageStats:
    lines = [
        line
        for block in blocks
        for line in block
        if not is_junk(line.text) or line.lone_price
    ]
    text_lines = [line for line in lines if not line.lone_price]
    priced = [line for line in text_lines if line.priced] + [
        line for line in lines if line.lone_price
    ]
    priced_page = len(priced) >= 3 and len(priced) * 4 >= len(text_lines)
    name_size = _name_size([line.size for line in text_lines], styled)
    described = _described_name_size(blocks, name_size, styled)
    return _PageStats(
        rhythm=Rhythm() if styled else _page_rhythm(blocks),
        styled=styled,
        primary=primary,
        priced_page=priced_page,
        name_size=described or name_size,
        colon_names=_colon_names(text_lines),
    )


def _page_rhythm(blocks: Sequence[Sequence[_Line]]) -> Rhythm:
    """How the page's priced lines are set, against the unpriced ones right
    under them (:mod:`app.reading.rhythm`)."""
    names: list[tuple[Core, Core | None]] = []
    under: list[tuple[Core, Core]] = []
    for block in blocks:
        lines = [line for line in block if not is_junk(line.text)]
        first_price = next((i for i, line in enumerate(lines) if line.priced), 0)
        for index, line in enumerate(lines):
            core = line.core
            if core is None:
                continue
            above = lines[index - 1] if index else None
            above_core = above.core if above is not None else None
            if line.priced:
                described = (
                    above is not None
                    and not above.priced
                    and index - 1 > first_price
                    and not is_section_name(above.text)
                )
                names.append((core, above_core if described else None))
            elif above is not None and above.priced and above_core is not None:
                if not is_section_name(line.text):
                    under.append((core, above_core))
    return rhythm_of(names, under)


COLON_NAMES_MIN: Final = 3
"""A page prints its dish names ``Name:`` when at least this many short
lines end in ``:``, and they are at least :data:`COLON_NAMES_SHARE` of its
name-shaped lines (the short last line of a wrapped description is
name-shaped too, so the share is under half)."""

COLON_NAMES_SHARE: Final = 0.4


def _colon_names(lines: Sequence[_Line]) -> bool:
    """Whether most name lines of the page end in ``:`` (#633): ``טרטר
    דגים:`` over its description, again and again down the page."""
    colons = sum(1 for line in lines if _is_colon_name(line))
    names = sum(1 for line in lines if _is_colon_name(line) or _shaped_like_name(line))
    return colons >= COLON_NAMES_MIN and colons >= COLON_NAMES_SHARE * names


DESCRIBED_NAMES_MIN: Final = 3
"""A page sets its dish names larger than their descriptions when at least
this many would-be headings are each followed by a description alone."""


def _reads_as_description(line: _Line) -> bool:
    text = line.text.strip()
    return (
        _word_count(text) > NAME_WORDS
        or "," in text
        or "،" in text
        or text.endswith(".")
    )


def _described_name_size(
    blocks: Sequence[Sequence[_Line]], name_size: float, styled: bool
) -> float | None:
    """The size of a page's dish names when it sets them larger than their
    descriptions (cafecafe, #633), else ``None``.

    A would-be heading by size (a short unpriced line at least the heading
    ratio larger than ``name_size``, not a section's own name) is
    *described* when the lines after it, up to the next such line, are
    unpriced, none set bold, and the first reads as a description (more
    than :data:`NAME_WORDS` words, a comma or a full stop). When at least
    :data:`DESCRIBED_NAMES_MIN` are, and they are at least half the would-be
    headings, they are dish names: their usual size is the names' size, and
    only a line clearly larger than that is a heading.
    """
    if name_size <= 0:
        return None
    ratio = HEADING_SIZE_STYLED if styled else HEADING_SIZE_OCR

    def candidate(line: _Line) -> bool:
        if line.lone_price or line.priced or _holds_price(line):
            return False
        text = line.text.strip()
        words = _word_count(text)
        return (
            0 < words <= HEADING_MAX_WORDS
            and line.size >= ratio * name_size
            and not is_section_name(text)
        )

    candidates = 0
    described: list[float] = []
    for block in blocks:
        lines = [line for line in block if line.lone_price or not is_junk(line.text)]
        for index, line in enumerate(lines):
            if not candidate(line):
                continue
            candidates += 1
            run: list[_Line] = []
            for following in lines[index + 1 :]:
                if candidate(following):
                    break
                run.append(following)
            if (
                run
                and _reads_as_description(run[0])
                and not any(other.priced for other in run)
                and not (styled and any(other.bold_share >= 0.6 for other in run))
            ):
                described.append(line.size)
    if len(described) < DESCRIBED_NAMES_MIN or len(described) * 2 < candidates:
        return None
    return statistics.median(described)


def _name_size(sizes: Sequence[float], styled: bool) -> float:
    """The size of a page's dish names, which a heading is larger than: the
    page's usual line size; or, when the lines larger than that are too
    many to be headings (over :data:`HEADING_SHARE`), their usual size (the
    names are set larger than the descriptions)."""
    if not sizes:
        return 0.0
    usual = statistics.median(sizes)
    ratio = HEADING_SIZE_STYLED if styled else HEADING_SIZE_OCR
    larger = [size for size in sizes if size >= ratio * usual]
    if len(larger) > HEADING_SHARE * len(sizes):
        return statistics.median(larger)
    return usual


HOLE: Final = 1.6
"""A row is missing between a dish and the priced name under it when they are
this many times further apart than such lines are on the page."""


DOUBT_MAX_WORDS: Final = 2_000
"""The most words of a page looked at for a missing dish: a dense menu page
holds a few hundred, and the work grows with their square."""


def doubtful_pages(pages: Iterable[PageWords]) -> list[int]:
    """The numbers of the photographed pages, ascending and each once, on
    which a dish may be missing although the page was read (D106). They are
    pages that price their dishes, on which

    * a price stands beside no text, so its dish's name was not read; or
    * there is a hole of a row above a priced name (:data:`HOLE`).

    A page of over :data:`DOUBT_MAX_WORDS` words is no menu's and is not
    looked at. A page that is not named may still miss a dish: these are the signs a
    reader can see, not all there are."""
    return sorted(
        {
            page.page
            for page in pages
            if not page.styled
            and len(page.words) <= DOUBT_MAX_WORDS
            and _is_doubtful(page)
        }
    )


def _is_doubtful(page: PageWords) -> bool:
    primary = primary_script([page])
    blocks = page_lines(page, primary)
    stats = _page_stats(blocks, page.styled, primary)
    if not stats.priced_page:
        return False
    if any(line.lone_price for block in blocks for line in block):
        return True
    under_name: list[float] = []
    under_text: list[float] = []
    for block in blocks:
        first = next((i for i, line in enumerate(block) if line.priced), len(block))
        for above, line in zip(block[first:], block[first + 1 :], strict=False):
            core, above_core = line.core, above.core
            if (
                not line.priced
                or core is None
                or above_core is None
                or is_section_name(above.text)
                or (not above.priced and stats.rhythm.larger_than_a_name(above_core))
            ):
                continue
            apart = under_name if above.priced else under_text
            apart.append(core.base - above_core.base)
    return any(
        len(apart) >= MIN_SAMPLES and max(apart) > HOLE * statistics.median(apart)
        for apart in (under_name, under_text)
    )


def read_dishes(pages: Sequence[PageWords]) -> list[ReadDish]:
    """Every dish the scan's ``pages`` show, in reading order, at most the
    vocabulary's ``maxAnalysedDishes``. Exact repeats (the same heading,
    name and description) are read once."""
    primary = primary_script(pages)
    reader = _Reader()
    for page in sorted(pages, key=lambda page: page.page):
        blocks = page_lines(page, primary)
        stats = _page_stats(blocks, page.styled, primary)
        for block in blocks:
            reader.read_block(block, page.page, stats)
    return unique_dishes(reader.dishes)


def unique_dishes(dishes: Iterable[ReadDish]) -> list[ReadDish]:
    """``dishes`` in order, each exact repeat once, at most the vocabulary's
    ``maxAnalysedDishes``."""
    seen: set[tuple[str | None, str, str]] = set()
    unique: list[ReadDish] = []
    cap = vocabulary().caps.max_analysed_dishes
    for dish in dishes:
        key = (dish.category, dish.name, dish.description)
        if key in seen:
            continue
        seen.add(key)
        unique.append(dish)
        if len(unique) >= cap:
            break
    return unique


def to_menu(dishes: Sequence[ReadDish], *, now: datetime | str) -> Menu | None:
    """``dishes`` as a scan ``Menu`` stamped ``now``, or ``None`` when there
    is none: categories in order of first appearance (a heading read twice
    is two categories, as the paste reader makes them), dishes ``v1..vN``
    with their pages, addressed ``scan/<fingerprint hex>``."""
    if not dishes:
        return None
    scanned = vocabulary().scanned
    fetched_at = now if isinstance(now, str) else dart_iso8601(now)
    hebrew = any(has_hebrew(dish.name) for dish in dishes)
    default_name = (
        scanned.scanned_category_name_he if hebrew else scanned.scanned_category_name_en
    )
    categories: list[MenuCategory] = []
    headings = 0
    previous: str | None = None
    for index, dish in enumerate(dishes, start=1):
        if not categories or dish.category != previous:
            if dish.category is None:
                category_id, name = scanned.scanned_category_id, default_name
            else:
                headings += 1
                category_id = f"{scanned.scanned_category_id}-{headings}"
                name = dish.category
            categories.append(MenuCategory(id=category_id, name=name, dishes=[]))
        previous = dish.category
        categories[-1].dishes.append(
            Dish(
                id=f"{scanned.scanned_dish_id_prefix}{index}",
                name=dish.name,
                description=dish.description,
                price=0.0,
                options=[],
                page=dish.page,
                unsure=dish.unsure,
                copied=dish.copied,
            )
        )
    provisional = Menu(
        venue_ref=VenueRef(source="scan", platform_id="pending"),
        currency="ILS",
        fetched_at=fetched_at,
        categories=categories,
    )
    return provisional.model_copy(update={"venue_ref": scan_ref(provisional)})


def structure(pages: Sequence[PageWords], *, now: datetime | str) -> Menu | None:
    """The scan ``Menu`` ``pages`` show, or ``None`` when no dish was read."""
    return to_menu(read_dishes(pages), now=now)
