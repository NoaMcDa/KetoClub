"""Surya's blocks to dishes, by where they sit on the page (#569).

Surya (:mod:`app.reading.surya`, #564) reads a page as blocks of text with a
box each, in its own reading order, not as words. Fed through the paste
parser as plain lines, its text lost most descriptions on the owner's photos
(40% kept, #561), for three reasons this module answers:

* **A price apart.** A price on its own line, or a number followed by a
  currency letter (``45 ש``, ``39 שח``, ``נש 39``, ``85 £`` for a misread
  ``₪``), started a new dish. Here a price is cut off its line and closes or
  marks the dish it belongs to; a block holding only prices, level with
  text in another block (a price column), gives each price to the line
  level with it (:func:`join_price_columns`).
* **A tag line** (vegan, vegetarian, spicy, ``טבעוני``, ``חריף``) between a
  name and its description broke the pairing. A tag line is dropped: it is
  neither a dish nor part of a description.
* **A description after the next name.** Surya often gives a dish as one
  block (name, description, price) or as a name block followed by a
  description block. Each block is cut into runs at its prices
  (:func:`segments`): after each price, or before each priced name when
  the block prints its prices with the names (:func:`prices_name_lines`).
  A run is one dish, named by its first line shaped like a name (or split
  at ``Name - description``, :func:`name_split`); lines before that name
  describe the dish read just before when it has no description yet, or
  when, on a priced page, it has no price yet (a dish runs on until its
  price). A run of three names or more with no price is a dish each.

Then the page's blocks are put in reading order by their boxes
(:func:`reading_order`): columns are cut at vertical gutters, read right to
left on a Hebrew page, and bands at empty rows, so a description block
always follows the name block above it. Where the boxes cannot be cut,
Surya's own order stands.

The result is :class:`~app.reading.structure.ReadDish`, the structurer's own
type, so the scan service can make a ``Menu`` from either reader with
:func:`~app.reading.structure.to_menu`. Nothing here calls the paste parser.

Pure: no I/O, no clock, and :func:`read_dishes` never raises on any input.
"""

import re
from collections.abc import Sequence
from dataclasses import dataclass, field
from datetime import datetime
from typing import Final

from app.keto.models import Menu
from app.keto.text_menu import is_section_name
from app.keto.vocabulary import vocabulary
from app.reading.structure import (
    HEADING_MAX_WORDS,
    NAME_WORDS,
    SENTENCE_WORDS,
    ReadDish,
    clean_description,
    clean_name,
    heading_name,
    is_junk,
    is_wrapped_heading,
    to_menu,
)
from app.reading.surya_blocks import SuryaBlock, SuryaPage
from app.reading.words import (
    Script,
    is_separator_token,
    is_unit_token,
    letter_counts,
    script_of,
    without_bidi_marks,
)

# --- what a block is -------------------------------------------------------------

SKIPPED_LABELS: Final = frozenset(
    {
        "picture",
        "figure",
        "pageheader",
        "pagefooter",
        "footnote",
        "equation",
        "code",
        "blankpage",
    }
)
"""Surya's labels for blocks that hold no dish: pictures, the page's running
header and footer (the restaurant's name, address, phone), footnotes."""

HEADING_LABELS: Final = frozenset({"sectionheader"})
"""Surya's labels for a heading. Surya also gives many dish names this
label, so it is a hint, never the answer."""

GUTTER: Final = 0.6
"""Blocks are two columns when an empty vertical strip at least this many
line heights wide runs between them."""

BAND: Final = 0.25
"""Blocks are two bands when an empty row at least this many line heights
tall runs between them."""

PRICE_REACH: Final = 0.75
"""A price in a column of prices joins the text line whose centre is at most
this many line heights from its own."""

# --- prices ------------------------------------------------------------------------

_CURRENCY: Final = r"(?:₪|NIS|ILS|£|ש[\"״׳'’]?ח|שקלים|שקל|ש[׳'’]?|שׁ|שח|נש|שם|שה|שפ)"
"""A currency sign or word, with the ways Surya misreads ``₪`` in Hebrew
(``ש``, ``שח``, ``נש``, ``שם``, ``שה``, ``שפ``, ``£``)."""

_AMOUNT: Final = r"[0-9]{1,4}(?:[.,][0-9]{1,2})?"
_NUMBER: Final = rf"-?{_AMOUNT}(?:[-–/]{_AMOUNT})?[-–.]?"
_PRICE_TOKEN: Final = re.compile(
    rf"^[(\[]?(?:{_CURRENCY}\.?)?{_NUMBER}(?:{_CURRENCY}\.?)?[)\]]?[.:,;*]?$",
    re.IGNORECASE,
)
_CURRENCY_TOKEN: Final = re.compile(rf"^[(\[]?{_CURRENCY}[.:]?[)\]]?$", re.IGNORECASE)
_LONE_CURRENCY: Final = re.compile(rf"^{_CURRENCY}$", re.IGNORECASE)


def is_price_token(token: str) -> bool:
    """Whether ``token`` (one word) is a price: ``45``, ``45₪``, ``ש45``,
    ``60-65``, ``29/48``, ``(45)``, ``18.50``. A single digit is a price only
    with a currency glued to it: a lone ``4`` is more often a count."""
    text = token.strip()
    if not _PRICE_TOKEN.match(text):
        return False
    digits = sum(1 for char in text if char.isdigit())
    return digits >= 2 or _has_currency(text)


def _has_currency(text: str) -> bool:
    letters = re.sub(r"[0-9.,()\[\]\-–/:;*\s]", "", text)
    return bool(letters) and _LONE_CURRENCY.match(letters) is not None


def is_currency_token(token: str) -> bool:
    """Whether ``token`` (one word) is only a currency sign or word."""
    return _CURRENCY_TOKEN.match(token.strip()) is not None


def split_price(text: str) -> tuple[str, str | None]:
    """``text`` without the price at its end, and the price (``None`` when
    there is none).

    A price ends the line, after the text it prices, possibly with currency
    words and separators round it (``Name ..... 45 ש``, ``Name | 45``,
    ``text - 62 .``, ``Name 39 ש 45``). A number followed by a unit
    (``300 גרם``) is a quantity, not a price. A line that is only a price
    (``נש 39``, ``₪ 45``) comes back as ``("", price)``.
    """
    tokens = text.split()
    end = len(tokens)
    while end > 0 and is_separator_token(tokens[end - 1]):
        end -= 1
    cut = end
    found = False
    index = end - 1
    while index >= 0:
        token = tokens[index]
        if is_price_token(token):
            if index + 1 < len(tokens) and is_unit_token(tokens[index + 1]):
                break
            found = True
            cut = index
        elif is_currency_token(token) and (
            found or (index > 0 and is_price_token(tokens[index - 1]))
        ):
            cut = index
        elif is_separator_token(token) and found:
            cut = index
        else:
            break
        index -= 1
    if not found:
        return text.strip(), None
    price = " ".join(
        token for token in tokens[cut:end] if not is_separator_token(token)
    )
    rest = tokens[:cut]
    while rest and (is_separator_token(rest[-1]) or is_currency_token(rest[-1])):
        rest = rest[:-1]
    while rest and is_currency_token(rest[0]):
        rest = rest[1:]
    return " ".join(rest), price


# --- tags --------------------------------------------------------------------------

_TAG_WORDS: Final = frozenset(
    {
        "vegan",
        "vegetarian",
        "veggie",
        "spicy",
        "hot",
        "gf",
        "v",
        "vg",
        "ve",
        "df",
        "gluten",
        "free",
        "dairy",
        "new",
        "kids",
        "chef's",
        "choice",
        "recommended",
        "טבעוני",
        "טבעונית",
        "טבעוניים",
        "צמחוני",
        "צמחונית",
        "צמחוניים",
        "חריף",
        "חריפה",
        "חריפים",
        "פיקנטי",
        "ללא",
        "נטול",
        "גלוטן",
        "לקטוז",
        "חדש",
        "חדשה",
        "מומלץ",
        "מומלצת",
        "השף",
        "פרווה",
        "חלבי",
        "טבעוני/צמחוני",
    }
)
"""The words of a tag line: diets, heat, novelty, the chef's pick."""

_TAG_REQUIRED: Final = frozenset(_TAG_WORDS - {"ללא", "נטול", "free", "השף"})
_TAG_SPLIT: Final = re.compile(r"[\s/|,·•\-–()\[\]*!.:]+")


def is_tag_line(text: str) -> bool:
    """Whether ``text`` is only tags (``vegan``, ``טבעוני | חריף``, ``GF``,
    ``ללא גלוטן``): a line that is neither a dish nor a description."""
    words = [word for word in _TAG_SPLIT.split(text.strip().lower()) if word]
    if not words or len(words) > 6:
        return False
    return all(word in _TAG_WORDS for word in words) and any(
        word in _TAG_REQUIRED for word in words
    )


# --- one line ----------------------------------------------------------------------

_LANGUAGE_SEPARATORS: Final = re.compile(r"\s+(?:-|–|—|/|//|\||\|\|)\s+")


def keep_language(text: str, primary: Script) -> tuple[str, list[str]]:
    """``text`` with its parts in the other language cut off (``פופיה -
    SPRING ROLL`` on a Hebrew page is ``פופיה``), and those parts."""
    parts = [part for part in _LANGUAGE_SEPARATORS.split(text) if part.strip()]
    if len(parts) < 2 or primary == "none":
        return text, []
    scripts = [script_of(part) for part in parts]
    if primary not in scripts or all(s in (primary, "none") for s in scripts):
        return text, []
    kept = [
        part for part, s in zip(parts, scripts, strict=True) if s != _other(primary)
    ]
    other = [
        part for part, s in zip(parts, scripts, strict=True) if s == _other(primary)
    ]
    return " - ".join(kept), other


def _other(script: Script) -> Script:
    return "la" if script == "he" else "he"


@dataclass
class _Line:
    """One line of a block: its text without the price, its price, and
    where it sits (the block's box split evenly between its lines)."""

    text: str
    price: str | None
    block: int
    x0: float
    y0: float
    x1: float
    y1: float
    alt: list[str] = field(default_factory=list)
    wrapped: bool = False
    """The line is a name between two runs of one mark (``== דגים ==``): a
    heading wherever it stands (#621)."""

    @property
    def lone_price(self) -> bool:
        return not self.text and self.price is not None

    @property
    def center_y(self) -> float:
        return (self.y0 + self.y1) / 2

    @property
    def height(self) -> float:
        return max(self.y1 - self.y0, 1e-3)

    @property
    def script(self) -> Script:
        return script_of(self.text)


@dataclass
class _Block:
    """One block's kept lines, its box and Surya's label."""

    lines: list[_Line]
    x0: float
    y0: float
    x1: float
    y1: float
    label: str
    order: int

    @property
    def boxed(self) -> bool:
        return self.x1 > self.x0 and self.y1 > self.y0

    @property
    def line_height(self) -> float:
        return max((self.y1 - self.y0) / max(len(self.lines), 1), 1e-3)

    @property
    def prices(self) -> int:
        return sum(1 for line in self.lines if line.price is not None)

    @property
    def only_prices(self) -> bool:
        return bool(self.lines) and all(line.lone_price for line in self.lines)


def _words(text: str) -> int:
    return sum(1 for token in text.split() if any(char.isalpha() for char in token))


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
"""Words a description starts with and a dish name does not."""


def name_shaped(text: str) -> bool:
    """Whether ``text`` reads like a dish name: at most
    :data:`~app.reading.structure.NAME_WORDS` words, no comma, not starting
    in lower case or with a joining word (``with``, ``עם``)."""
    stripped = text.strip()
    words = stripped.split()
    if not words or _words(stripped) > NAME_WORDS:
        return False
    if "," in stripped or "،" in stripped:
        return False
    first = words[0]
    return not (first[:1].islower() or first.lower() in _CONTINUATIONS)


_NAME_SPLIT: Final = re.compile(
    r"^(?P<name>[^,:;]{2,60}?)\s*(?:\s[-–—]+|[-–—]+\s|:)\s*(?P<rest>.+)$"
)


def name_split(text: str) -> tuple[str, str] | None:
    """A line that holds a dish's name and its description, split at a dash
    or a colon (``שקשוקה - תבשיל עגבניות``, ``Greek salad: tomato,
    feta``), as the name and the description; ``None`` when it is not one."""
    match = _NAME_SPLIT.match(text.strip())
    if match is None:
        return None
    name, rest = match.group("name").strip(), match.group("rest").strip()
    if not name_shaped(name) or _words(rest) < 2:
        return None
    return name, rest


_LEADER_RUN: Final = re.compile(r"[.…_·]{2,}")
_LIST_NUMBER: Final = re.compile(r"^\d{1,3}[.)]\s+(?=\D)")


def _spaced(text: str) -> str:
    """``text`` with single spaces, a dot leader glued to its neighbours set
    apart (``name.....45``), and a list number at its start removed
    (``20. name``)."""
    text = _LEADER_RUN.sub(" ..... ", text)
    return _LIST_NUMBER.sub("", " ".join(text.split()))


def _block_of(block: SuryaBlock, order: int, primary: Script) -> _Block | None:
    """``block`` as kept lines (junk and tags dropped, prices cut off, the
    other language set aside), or ``None`` when it holds no dish text."""
    if block.label.lower().replace("-", "") in SKIPPED_LABELS:
        return None
    raw = [without_bidi_marks(line).strip() for line in block.lines]
    raw = [line for line in raw if line]
    if not raw:
        return None
    step = (block.y1 - block.y0) / len(raw)
    lines: list[_Line] = []
    for index, text in enumerate(raw):
        y0 = block.y0 + index * step
        if is_tag_line(text):
            continue
        if is_wrapped_heading(text) and not is_junk(text):
            # Before ``_spaced``, which reads a run of ``_`` as a leader.
            lines.append(
                _Line(
                    text, None, order, block.x0, y0, block.x1, y0 + step, wrapped=True
                )
            )
            continue
        rest, price = split_price(_spaced(text))
        if rest and is_junk(rest):
            continue  # a phone number, an address, a note: not even its price
        rest, alt = keep_language(rest, primary)
        lines.append(_Line(rest, price, order, block.x0, y0, block.x1, y0 + step, alt))
    if not lines:
        return None
    return _Block(
        lines,
        block.x0,
        block.y0,
        block.x1,
        block.y1,
        block.label.lower().replace("-", ""),
        order,
    )


# --- positions ---------------------------------------------------------------------


def join_price_columns(blocks: list[_Block], rtl: bool) -> list[_Block]:
    """Each price of a block that holds only prices given to the text line
    level with it in another block (a menu's price column, which Surya reads
    as a block of its own); a price nothing is level with stays where it
    is. Blocks left empty are dropped."""
    texts = [
        line
        for block in blocks
        if block.boxed and not block.only_prices
        for line in block.lines
        if line.text
    ]
    if not texts:
        return blocks
    kept: list[_Block] = []
    for block in blocks:
        if not (block.only_prices and block.boxed):
            kept.append(block)
            continue
        left: list[_Line] = []
        for price in block.lines:
            best: tuple[tuple[float, float], _Line] | None = None
            for line in texts:
                if line.price is not None:
                    continue
                if line.x0 < price.x1 and price.x0 < line.x1:
                    continue  # same column: a price below, not beside
                reach = PRICE_REACH * max(line.height, price.height)
                off = abs(line.center_y - price.center_y)
                if off > reach:
                    continue
                gap = max(line.x0 - price.x1, price.x0 - line.x1)
                side = price.x1 <= line.x0 if rtl else price.x0 >= line.x1
                key = (0.0 if side else 1.0, off + 0.01 * gap)
                if best is None or key < best[0]:
                    best = (key, line)
            if best is None:
                left.append(price)
            else:
                best[1].price = price.price
        if left:
            block.lines = left
            kept.append(block)
    return kept


def reading_order(blocks: Sequence[_Block], rtl: bool) -> list[_Block]:
    """``blocks`` in reading order by their boxes: cut into columns at
    vertical gutters (right to left on a Hebrew page) and into bands at
    empty rows (top to bottom), recursively; a group no cut divides keeps
    Surya's order. Blocks with no box keep their place after the others."""
    boxed = [block for block in blocks if block.boxed]
    unboxed = [block for block in blocks if not block.boxed]
    if not boxed:
        return list(blocks)
    heights = sorted(block.line_height for block in boxed)
    unit = heights[len(heights) // 2]
    return _cut(boxed, rtl, unit) + unboxed


def _cut(blocks: list[_Block], rtl: bool, unit: float) -> list[_Block]:
    if len(blocks) <= 1:
        return list(blocks)
    for split in (_columns, _bands):
        groups = split(blocks, unit, rtl)
        if len(groups) > 1:
            return [block for group in groups for block in _cut(group, rtl, unit)]
    return sorted(blocks, key=lambda block: block.order)


def _runs(spans: list[tuple[float, float, _Block]], gap: float) -> list[list[_Block]]:
    """``spans`` (start, end, block) grouped where an empty run at least
    ``gap`` long separates them, in order of their starts."""
    groups: list[list[_Block]] = []
    end = float("-inf")
    for start, stop, block in sorted(spans, key=lambda span: (span[0], span[1])):
        if not groups or start - end >= gap:
            groups.append([block])
        else:
            groups[-1].append(block)
        end = max(end, stop)
    return groups


def _bands(blocks: list[_Block], unit: float, rtl: bool) -> list[list[_Block]]:
    return _runs([(block.y0, block.y1, block) for block in blocks], BAND * unit)


def _columns(blocks: list[_Block], unit: float, rtl: bool) -> list[list[_Block]]:
    groups = _runs([(block.x0, block.x1, block) for block in blocks], GUTTER * unit)
    return list(reversed(groups)) if rtl else groups


# --- blocks to dishes ----------------------------------------------------------------


@dataclass
class _Segment:
    """A run of a block's text lines that a price closes (or the block's
    end): one dish, the rest of one, or a few."""

    lines: list[_Line]
    priced: bool
    first_in_block: bool
    whole_block: bool
    heading_label: bool
    list_like: bool = False
    """The block is a list of one-line dishes between prices."""
    wrapped_heading: bool = False
    """The run is one line, a heading between marks (#621)."""


def prices_name_lines(lines: Sequence[_Line]) -> bool:
    """Whether ``lines`` (one block) print each price with its dish's name,
    the description under it (``Name 45`` or ``Name`` then ``45``, then the
    description), rather than after the description. Read from the lines
    round each price: a price on, or right under, a line shaped like a name
    with an unpriced description line after it says so; a price on, or
    right under, a description says the other. A block that opens with a
    price prints its prices before the dishes, and so is read the other
    way."""
    if not lines or lines[0].lone_price:
        return False
    with_name = with_description = 0
    followed = False
    for index, line in enumerate(lines):
        if line.price is None:
            continue
        if line.lone_price:
            before = lines[index - 1] if index > 0 else None
            if before is None or before.lone_price:
                continue
            carrier, after_index = before, index + 1
        else:
            carrier, after_index = line, index + 1
        after = lines[after_index] if after_index < len(lines) else None
        then = lines[after_index + 1] if after_index + 1 < len(lines) else None
        described = (
            after is not None
            and after.price is None
            and bool(after.text)
            # A line a price closes is the next dish, not a description.
            and not (then is not None and then.lone_price)
        )
        if name_shaped(carrier.text) and (described or not line.lone_price):
            with_name += 1
            followed = followed or described
        else:
            with_description += 1
    return followed and with_name > with_description


def _runs_by_name(lines: Sequence[_Line]) -> list[tuple[list[_Line], bool]]:
    """``lines`` cut before every priced name, each lone price first given
    to the line above it."""
    merged: list[_Line] = []
    for line in lines:
        if line.lone_price and merged and merged[-1].price is None:
            merged[-1].price = line.price
        elif not line.lone_price:
            merged.append(line)
    runs: list[tuple[list[_Line], bool]] = []
    for line in merged:
        if line.price is not None or not runs:
            runs.append(([line], line.price is not None))
        else:
            runs[-1][0].append(line)
    return runs


def _runs_by_price(lines: Sequence[_Line]) -> list[tuple[list[_Line], bool]]:
    """``lines`` cut after every price: a line that is only a price ends the
    run before it, a priced line ends the run it is in."""
    runs: list[tuple[list[_Line], bool]] = []
    current: list[_Line] = []
    for line in lines:
        if line.lone_price:
            runs.append((current, True))
            current = []
        elif line.price is not None:
            current.append(line)
            runs.append((current, True))
            current = []
        else:
            current.append(line)
    if current:
        runs.append((current, False))
    return runs


def segments(block: _Block) -> list[_Segment]:
    """``block``'s lines as runs, each one dish or the rest of one: cut
    before each priced name when the block prints its prices with the names
    (:func:`prices_name_lines`), else after each price. A heading between
    marks (#621) is a run of its own, and the lines on either side of it
    are cut as if each were a block."""
    heading = block.label in HEADING_LABELS
    result: list[_Segment] = []
    part: list[_Line] = []
    for line in block.lines:
        if not line.wrapped:
            part.append(line)
            continue
        result.extend(_part_segments(part, heading))
        part = []
        result.append(
            _Segment(
                lines=[line],
                priced=False,
                first_in_block=True,
                whole_block=False,
                heading_label=heading,
                wrapped_heading=True,
            )
        )
    result.extend(_part_segments(part, heading))
    return result


def _part_segments(part: Sequence[_Line], heading: bool) -> list[_Segment]:
    """The runs of ``part``, a block's lines or those between two headings
    wrapped in marks."""
    if not part:
        return []
    list_like = False
    if prices_name_lines(part):
        runs = _runs_by_name(part)
    else:
        runs = _runs_by_price(part)
        texts = [lines for lines, _ in runs if lines]
        single = sum(1 for lines in texts if len(lines) == 1)
        list_like = len(texts) >= 3 and single >= 0.7 * len(texts)
    result: list[_Segment] = []
    for index, (lines, priced) in enumerate(runs):
        result.append(
            _Segment(
                lines=lines,
                priced=priced,
                first_in_block=index == 0,
                whole_block=len(runs) == 1,
                heading_label=heading,
                list_like=list_like,
            )
        )
    return result


@dataclass
class _Draft:
    """A dish being read."""

    name: str
    description: list[str] = field(default_factory=list)
    other: list[str] = field(default_factory=list)
    priced: bool = False
    may_head: bool = False
    """Read from a run of one line that opens its block: a heading, if
    nothing joins it."""
    heading_label: bool = False


class _Reader:
    """Segments to headings and dishes, across the pages of one scan (the
    current heading carries over)."""

    def __init__(self, primary: Script) -> None:
        self.primary = primary
        self.dishes: list[ReadDish] = []
        self.category: str | None = None
        self.draft: _Draft | None = None
        self.page = 1
        self.priced_page = False

    def _is_name(self, line: _Line) -> bool:
        if _is_other_language(line, self.primary):
            return False
        return name_shaped(line.text) or name_split(line.text) is not None

    def read(self, segment: _Segment) -> None:
        if segment.wrapped_heading:
            self._finish()
            self._head(segment.lines[0].text)
            return
        lines = segment.lines
        draft = self.draft
        # Lines before the run's first name describe the dish read just
        # before, when it has no description yet: a price printed between a
        # name and its description, or a description in a block of its own.
        first_name = next(
            (index for index, line in enumerate(lines) if self._is_name(line)),
            None,
        )
        if first_name == 0 and draft is not None and _wraps(draft):
            # The dish read before stops mid-sentence: this line goes on.
            first_name = next(
                (
                    index
                    for index, line in enumerate(lines[1:], start=1)
                    if self._is_name(line)
                ),
                None,
            )
        leading = lines if first_name is None else lines[:first_name]
        open_dish = draft is not None and (
            not draft.description
            # On a priced page a dish runs on until its price.
            or (self.priced_page and not draft.priced and segment.first_in_block)
        )
        if (
            draft is not None
            and open_dish
            and leading
            and not segment.list_like
            and any(not _is_other_language(line, self.primary) for line in leading)
        ):
            for line in leading:
                self._describe(draft, line)
            draft.may_head = False
            lines = lines[len(leading) :]
            if not lines:
                draft.priced = draft.priced or segment.priced
                return
            first_name = 0 if first_name is not None else None
        if not lines:
            if draft is not None and segment.priced:
                draft.priced = True
                draft.may_head = False
            return
        self._finish()
        if (
            not segment.priced
            and len(lines) >= 3
            and all(self._is_name(line) for line in lines)
        ):
            # A list of names with no prices (drinks, sides): each a dish.
            for line in lines:
                self._start(line)
                self._finish()
            return
        name_at = first_name if first_name is not None else 0
        draft = self._start(lines[name_at])
        for line in lines[:name_at]:
            self._describe(draft, line)  # a description printed above its name
        rest = lines[name_at + 1 :]
        for index, line in enumerate(rest):
            following = rest[index + 1] if index + 1 < len(rest) else None
            if name_split(line.text) is not None and not _is_other_language(
                line, self.primary
            ):
                # A line that is a name and its description: a dish.
                self._finish()
                draft = self._start(line)
                continue
            if (
                self._is_name(line)
                and draft.description
                and following is not None
                and not self._is_name(following)
            ):
                # A name after a description, with its own description
                # under it: the next dish of an unpriced run.
                self._finish()
                draft = self._start(line)
                continue
            self._describe(draft, line)
        draft.priced = segment.priced
        draft.may_head = (
            len(lines) == 1 and segment.first_in_block and not segment.priced
        )
        draft.heading_label = segment.heading_label and segment.whole_block

    def _start(self, line: _Line) -> _Draft:
        name, description = line.text, ""
        split = name_split(name)
        if split is not None:
            name, description = split
        elif _words(name) > NAME_WORDS and "," in name:
            head, _, tail = name.partition(",")
            if _words(head) and _words(tail):
                name, description = head.strip(), tail.strip()
        draft = _Draft(name=name)
        if description:
            draft.description.append(description)
        self.draft = draft
        return draft

    def _describe(self, draft: _Draft, line: _Line) -> None:
        if _is_other_language(line, self.primary):
            draft.other.append(line.text)
        elif (
            not draft.description
            and self.primary == "he"
            and script_of(draft.name) == "la"
            and self._is_name(line)
        ):
            # The Latin name was the translation, printed first.
            draft.other.append(draft.name)
            draft.name = line.text
        else:
            draft.description.append(line.text)

    def _finish(self) -> None:
        draft, self.draft = self.draft, None
        if draft is None:
            return
        name = clean_name(draft.name)
        if not name or is_junk(name):
            return
        alone = not draft.priced and not draft.description and not draft.other
        if (
            alone
            and draft.may_head
            and _words(name) <= HEADING_MAX_WORDS
            and (
                self.priced_page
                or draft.heading_label
                or draft.name.endswith(":")
                # A section's name or the menu's title (#612).
                or is_section_name(name)
            )
        ):
            self._head(draft.name)
            return
        if self.priced_page and not draft.priced and _words(name) > SENTENCE_WORDS:
            return  # a sentence on a priced page: a note, not a dish
        description = " ".join(draft.description) or " ".join(draft.other)
        self.dishes.append(
            ReadDish(
                category=self.category,
                name=name,
                description=clean_description(description),
                page=self.page,
            )
        )

    def _head(self, text: str) -> None:
        # A line that stands as a heading and names no section (marks, a
        # fragment of two scripts, a lone Latin word on a Hebrew page) is
        # dropped: it is no dish either (#622).
        name = heading_name(text, self.primary)
        if name:
            self.category = name

    def end_page(self) -> None:
        self._finish()


def _wraps(draft: _Draft) -> bool:
    """Whether ``draft``'s text stops mid-sentence (a comma, a joining
    word), so the next line carries it on."""
    last = draft.description[-1] if draft.description else draft.name
    words = last.strip().split()
    if not words or draft.priced:
        return False
    return last.rstrip().endswith((",", "-", "،")) or words[-1] in _CONTINUATIONS


def _is_other_language(line: _Line, primary: Script) -> bool:
    return primary == "he" and line.script == "la"


# --- the scan ------------------------------------------------------------------------


def primary_script(pages: Sequence[SuryaPage]) -> Script:
    """The menu's language: Hebrew when a fifth of the scan's letters or
    more are Hebrew, else Latin (``none`` with no letter at all)."""
    hebrew = latin = 0
    for page in pages:
        for line in page.lines():
            he, la = letter_counts(line)
            hebrew += he
            latin += la
    if hebrew == 0 and latin == 0:
        return "none"
    return "he" if hebrew * 5 >= hebrew + latin else "la"


def page_blocks(
    page: SuryaPage, primary: Script, *, reorder: bool = True
) -> list[_Block]:
    """One page's blocks as kept lines, prices joined, in reading order."""
    rtl = primary == "he"
    blocks = [
        kept
        for order, block in enumerate(page.blocks)
        if (kept := _block_of(block, order, primary)) is not None
    ]
    blocks = join_price_columns(blocks, rtl)
    return reading_order(blocks, rtl) if reorder else blocks


def _priced_page(blocks: Sequence[_Block]) -> bool:
    texts = [line for block in blocks for line in block.lines if line.text]
    priced = sum(1 for block in blocks for line in block.lines if line.price)
    return priced >= 3 and priced * 4 >= len(texts)


def read_dishes(pages: Sequence[SuryaPage], *, reorder: bool = True) -> list[ReadDish]:
    """Every dish Surya's ``pages`` show, in reading order, at most the
    vocabulary's ``maxAnalysedDishes``. Exact repeats (the same heading,
    name and description) are read once."""
    primary = primary_script(pages)
    reader = _Reader(primary)
    for page in sorted(pages, key=lambda page: page.page):
        blocks = page_blocks(page, primary, reorder=reorder)
        reader.page = page.page
        reader.priced_page = _priced_page(blocks)
        for block in blocks:
            for segment in segments(block):
                reader.read(segment)
        reader.end_page()
    seen: set[tuple[str | None, str, str]] = set()
    unique: list[ReadDish] = []
    cap = vocabulary().caps.max_analysed_dishes
    for dish in reader.dishes:
        key = (dish.category, dish.name, dish.description)
        if key in seen:
            continue
        seen.add(key)
        unique.append(dish)
        if len(unique) >= cap:
            break
    return unique


def structure(pages: Sequence[SuryaPage], *, now: datetime | str) -> Menu | None:
    """The scan ``Menu`` Surya's ``pages`` show, or ``None`` when no dish
    was read."""
    return to_menu(read_dishes(pages), now=now)
