"""Pasted text to a ``Menu``: the Python twin of ``TextMenuSource`` (D18, D25).

Pure: no I/O, and :func:`parse` never raises on any ``str``. Text is the one
classifier input, so a pasted menu needs no engine of its own; it only needs
to become dishes. The rules, in the order they apply to each line (the Dart
``TextMenuSource`` docs are the reference):

Each line is first cleaned:

* Lines are trimmed (Dart ``trim``) and blank ones dropped, though a blank
  line is remembered, because it can end a section header.
* A WhatsApp sender prefix (``[12/11/2026, 14:02] Dana: ``) is removed (#479).
* HTML tags are removed, each leaving a space, and the line's spaces are
  then collapsed; ``<script>…</script>`` and ``<style>…</style>`` go whole
  (#600).
* A line wrapped in a run of one mark (``== דגים ==``, ``--- תוספות ---``,
  ``*** שתייה ***``, ``~ קינוחים ~``) loses both runs and is emphasised
  (#621): each run at least two long, or one for ``=`` and ``~``, with at
  most ``pastedHeaderMaxWords`` words and no such mark between them
  (:func:`unwrap_heading`).
* A Markdown heading marker (``#`` to ``######`` and a space) is removed,
  with a closing run of ``#``, and the line is emphasised (#612).
* A line wrapped in ``*…*``, ``_…_``, ``**…**`` or ``__…__`` loses the
  markers and is emphasised; ``**…**`` and then ``*…*`` inside a line lose
  their markers (#600).
* A leading bullet is removed and remembered: a dash, a number (``1.``,
  ``2)``) or any run of symbols (#282).
* A price is stripped: a trailing one, a leading one and a size's one; a line
  that was only a price disappears, and a line that lost a price is priced.

Then each line is a section header when it ends in ``:``; a notice when it
speaks about the whole menu (:func:`app.keto.dish_kind.is_notice_line`,
#620), wherever it stands: kept as a dish of its section, which
``dish_kind_of`` reads as a notice, never a header or a description (a
line after it may join it as it may join any dish), and the rules below
that look ahead or count lines read the paste as if the line were not
there; a section header (emphasised and
unpriced, or unpriced and all of a section's name or a menu's title, by
:func:`is_section_name`, unless a dash or a number marks it a list item
or symbols start it and the next line has a bullet too, #612; a plural
name that is also a dish's, ``סלטים``, only when the next line is a dish
of it, ``סלט יווני``, #621); a wrapped
line of the dish above (``(``; a dash unless that dish
was bulleted; a lowercase start unless that dish's name has one); in a priced
paste, an unpriced line started by symbols, shaped like a section's name,
whose next line is priced and unbulleted is a header (``🥗 סלטים``, #612)
when the paste's symbol-started lines are unpriced more than twice as
often as priced; a run of symbols holding ``*`` is always a list item;
an unpriced unbulleted line after a priced dish is its description,
unless it is a header: a short all-capitals Latin line, or a line shaped like
a section's name (short, no digit, no comma) before a priced one, when the
paste lists its dishes bare, or when the dish above already has a description
and the paste's described dishes go straight on to the next dish at least as
often as they trail a short line (#576); elsewhere in a priced paste an
unpriced short line before a priced one is a header; a short line standing
alone between blank lines is a header (off when no two non-blank lines are
adjacent); and every other line is a dish:
``price 0``, no options, id ``p1..pN``. Text that is one unpriced word and
nothing else (``hello``, a pasted link) is no menu (#580).

The Dart regexes are **non-unicode** ones, so this module spells their
semantics out instead of leaning on Python's defaults: ``\\d`` is ASCII only,
``\\s`` is ECMAScript's set (it includes NBSP and U+202F, and not U+0085 or
U+001C-U+001F), lines split only on ``\\r\\n|\\r|\\n`` (U+2028 and U+0085 stay
inside a line), and ``$`` is the end of the string, never before a trailing
newline. The two ``unicode: true`` regexes (``\\p{L}``/``\\p{N}`` and
``^\\p{Ll}``) are answered by :func:`has_letter_or_digit`,
:func:`has_letter` and :func:`starts_lowercase`, which also reproduce the
Unicode version Dart ships: characters added to Unicode after it (for
example the Egyptian Hieroglyphs Extended-A letters) are not letters there.
"""

import re
from bisect import bisect_right
from dataclasses import dataclass, replace
from datetime import UTC, datetime
from functools import cache
from typing import Final

import regex

from app.keto.dart_text import dart_trim, from_utf16_units, utf16_units
from app.keto.dish_kind import (
    holds_phone_number,
    holds_venue_details,
    is_notice_line,
)
from app.keto.fingerprint import scan_ref
from app.keto.models import Dish, Menu, MenuCategory, VenueRef
from app.keto.normaliser import normalise
from app.keto.vocabulary import vocabulary

# --- Dart regexp / Unicode semantics, shared with ``app.website`` -------------

WS_CLASS: Final = r"\t\n\v\f\r    -     　﻿"
"""The inside of a character class holding what ECMAScript ``\\s`` matches
(and so what a non-unicode Dart ``\\s`` matches)."""

WS: Final = f"[{WS_CLASS}]"
"""A regex source for one Dart ``\\s`` character."""

NOT_WS: Final = f"[^{WS_CLASS}]"
"""A regex source for one Dart ``\\S`` character."""

# Code points that Python's ``regex`` (a newer Unicode) knows as letters,
# numbers or lowercase letters and that the Unicode version Dart ships does
# not. Measured against the Dart VM with a sweep of every code point.
_NEWER_LETTERS: Final = (
    (0x558, 0x558), (0x58B, 0x58C), (0x88F, 0x88F), (0xC5C, 0xC5C),
    (0xCDC, 0xCDC), (0x208F, 0x208F), (0x209D, 0x209F), (0xA7CE, 0xA7CF),
    (0xA7D2, 0xA7D2), (0xA7D4, 0xA7D4), (0xA7DD, 0xA7DD), (0xA7E2, 0xA7E2),
    (0xA7F1, 0xA7F1), (0xAB6C, 0xAB6D), (0x107BB, 0x107BF), (0x10940, 0x10959),
    (0x10EC5, 0x10EC7), (0x10ED9, 0x10EEE), (0x11B0A, 0x11B0A),
    (0x11DB0, 0x11DDB), (0x11DF1, 0x11DF1), (0x16EA0, 0x16EB8),
    (0x16EBB, 0x16ED3), (0x16FF2, 0x16FF3), (0x187F8, 0x187FF),
    (0x18CD6, 0x18CDA), (0x18D09, 0x18D20), (0x18D80, 0x18DF2),
    (0x18E00, 0x19191), (0x191A0, 0x191D2), (0x1B123, 0x1B128),
    (0x1B168, 0x1B168), (0x1D6A6, 0x1D6A6), (0x1DF1F, 0x1DF24),
    (0x1DF2B, 0x1DF81), (0x1DF90, 0x1DF96), (0x1DFCD, 0x1DFFF),
    (0x1E6C0, 0x1E6DE), (0x1E6E0, 0x1E6E2), (0x1E6E4, 0x1E6E5),
    (0x1E6E7, 0x1E6ED), (0x1E6F0, 0x1E6F4), (0x1E6FE, 0x1E6FF),
    (0x2B73A, 0x2B73F), (0x2B81E, 0x2B81E), (0x2CEA2, 0x2CEAD),
    (0x323B0, 0x33479), (0x3D000, 0x3FC3F),
)  # fmt: skip
_NEWER_NUMBERS: Final = (
    (0x11DE0, 0x11DE9), (0x1246F, 0x1246F), (0x12475, 0x1247F),
    (0x12550, 0x12686), (0x16FF4, 0x16FF6),
)  # fmt: skip
_NEWER_LOWERCASE: Final = (
    (0xA7CF, 0xA7CF), (0x16EBB, 0x16ED3), (0x1D6A6, 0x1D6A6),
    (0x1DF1F, 0x1DF24), (0x1DF2B, 0x1DF3F), (0x1DF41, 0x1DF47),
    (0x1DF49, 0x1DF49), (0x1DF4B, 0x1DF4C), (0x1DF4E, 0x1DF50),
    (0x1DF52, 0x1DF67), (0x1DF69, 0x1DF69), (0x1DF6B, 0x1DF6B),
    (0x1DF6D, 0x1DF6D), (0x1DF6F, 0x1DF71), (0x1DF73, 0x1DF73),
    (0x1DF75, 0x1DF75), (0x1DF77, 0x1DF77), (0x1DF79, 0x1DF79),
    (0x1DF7B, 0x1DF7B), (0x1DF7D, 0x1DF7D), (0x1DF7F, 0x1DF7F),
    (0x1DF90, 0x1DF96),
)  # fmt: skip
_OLDER_LOWERCASE: Final = 0x295
"""A lowercase letter in Dart's Unicode that the newer data recategorised."""

_LETTER: Final = regex.compile(r"\p{L}")
_NUMBER: Final = regex.compile(r"\p{N}")
_LOWERCASE: Final = regex.compile(r"\p{Ll}")


def _in_ranges(code: int, ranges: tuple[tuple[int, int], ...]) -> bool:
    index = bisect_right(ranges, (code, 0x10FFFF)) - 1
    return index >= 0 and ranges[index][0] <= code <= ranges[index][1]


def _is_letter(char: str) -> bool:
    return bool(_LETTER.match(char)) and not _in_ranges(ord(char), _NEWER_LETTERS)


def _is_number(char: str) -> bool:
    return bool(_NUMBER.match(char)) and not _in_ranges(ord(char), _NEWER_NUMBERS)


def _is_lowercase(char: str) -> bool:
    if ord(char) == _OLDER_LOWERCASE:
        return True
    return bool(_LOWERCASE.match(char)) and not _in_ranges(ord(char), _NEWER_LOWERCASE)


def has_letter(text: str) -> bool:
    """Whether ``text`` holds a ``\\p{L}`` code point (Dart unicode regex)."""
    return any(_is_letter(char) for char in text)


def has_letter_or_digit(text: str) -> bool:
    """Whether ``text`` holds a ``[\\p{L}\\p{N}]`` code point."""
    return any(_is_letter(char) or _is_number(char) for char in text)


def starts_lowercase(text: str) -> bool:
    """``RegExp(r'^\\p{Ll}', unicode: true).hasMatch(text)``."""
    return bool(text) and _is_lowercase(text[0])


def dart_upper_first(text: str) -> str:
    """``text[0].toUpperCase() + text.substring(1)`` on Dart's UTF-16 string.

    Dart upper-cases one UTF-16 code unit: an astral first character is a
    lone high surrogate, which has no upper case, so the text is unchanged;
    and the mapping is the one-to-one (simple) one of Dart's older Unicode,
    so ``ß`` stays ``ß`` where Python's full mapping gives ``SS``.
    """
    if not text:
        return text
    first = text[0]
    code = ord(first)
    if code > 0xFFFF or _in_ranges(code, _NO_UPPERCASE):
        return text
    if code in _TITLECASE_AS_UPPER:
        return chr(_TITLECASE_AS_UPPER[code]) + text[1:]
    upper = first.upper()
    return (upper if len(upper) == 1 else first) + text[1:]


_NO_UPPERCASE: Final = (
    (0x23F, 0x240), (0x252, 0x252), (0x25C, 0x25C), (0x261, 0x261),
    (0x265, 0x266), (0x26A, 0x26A), (0x26C, 0x26C), (0x282, 0x282),
    (0x287, 0x287), (0x29D, 0x29E), (0x3F3, 0x3F3), (0x525, 0x525),
    (0x527, 0x527), (0x529, 0x529), (0x52B, 0x52B), (0x52D, 0x52D),
    (0x52F, 0x52F), (0x10D0, 0x10FA), (0x10FD, 0x10FF), (0x13F8, 0x13FD),
    (0x1C80, 0x1C88), (0x1D8E, 0x1D8E), (0x2C5F, 0x2C5F), (0x2CEC, 0x2CEC),
    (0x2CEE, 0x2CEE), (0x2CF3, 0x2CF3), (0x2D27, 0x2D27), (0x2D2D, 0x2D2D),
    (0xA661, 0xA661), (0xA699, 0xA699), (0xA69B, 0xA69B), (0xA791, 0xA791),
    (0xA793, 0xA794), (0xA797, 0xA797), (0xA799, 0xA799), (0xA79B, 0xA79B),
    (0xA79D, 0xA79D), (0xA79F, 0xA79F), (0xA7A1, 0xA7A1), (0xA7A3, 0xA7A3),
    (0xA7A5, 0xA7A5), (0xA7A7, 0xA7A7), (0xA7A9, 0xA7A9), (0xA7B5, 0xA7B5),
    (0xA7B7, 0xA7B7), (0xA7B9, 0xA7B9), (0xA7BB, 0xA7BB), (0xA7BD, 0xA7BD),
    (0xA7BF, 0xA7BF), (0xA7C1, 0xA7C1), (0xA7C3, 0xA7C3), (0xA7C8, 0xA7C8),
    (0xA7CA, 0xA7CA), (0xA7D1, 0xA7D1), (0xA7D7, 0xA7D7), (0xA7D9, 0xA7D9),
    (0xA7F6, 0xA7F6), (0xAB53, 0xAB53), (0xAB70, 0xABBF),
)  # fmt: skip
"""Characters Python upper-cases and Dart's older Unicode does not."""

_TITLECASE_AS_UPPER: Final = {
    **{base + offset: base + offset + 8 for base in (0x1F80, 0x1F90, 0x1FA0)
       for offset in range(8)},
    0x1FB3: 0x1FBC,
    0x1FC3: 0x1FCC,
    0x1FF3: 0x1FFC,
}  # fmt: skip
"""Greek letters with ypogegrammeni, whose Dart upper case is the title-case
form (Python's full mapping gives two characters)."""


_LONE_SURROGATE: Final = re.compile("[\ud800-\udfff]")


def join_surrogates(text: str) -> str:
    """``text`` with adjacent high and low surrogate code points joined into
    the astral character a Dart (UTF-16) string already is: a page can spell
    an emoji as two numeric references, ``&#xD83D;&#xDE00;``."""
    if _LONE_SURROGATE.search(text) is None:
        return text
    return from_utf16_units(utf16_units(text))


def scrub_lone_surrogates(text: str) -> str:
    """``text`` with each remaining lone surrogate replaced by U+FFFD.

    Dart strings may hold one, and so may a page (``&#xD83D;``) or a pasted
    JSON body, but a Python ``str`` holding one cannot be encoded as UTF-8
    nor held by a wire model, so it is replaced before a dish is built.
    """
    return _LONE_SURROGATE.sub("\ufffd", join_surrogates(text))


def dart_iso8601(moment: datetime) -> str:
    """``DateTime.toIso8601String()``.

    An aware ``moment`` is a UTC ``DateTime`` (converted, suffixed ``Z``); a
    naive one is a local ``DateTime`` (no suffix). Milliseconds are always
    written, microseconds only when non-zero.
    """
    aware = moment.tzinfo is not None
    if aware:
        moment = moment.astimezone(UTC)
    millis, micros = divmod(moment.microsecond, 1000)
    text = (
        f"{moment.year:04d}-{moment.month:02d}-{moment.day:02d}"
        f"T{moment.hour:02d}:{moment.minute:02d}:{moment.second:02d}.{millis:03d}"
    )
    if micros:
        text += f"{micros:03d}"
    return text + ("Z" if aware else "")


# --- the paste reader ---------------------------------------------------------

_UNCATEGORISED_ID: Final = "pasted"
_CURRENCY: Final = "ILS"
_DEFAULT_UNCATEGORISED_NAME: Final = "Pasted menu"

_LINE_BREAK: Final = re.compile(r"\r\n|\r|\n")
_WHITESPACE: Final = re.compile(f"{WS}+")
_DIGIT: Final = re.compile("[0-9]")
_MIN_PRICED_LINES: Final = 3

CURRENCY_SOURCE: Final = (
    "(?:₪|NIS|ILS|ש[\\x22״׳'”“]?ח|שקלים|שקל|shekels?|shkalim|sheqalim)"
)
"""``priceCurrencySource``, verbatim (it holds no ``\\s``, ``\\d`` or ``$``);
``ש”ח`` with a typographic quote counts (#717)."""

PRICE_TRAILER_SOURCE: Final = (
    r"(?:[\u00A9\u00AE\u203C\u2049\u2122\u2139\u2190-\u21FF\u2300-\u23FF"
    r"\u25A0-\u27BF\u2900-\u297F\u2B00-\u2BFF\u3030\u303D\u3297\u3299"
    r"\u200D\u20E3\uFE0E\uFE0F]|[\U0001F000-\U0001FBFF])"
)
"""``pastedPriceTrailerSource`` (#697): one emoji or pictograph a price may
be followed by. Dart's pattern is not a unicode one, so it spells the
supplementary-plane emoji as a surrogate pair (:data:`DART_PICTOGRAPH_PAIR`);
a Python ``str`` holds each as one code point."""

DART_PICTOGRAPH_PAIR: Final = r"[\uD83C-\uD83E][\uDC00-\uDFFF]"
"""How ``pastedPriceTrailerSource`` spells U+1F000 to U+1FBFF."""

PRICE_SUFFIX_SOURCE: Final = (
    rf"(?:^|(?<!{WS}){WS}+|(?<!{WS})(?<![-–—:.…|]){WS}*[-–—:.…|]+{WS}*)"
    rf"(?:(?:מחיר|price){WS}*:?{WS}*)?(?:\({WS}*)?"
    rf"(?:{CURRENCY_SOURCE}{WS}*)?(?<![0-9]:)[0-9]+(?:[.,][0-9]{{1,2}})?(?:[.,]-)?"
    rf"(?:{WS}*/{WS}*[0-9]+(?:[.,][0-9]{{1,2}})?)*(?:{WS}*{CURRENCY_SOURCE})?"
    rf"(?:{WS}*\))?(?:{WS}*{PRICE_TRAILER_SOURCE})*{WS}*\Z"
)
"""``pastedPriceSuffix`` with Dart's ``\\s``, ``\\d`` and ``$`` spelled out.
A number straight after a digit and a ``:`` is a clock time's minutes, not
a price (R5)."""

_PRICE_SUFFIX: Final = re.compile(PRICE_SUFFIX_SOURCE, re.IGNORECASE | re.ASCII)

QUANTITY_UNIT_SOURCE: Final = (
    "g|gr|grams?|kg|ml|cl|oz|cm|inch|pcs|pieces|people|persons?|years?|yo|"
    "months?|weeks?|days?|hours?|minutes?|min|"
    'ג|גר|גרם|גרמים|יח|יחידה|יחידות|מ"ל|מ״ל|ק"ג|ק״ג|ס"מ|ס״מ|ליטר|שנה|שנים|'
    "אחוז|%|מנות|סועדים|איש|חודש|חודשים|שבוע|שבועות|יום|ימים|שעה|שעות|דקה|"
    "דקות"
)
"""``pastedQuantityUnitSource``, verbatim (R5)."""

INLINE_PRICE_SOURCE: Final = (
    rf"(?<={NOT_WS}){WS}+(?:{CURRENCY_SOURCE}{WS}*)?"
    rf"[0-9]{{2,3}}(?:[.,][0-9]{{1,2}})?(?![0-9./]|,[0-9])"
    rf"(?:{WS}*{CURRENCY_SOURCE})?(?:{WS}*(?:[-–—:|]+|,(?![0-9])){WS}*|{WS}+)"
    rf"(?!(?:{QUANTITY_UNIT_SOURCE})(?:{WS}|[.,)\x27"
    '"'
    rf"״׳]|\Z))(?={NOT_WS})"
)
"""``pastedInlinePrice`` (R5) with Dart's ``\\s``, ``\\S``, ``\\d`` and
``$`` spelled out: a price in a line's middle, before the dish's
description."""

_INLINE_PRICE: Final = re.compile(INLINE_PRICE_SOURCE, re.IGNORECASE | re.ASCII)
_PRICE_PREFIX: Final = re.compile(
    rf"^(?:{CURRENCY_SOURCE}{WS}*[0-9]+(?:[.,][0-9]{{1,2}})?"
    rf"|[0-9]{{2,}}(?:[.,][0-9]{{1,2}})?(?:{WS}*{CURRENCY_SOURCE})?)"
    rf"(?:{WS}*[-–—:.…|]+{WS}*|{WS}+)"
    r'(?!(?:g|gr|grams?|kg|ml|cl|oz|pcs|pieces|ג|גר|גרם|יח|יחידות|מ"ל|ק"ג)'
    rf"(?:{WS}|[.,)]|\Z))"
    rf"(?={NOT_WS})",
    re.IGNORECASE | re.ASCII,
)
"""``pastedPricePrefix``."""
_SIZED_PRICE: Final = re.compile(
    rf"(?<!{WS}){WS}+[0-9]{{2,}}(?:[.,][0-9]{{1,2}})?"
    rf"(?:{WS}*{CURRENCY_SOURCE})?(?={WS}*/)",
    re.IGNORECASE | re.ASCII,
)
"""``pastedSizedPrice``."""
_CHAT_PREFIX: Final = re.compile(
    rf"^[‎‏]*(?:\[[0-9]{{1,4}}[./-][0-9]{{1,2}}[./-][0-9]{{1,4}},?{WS}+"
    rf"[0-9]{{1,2}}:[0-9]{{2}}(?::[0-9]{{2}})?(?:{WS}*[AaPp]\.?[Mm]\.?)?\]{WS}*"
    rf"|[0-9]{{1,4}}[./-][0-9]{{1,2}}[./-][0-9]{{1,4}},?{WS}+[0-9]{{1,2}}:[0-9]{{2}}"
    rf"(?::[0-9]{{2}})?(?:{WS}*[AaPp]\.?[Mm]\.?)?{WS}+[-–]{WS}+)"
    rf"[^:\[\]]{{1,60}}?:{WS}*"
)
"""``pastedChatPrefix``."""
_SPACE: Final = re.compile(WS)
_LATIN_CAPITAL: Final = re.compile("[A-Z]")
_DASH_BULLET: Final = re.compile(f"^[-–—]+{WS}*")
_NUMBER_BULLET: Final = re.compile(f"^[0-9]{{1,2}}[.)]{WS}+")
_EMPHASIS: Final = re.compile(
    rf"^(\*\*|__|[*_])([^*_{WS_CLASS}](?:[^*_]*[^*_{WS_CLASS}])?)\1\Z"
)
_INNER_DOUBLE_BOLD: Final = re.compile(
    rf"\*\*([^*{WS_CLASS}](?:[^*]*[^*{WS_CLASS}])?)\*\*"
)
_INNER_BOLD: Final = re.compile(rf"\*([^*{WS_CLASS}](?:[^*]*[^*{WS_CLASS}])?)\*")
_HTML_TAG: Final = re.compile(rf"</?[A-Za-z][A-Za-z0-9]*(?:{WS}[^<>]*|/)?>")
_HTML_CODE: Final = re.compile(
    rf"<(script|style)(?:{WS}[^<>]*)?>"
    rf"(?:[^<]|<(?!/?(?:script|style)))*</\1{WS}*>",
    re.IGNORECASE | re.ASCII,
)
"""Dart's ``caseSensitive: false`` folds ASCII letters only, hence
``re.ASCII`` (the pattern spells ``\\s`` out, so the flag changes nothing
else). The body may not hold another script or style tag, so each opening
tag's search stops at the next one: linear time on any line."""
_NOT_BULLETS: Final = "([\"'״׳“”„‘’«₪"
_MARKDOWN_HEADING: Final = re.compile(f"^#{{1,6}}{WS}+")
"""Dart ``_markdownHeading``: ``#`` to ``######`` and a space (#612)."""
_MARKDOWN_CLOSING: Final = re.compile(rf"{WS}+#+\Z")
"""Dart ``_markdownClosing``: the closing run of a ``# heading #``."""

_BULLET_NONE: Final = 0
_BULLET_DASH: Final = 1
_BULLET_OTHER: Final = 2
_BULLET_SYMBOL: Final = 3


@dataclass(frozen=True, slots=True)
class _Line:
    """One pasted line after cleaning (Dart ``_Line``). ``note`` is the
    notice a priced dish line carries after its name (#629), which becomes
    the dish's description."""

    text: str
    priced: bool
    bullet: int
    emphasised: bool
    notice: bool
    note: str = ""

    @property
    def whole(self) -> str:
        """Dart ``whole``: ``text`` and ``note`` together."""
        return f"{self.text} {self.note}" if self.note else self.text


_DIRECTION_MARKS: Final = re.compile("[\u200e\u200f\u202a-\u202e\u2066-\u2069]")
"""Dart ``_directionMarks`` (#630): the invisible marks that set a line's
direction, removed before a line is read."""
_COLUMN_GAP: Final = re.compile("[ \t]*(?:\t| {2})[ \t]*")
"""Dart ``_columnGap`` (#630): a tab, or two spaces or more."""
_CLAUSE_START: Final = re.compile(" [-–—] |, ?| ?\\(|\\. ")
"""Dart ``_clauseStart`` (#629)."""
_CLAUSE_MARKS: Final = re.compile(f"^[-–—,.{WS_CLASS}]+")
"""Dart ``_clauseMarks``."""
_HEADING_CLOSERS: Final = ")]}\"'״׳”’»"
"""Dart ``_headingClosers`` (#630)."""


def _columns(line: str) -> list[str]:
    """Dart ``_columns`` (#630): ``line`` split into the priced dishes it
    holds side by side."""
    parts: list[str] = []
    rest = line
    while True:
        cut = None
        for gap in _COLUMN_GAP.finditer(rest):
            if _is_priced_dish(rest[: gap.start()]) and _is_priced_dish(
                rest[gap.end() :]
            ):
                cut = gap
                break
        if cut is None:
            break
        parts.append(rest[: cut.start()])
        rest = rest[cut.end() :]
    parts.append(rest)
    return parts


def _is_priced_dish(text: str) -> bool:
    """Dart ``_isPricedDish``: ``text`` ends in a price, with a letter
    before it."""
    price = _PRICE_SUFFIX.search(text)
    return price is not None and has_letter(text[: price.start()])


def _starts_serving(text: str) -> bool:
    """Dart ``_startsServing`` (#629)."""
    key = normalise(text)
    return any(key == word or key.startswith(f"{word} ") for word in _serving_words())


@cache
def _serving_words() -> tuple[str, ...]:
    return tuple(normalise(word) for word in vocabulary().pasted.serving_line_words)


def _split_notice(text: str) -> tuple[str, str] | None:
    """Dart ``_splitNotice`` (#629): a priced line holding a notice's words,
    split into the dish's name and the notice after it, or ``None``."""
    for start in reversed(list(_CLAUSE_START.finditer(text))):
        name = dart_trim(text[: start.start()])
        rest = dart_trim(text[start.start() :])
        if not rest.startswith("("):
            rest = _CLAUSE_MARKS.sub("", rest, count=1)
        if not has_letter(name) or is_notice_line(name):
            continue
        if rest and is_notice_line(rest):
            return name, rest
    return None


_QUANTITY: Final = regex.compile(
    rf"[0-9]+{WS}*(?:{QUANTITY_UNIT_SOURCE})(?![\p{{L}}0-9])"
)
"""A weight or a count that says how much of a dish there is (#928)."""


def _split_inline_price(text: str) -> tuple[str, str] | None:
    """Dart ``_splitInlinePrice`` (R5): a line with no price at either end,
    split at a price in its middle into the dish's name and the words after
    it, or ``None``. The words must start with two letters, ``(``, or a
    weight or a count (``300 גרם``, #928)."""
    for price in _INLINE_PRICE.finditer(text):
        name = dart_trim(text[: price.start()])
        rest = dart_trim(text[price.end() :])
        describes = (
            rest.startswith("(")
            or (len(rest) >= 2 and _is_letter(rest[0]) and _is_letter(rest[1]))
            or _QUANTITY.match(rest) is not None
        )
        if has_letter(name) and describes:
            return name, rest
    return None


def _heading_name(name: str) -> str:
    """Dart ``_headingName`` (#630): a heading without the runs of symbols
    it starts and ends with; whole when nothing would be left."""
    start = 0
    while start < len(name) and _is_bullet_char(name[start]):
        start += 1
    end = len(name)
    while end > start and _is_trailing_mark(name[end - 1]):
        end -= 1
    trimmed = dart_trim(name[start:end])
    return trimmed if has_letter_or_digit(trimmed) else name


def _is_trailing_mark(char: str) -> bool:
    """Dart ``_isTrailingMark``."""
    return (
        not has_letter_or_digit(char)
        and _SPACE.fullmatch(char) is None
        and char not in _HEADING_CLOSERS
    )


def _unwrap_mixed(text: str) -> str | None:
    """Dart ``_unwrappedMixed`` (#630): ``text`` without the mixed runs of
    wrap marks it starts and ends with (``-= ילדים =-``), or ``None``."""
    pasted = vocabulary().pasted
    marks = pasted.heading_wrap_marks
    start = 0
    while start < len(text) and text[start] in marks:
        start += 1
    end = len(text)
    while end > start and text[end - 1] in marks:
        end -= 1
    if start < 2 or len(text) - end < 2:
        return None
    leading = set(text[:start])
    trailing = set(text[end:])
    if len(leading) < 2 or leading != trailing:
        return None
    inner = dart_trim(text[start:end])
    if (
        any(char in leading for char in inner)
        or not has_letter_or_digit(inner)
        or len(_WHITESPACE.split(inner)) > pasted.pasted_header_max_words
    ):
        return None
    return inner


def parse(
    text: str,
    *,
    now: datetime | str,
    uncategorised_name: str = _DEFAULT_UNCATEGORISED_NAME,
) -> Menu | None:
    """``TextMenuSource.parse``: the menu ``text`` describes, stamped ``now``
    (a ``datetime``, written as Dart's ``toIso8601String``, or the ready
    string), or ``None`` when it holds no dish.

    Dishes before any header go into a category named ``uncategorised_name``
    (which must be non-empty, as every wire name is). The menu's ref is
    ``scan/<fingerprint hex>``, so pasting the same dishes again is the same
    cache entry.
    """
    fetched_at = now if isinstance(now, str) else dart_iso8601(now)
    max_dishes = vocabulary().caps.max_analysed_dishes
    lines = [
        column
        for raw in _LINE_BREAK.split(scrub_lone_surrogates(text))
        for column in _columns(dart_trim(_DIRECTION_MARKS.sub("", raw)))
    ]
    blank_rule_on = _has_adjacent_lines(lines)
    every = [_read(line) for line in lines]
    parts = _parts_by_own_prices(lines, every)
    for index, part in parts.items():
        line = every[index]
        assert line is not None
        every[index] = replace(
            line, notice=False, priced=line.priced or part == _PART_NAME
        )
    if _is_one_word(every):
        return None
    # A serving sentence straight under a priced dish describes it, even
    # with a notice's words in it (#629).
    for index in range(1, len(every)):
        line = every[index]
        above = every[index - 1]
        if (
            line is not None
            and line.notice
            and above is not None
            and above.priced
            and not above.notice
            and _starts_serving(line.text)
        ):
            every[index] = replace(line, notice=False)
    # What the rules read (#620): a notice line is no dish, description or
    # header, so the lines around it are read as if it were not there.
    read = [None if line is not None and line.notice else line for line in every]
    priced_count = sum(1 for line in read if line is not None and line.priced)
    unpriced_count = sum(
        1
        for line in read
        if line is not None and not line.priced and not line.text.endswith(":")
    )
    priced_paste = (
        priced_count >= _MIN_PRICED_LINES and priced_count * 2 >= unpriced_count
    )
    symbols_head = priced_paste and _symbols_head(read)
    lists_bare = priced_paste and _lists_bare(read)
    describes_on_one_line = priced_paste and _describes_on_one_line(read)
    groups_are_dishes = (
        not priced_paste and blank_rule_on and _groups_are_dishes(lines, read)
    )
    max_words = vocabulary().pasted.pasted_header_max_words

    categories: list[MenuCategory] = []
    category_id = _UNCATEGORISED_ID
    category_name = uncategorised_name
    dishes: list[Dish] = []
    header_count = 0
    dish_count = 0
    # The dishes that are not notices: with none, no dish (#630).
    orderable = 0
    can_continue = False
    dish_line: _Line | None = None
    # The last header, while nothing stands under it.
    empty_header: str | None = None

    def keep_empty_header() -> None:
        """A header with nothing under it goes back to the dishes before it."""
        nonlocal empty_header, dish_count
        header = empty_header
        empty_header = None
        if header is None or is_section_name(header) or dish_count >= max_dishes:
            return
        dish_count += 1
        dish = Dish(
            id=f"p{dish_count}",
            name=header,
            description="",
            price=0.0,
            options=[],
            unsure=True,
        )
        if not categories:
            categories.append(
                MenuCategory(
                    id=_UNCATEGORISED_ID, name=uncategorised_name, dishes=[dish]
                )
            )
            return
        last = categories.pop()
        categories.append(
            MenuCategory(id=last.id, name=last.name, dishes=[*last.dishes, dish])
        )

    def start_category(name: str) -> None:
        nonlocal category_id, category_name, dishes, header_count, can_continue
        nonlocal empty_header
        keep_empty_header()
        if dishes:
            categories.append(
                MenuCategory(id=category_id, name=category_name, dishes=dishes)
            )
            dishes = []
        header_count += 1
        category_id = f"{_UNCATEGORISED_ID}-{header_count}"
        category_name = _heading_name(name)
        empty_header = category_name
        can_continue = False

    def describe(part: str) -> None:
        last = dishes.pop()
        dishes.append(
            Dish(
                id=last.id,
                name=last.name,
                description=part
                if not last.description
                else f"{last.description} {part}",
                price=0.0,
                options=[],
                unsure=last.unsure,
            )
        )

    def add_dish(line: _Line, *, unsure: bool = False) -> None:
        nonlocal empty_header, dish_count, can_continue, dish_line
        empty_header = None
        dish_count += 1
        dishes.append(
            Dish(
                id=f"p{dish_count}",
                name=line.text,
                description=line.note,
                price=0.0,
                options=[],
                unsure=unsure,
            )
        )
        can_continue = True
        dish_line = line

    for index, raw in enumerate(lines):
        if not raw:
            can_continue = False
            continue
        if dish_count >= max_dishes:
            break

        line = every[index]
        if line is None:
            continue
        cleaned = line.text

        role = parts.get(index)
        if role == _PART_NAME:
            orderable += 1
            add_dish(line)
            continue
        if role == _PART_DESCRIPTION and dishes:
            describe(line.whole)
            continue

        if cleaned.endswith(":"):
            name = dart_trim(cleaned[:-1])
            if name:
                start_category(name)
                continue
        if line.notice:
            # A dish of this section, which ``dish_kind_of`` reads as a
            # notice by the same test. A line may join it as any dish.
            add_dish(line)
            continue
        if line.emphasised and not line.priced:
            start_category(cleaned)
            continue
        may_head = _may_head(read, index)
        if (
            may_head
            and not line.priced
            and (is_section_name(cleaned) or _heads_its_dishes(cleaned, read, index))
        ):
            start_category(cleaned)
            continue

        above = dish_line
        if groups_are_dishes and can_continue and above is not None and not line.priced:
            describe(line.whole)
            continue
        if (
            can_continue
            and above is not None
            and above.priced
            and not line.priced
            and _starts_serving(cleaned)
        ):
            describe(line.whole)
            continue
        if can_continue and above is not None and _continues(line, above):
            describe(line.whole)
            continue

        if (
            symbols_head
            and not line.priced
            and line.bullet == _BULLET_SYMBOL
            and may_head
            and _is_header_shaped(cleaned)
            and _next_is_priced(read, index)
        ):
            start_category(cleaned)
            continue

        if priced_paste and not line.priced and line.bullet == _BULLET_NONE:
            short = (
                not _DIGIT.search(cleaned)
                and len(_WHITESPACE.split(cleaned)) <= max_words
            )
            if can_continue and above is not None and above.priced:
                heads_next = (
                    _is_header_shaped(cleaned)
                    and _next_is_priced(read, index)
                    and (
                        lists_bare
                        or (describes_on_one_line and bool(dishes[-1].description))
                    )
                )
                if (short and _is_capitals_only(cleaned)) or heads_next:
                    start_category(cleaned)
                else:
                    describe(cleaned)
                continue
            if short and _next_is_priced(read, index):
                start_category(cleaned)
                continue

        # A line that carried a price is a dish, never a header (#696).
        if (
            blank_rule_on
            and not groups_are_dishes
            and not line.priced
            and _is_short_header(cleaned, lines, index)
        ):
            start_category(cleaned)
            continue

        orderable += 1
        add_dish(
            line,
            unsure=(
                groups_are_dishes
                and _is_short_header(cleaned, lines, index)
                and _group_follows(lines, index)
            ),
        )

    keep_empty_header()
    if dishes:
        categories.append(
            MenuCategory(id=category_id, name=category_name, dishes=dishes)
        )
    if not categories or orderable == 0:
        return None

    provisional = Menu(
        venue_ref=VenueRef(source="scan", platform_id="pending"),
        currency=_CURRENCY,
        fetched_at=fetched_at,
        categories=categories,
    )
    return Menu(
        venue_ref=scan_ref(provisional),
        currency=_CURRENCY,
        fetched_at=fetched_at,
        categories=categories,
    )


_PART_NAME: Final = "name"
_PART_DESCRIPTION: Final = "description"

_CURRENCY_SIGN: Final = re.compile(CURRENCY_SOURCE, re.IGNORECASE | re.ASCII)
_BARE_PRICE: Final = re.compile("(?<![0-9])[0-9]{2,3}(?![0-9])")


def _is_own_price(line: str) -> bool:
    """Dart ``_isOwnPrice`` (#927): ``line`` is a price and nothing else, a
    bare number only when it has two or three digits."""
    text = dart_trim(line.replace("*", ""))
    price = _PRICE_SUFFIX.search(text)
    return (
        price is not None
        and not has_letter_or_digit(text[: price.start()] + text[price.end() :])
        and (
            _CURRENCY_SIGN.search(text) is not None
            or _BARE_PRICE.search(text) is not None
        )
    )


def _parts_by_own_prices(lines: list[str], every: list[_Line | None]) -> dict[int, str]:
    """Dart ``_partsByOwnPrices`` (#927): what each line is of the dish that
    a price on its own line marks, by the line's index; nothing unless more
    prices stand alone than inside a line."""
    own = [
        index
        for index, line in enumerate(lines)
        if every[index] is None and line and _is_own_price(line)
    ]
    inline = sum(1 for line in every if line is not None and line.priced)
    if len(own) <= inline:
        return {}
    is_own = set(own)
    parts: dict[int, str] = {}

    def between(start: int, end: int) -> list[int]:
        """The unpriced lines from ``start`` up to ``end``, after the last
        priced one."""
        found: list[int] = []
        for index in range(start, end):
            line = every[index]
            if line is None:
                continue
            if line.priced:
                found.clear()
            elif not line.notice or _starts_serving(line.text):
                found.append(index)
        return found

    def name_first(found: list[int]) -> None:
        """The first line that is no heading is the name, the rest describe
        it."""
        start = 0
        while start < len(found) - 1 and _heads_own_price(every, found[start]):
            start += 1
        for place in range(start, len(found)):
            if place > start and _heads_own_price(every, found[place]):
                break
            parts[found[place]] = _PART_NAME if place == start else _PART_DESCRIPTION

    def describe_with(found: list[int]) -> None:
        for index in found:
            if _heads_own_price(every, index):
                break
            parts[index] = _PART_DESCRIPTION

    def prices_in(start: int, end: int) -> list[int]:
        return [index for index in range(start, end) if index in is_own]

    groups = _groups(lines)
    texts = 0
    priced = 0
    whole = True
    for start, end in groups:
        prices = len(prices_in(start, end))
        found = bool(between(start, end))
        if prices == 0:
            texts += found
            continue
        priced += 1
        if prices > 1 or not found:
            whole = False
    if whole and (priced == 1 or texts < priced):
        for start, end in groups:
            in_group = prices_in(start, end)
            if not in_group:
                continue
            above = between(start, in_group[0])
            below = between(in_group[0] + 1, end)
            name_first(above or below)
            # One price in all does not say whether the line under it
            # describes the dish or is the next one.
            if (
                above
                and below
                and (priced > 1 or _describes_dish(_text(every, below[0])))
            ):
                describe_with(below)
        return parts

    runs = [between(0, own[0])]
    runs += [
        between(price + 1, own[place + 1] if place + 1 < len(own) else len(lines))
        for place, price in enumerate(own)
    ]
    if not runs[0]:
        for run in runs[1:]:
            name_first(run)
    elif _describes_after_price(every, runs):
        for place, run in enumerate(runs):
            if not run:
                continue
            if place == len(runs) - 1:
                describe_with(run)
                continue
            if place > 0:
                describe_with(run[:-1])
            parts[run[-1]] = _PART_NAME
    else:
        for run in runs[:-1]:
            name_first(run)
    return parts


def _text(every: list[_Line | None], index: int) -> str:
    """The text of line ``index``, which was read."""
    line = every[index]
    assert line is not None
    return line.text


def _describes_after_price(every: list[_Line | None], runs: list[list[int]]) -> bool:
    """Dart ``_describesAfterPrice`` (#927): whether the lines before,
    between and after the prices read name, price, description, rather than
    name, description, price."""

    def describes(index: int) -> bool:
        return _describes_dish(_text(every, index))

    inner = runs[1:-1]
    last = runs[-1]
    score = 0
    if last and (describes(last[0]) or any(len(run) > 1 for run in inner)):
        score += 1
    if sum(1 for index in runs[0] if not _heads_own_price(every, index)) > 1:
        score -= 1
    for run in inner:
        if len(run) < 2:
            continue
        score += describes(run[0])
        score -= describes(run[-1])
    return score > 0


def _describes_dish(text: str) -> bool:
    """Dart ``_describesDish``: whether ``text`` reads as what is in a dish,
    not as a name: a serving sentence, a list, or more words than a name."""
    return (
        _starts_serving(text)
        or "," in text
        or len(_WHITESPACE.split(text)) > vocabulary().pasted.pasted_header_max_words
    )


def _heads_own_price(every: list[_Line | None], index: int) -> bool:
    """Dart ``_headsOwnPrice``: whether line ``index`` says itself that it is
    a heading (``דגים:``, ``Starters``)."""
    text = _text(every, index)
    return (
        text.endswith(":")
        or is_section_name(text)
        or _heads_its_dishes(text, every, index)
    )


def _groups(lines: list[str]) -> list[tuple[int, int]]:
    """Dart ``_groups``: the runs of ``lines`` with no blank line in them, as
    the first index and the one after the last."""
    groups: list[tuple[int, int]] = []
    start = 0
    for index in range(len(lines) + 1):
        if index < len(lines) and lines[index]:
            continue
        if index > start:
            groups.append((start, index))
        start = index + 1
    return groups


def _groups_are_dishes(lines: list[str], read: list[_Line | None]) -> bool:
    """Dart ``_groupsAreDishes`` (#928): whether every group of lines in a
    paste without prices is one dish and what describes it."""
    described = 0
    for start, end in _groups(lines):
        if end - start < 2:
            continue
        name = read[start]
        if (
            name is None
            or name.emphasised
            or name.bullet != _BULLET_NONE
            or not _is_header_shaped(name.text)
            or _heads_own_price(read, start)
        ):
            return False
        for index in range(start + 1, end):
            line = read[index]
            if line is None or line.priced:
                return False
            lists = (
                end - start == 2
                and line.bullet == _BULLET_NONE
                and _describes_dish(line.text)
            )
            if not (lists or _continues(line, name) or _starts_serving(line.text)):
                return False
        described += 1
    return described > 0


def _group_follows(lines: list[str], index: int) -> bool:
    """Dart ``_groupFollows``: whether the next group after the lone line
    ``index`` holds two lines or more."""
    for later in range(index + 1, len(lines)):
        if lines[later]:
            return later + 1 < len(lines) and bool(lines[later + 1])
    return False


def _has_adjacent_lines(lines: list[str]) -> bool:
    """Whether two non-blank lines sit next to each other."""
    return any(lines[index] and lines[index - 1] for index in range(1, len(lines)))


def _is_short_header(cleaned: str, lines: list[str], index: int) -> bool:
    """Whether ``cleaned`` (line ``index``, price-free) is short, digit-free,
    alone in its line group and followed by a blank line and then more text."""
    if _DIGIT.search(cleaned):
        return False
    if index > 0 and lines[index - 1]:
        return False
    max_words = vocabulary().pasted.pasted_header_max_words
    if len(_WHITESPACE.split(cleaned)) > max_words:
        return False
    follower = index + 1
    if follower >= len(lines) or lines[follower]:
        return False
    return any(lines[later] for later in range(follower + 1, len(lines)))


def _read(raw: str) -> _Line | None:
    """``raw``, a trimmed line, cleaned (Dart ``_read``), or ``None`` when
    nothing but punctuation is left of it."""
    text = _CHAT_PREFIX.sub("", raw, count=1)
    if _HTML_TAG.search(text) is not None:
        text = _HTML_CODE.sub(" ", text)
        text = _HTML_TAG.sub(" ", text)
        text = dart_trim(_WHITESPACE.sub(" ", text))
    if holds_phone_number(text):
        # A way to reach the restaurant (#631): a notice, digits and all.
        return _Line(
            text=text, priced=False, bullet=_BULLET_NONE, emphasised=False, notice=True
        )
    emphasised = False
    unwrapped = unwrap_heading(text)
    if unwrapped is None:
        unwrapped = _unwrap_mixed(text)
    if unwrapped is not None:
        text = unwrapped
        emphasised = True
    marker = _MARKDOWN_HEADING.match(text)
    if marker is not None:
        text = _MARKDOWN_CLOSING.sub("", text[marker.end() :], count=1)
        emphasised = True
    emphasis = _EMPHASIS.search(text)
    if emphasis is not None:
        text = emphasis.group(2)
        emphasised = True
    text = _INNER_DOUBLE_BOLD.sub(lambda match: match.group(1), text)
    text = _INNER_BOLD.sub(lambda match: match.group(1), text)
    bullet = _BULLET_NONE
    dash = _DASH_BULLET.match(text)
    number = _NUMBER_BULLET.match(text) if dash is None else None
    if dash is not None:
        text = text[dash.end() :]
        bullet = _BULLET_DASH
    elif number is not None:
        text = text[number.end() :]
        bullet = _BULLET_OTHER
    else:
        start = 0
        while start < len(text) and _is_bullet_char(text[start]):
            start += 1
        if start > 0:
            # An asterisk marks a footnote or a list item, never a heading's
            # own emoji (#612).
            bullet = _BULLET_OTHER if "*" in text[:start] else _BULLET_SYMBOL
            text = dart_trim(text[start:])
    if holds_venue_details(text):
        # When the restaurant is open, or where it is (R5): a notice, and
        # its last digits are no price.
        return _Line(
            text=dart_trim(text),
            priced=False,
            bullet=bullet,
            emphasised=emphasised,
            notice=True,
        )
    without_suffix = dart_trim(_PRICE_SUFFIX.sub("", text, count=1))
    without_prefix = _PRICE_PREFIX.sub("", without_suffix, count=1)
    cleaned = dart_trim(_SIZED_PRICE.sub("", without_prefix))
    if not has_letter_or_digit(cleaned):
        return None
    priced = without_suffix != dart_trim(text) or without_prefix != without_suffix
    notice = is_notice_line(cleaned)
    # A price in the middle of a line (R5): the words after it are the
    # dish's description.
    inline = None if priced or notice else _split_inline_price(cleaned)
    if inline is not None:
        priced = True
    # A line with a price of its own is a dish (#629): a notice it carries
    # after its name becomes its description.
    split = inline
    if split is None and notice and priced:
        split = _split_notice(cleaned)
    return _Line(
        text=cleaned if split is None else split[0],
        priced=priced,
        bullet=bullet,
        emphasised=emphasised,
        notice=notice and split is None,
        note="" if split is None else split[1],
    )


def unwrap_heading(text: str) -> str | None:
    """Dart ``_unwrapped`` (#621): ``text``, a trimmed line, without the
    run of one mark it starts and ends with (``== דגים ==``, ``--- תוספות
    ---``, ``*** שתייה ***``), or ``None`` when it is not wrapped: the mark
    is one of ``headingWrapMarks``, each run is at least
    ``headingWrapMinRun`` long (one for ``headingWrapSingleMarks``), and
    what is between them holds a letter or a digit, not the mark, and at
    most ``pastedHeaderMaxWords`` words (a sentence between stars is a line
    of the menu, not a heading). The scan structurers read their wrapped
    headings by it too."""
    if not text:
        return None
    pasted = vocabulary().pasted
    mark = text[0]
    if mark not in pasted.heading_wrap_marks:
        return None
    start = 0
    while start < len(text) and text[start] == mark:
        start += 1
    end = len(text)
    while end > start and text[end - 1] == mark:
        end -= 1
    min_run = (
        1 if mark in pasted.heading_wrap_single_marks else pasted.heading_wrap_min_run
    )
    if start < min_run or len(text) - end < min_run:
        return None
    inner = dart_trim(text[start:end])
    if (
        mark in inner
        or not has_letter_or_digit(inner)
        or len(_WHITESPACE.split(inner)) > pasted.pasted_header_max_words
    ):
        return None
    return inner


def _is_bullet_char(char: str) -> bool:
    """Whether ``char`` is part of a leading bullet."""
    return (
        not has_letter_or_digit(char)
        and _SPACE.fullmatch(char) is None
        and char not in _NOT_BULLETS
    )


def _continues(line: _Line, above: _Line) -> bool:
    """Whether ``line`` reads as the wrapped tail of the dish ``above`` made.
    A line with a price of its own never does (#630)."""
    if line.priced or line.bullet in (_BULLET_OTHER, _BULLET_SYMBOL):
        return False
    if line.bullet == _BULLET_DASH:
        return above.bullet == _BULLET_NONE
    if line.text.startswith("("):
        return True
    return starts_lowercase(line.text) and not starts_lowercase(above.text)


def _is_capitals_only(text: str) -> bool:
    """Whether ``text`` holds a Latin capital and no lowercase letter."""
    return _LATIN_CAPITAL.search(text) is not None and not any(
        _is_lowercase(char) for char in text
    )


def _is_header_shaped(text: str) -> bool:
    """Whether ``text`` could name a section (#576): at most
    ``pastedHeaderMaxWords`` words, no digit and no comma."""
    max_words = vocabulary().pasted.pasted_header_max_words
    return (
        _DIGIT.search(text) is None
        and "," not in text
        and len(_WHITESPACE.split(text)) <= max_words
    )


def _lists_bare(read: list[_Line | None]) -> bool:
    """Whether more priced lines are followed straight by another priced line
    than by a description: a wrapped line, or an unpriced, unbulleted line
    that is not header-shaped (nor a ``:`` or emphasised header; #576)."""
    bare = 0
    described = 0
    for line, follower in zip(read, read[1:], strict=False):
        if line is None or follower is None or not line.priced:
            continue
        if follower.priced:
            bare += 1
        elif _continues(follower, line) or (
            follower.bullet == _BULLET_NONE
            and not follower.emphasised
            and not follower.text.endswith(":")
            and not _is_header_shaped(follower.text)
        ):
            described += 1
    return bare > described


def _describes_on_one_line(read: list[_Line | None]) -> bool:
    """Whether a priced line, then an unpriced one, is followed by the next
    priced line at least as often as by a header-shaped line and then a
    priced one (#576); otherwise those short lines are the wrapped ends of
    descriptions, which Hebrew has no lowercase to mark."""
    straight = 0
    trailing = 0
    for index in range(len(read) - 2):
        line, description, after = read[index], read[index + 1], read[index + 2]
        if line is None or description is None or after is None:
            continue
        if not line.priced or description.priced:
            continue
        if after.priced:
            straight += 1
        elif (
            index + 3 < len(read)
            and (following := read[index + 3]) is not None
            and following.priced
            and after.bullet == _BULLET_NONE
            and _is_header_shaped(after.text)
        ):
            trailing += 1
    return straight >= trailing


def _is_one_word(read: list[_Line | None]) -> bool:
    """Whether ``read`` holds one line, one word long and unpriced (#580)."""
    kept = [line for line in read if line is not None]
    return (
        len(kept) == 1
        and not kept[0].priced
        and _WHITESPACE.search(kept[0].text) is None
    )


@cache
def _section_names() -> tuple[frozenset[str], frozenset[str]]:
    """The normalised ``sectionNamesEn``/``He`` and ``menuTitleWords``."""
    pasted = vocabulary().pasted
    return (
        frozenset(
            normalise(name)
            for name in (*pasted.section_names_en, *pasted.section_names_he)
        ),
        frozenset(normalise(word) for word in pasted.menu_title_words),
    )


def is_section_name(text: str) -> bool:
    """Dart ``TextMenuSource._isSectionName`` (#612): whether ``text``, a
    line with no digit, is all of a section's name (``sectionNamesHe``:
    ``מנות ראשונות``, ``Starters``) once normalised, or a title of at most
    ``pastedHeaderMaxWords`` words whose first or last word is one of
    ``menuTitleWords`` (``תפריט פסח``, ``Kids menu``). The scan
    structurers read their headings by it too."""
    if _DIGIT.search(text) is not None:
        return False
    key = normalise(text)
    if not key:
        return False
    names, titles = _section_names()
    if key in names:
        return True
    words = key.split(" ")
    max_words = vocabulary().pasted.pasted_header_max_words
    return len(words) <= max_words and (words[0] in titles or words[-1] in titles)


@cache
def _section_names_by_dish() -> dict[str, str]:
    """The normalised ``sectionNamesByDishHe``."""
    names = vocabulary().pasted.section_names_by_dish_he
    return {normalise(name): normalise(dish) for name, dish in names.items()}


def heads_its_dishes(text: str, following: str, *, or_any: bool = False) -> bool:
    """Whether ``text`` is a plural section name that is also a dish's
    (``סלטים``) and ``following`` is one of its dishes, holding the singular
    as a word (``סלט יווני``); with ``or_any``, whatever ``following``
    is."""
    singular = _section_names_by_dish().get(normalise(text))
    if singular is None:
        return False
    return or_any or singular in normalise(following).split(" ")


def _next_read(read: list[_Line | None], index: int) -> _Line | None:
    """The next line after ``index`` that was read. It copies nothing, so a
    long paste is read in linear time."""
    for later in range(index + 1, len(read)):
        line = read[later]
        if line is not None:
            return line
    return None


def _heads_its_dishes(text: str, read: list[_Line | None], index: int) -> bool:
    """Dart ``_headsItsDishes`` (#621): whether ``text``, unpriced line
    ``index``, is a plural section name that is also a dish's (``סלטים``)
    and the next line read is one of its dishes, holding the singular as a
    word (``סלט יווני``). With no line after it, it is a dish."""
    later = _next_read(read, index)
    return later is not None and heads_its_dishes(text, later.text)


def _may_head(read: list[_Line | None], index: int) -> bool:
    """Dart ``_mayHead`` (#612): whether line ``index`` may be a section
    header: it has no bullet, or it starts with symbols and the next line
    read has no bullet. A dash or a number always marks a list item."""
    line = read[index]
    if line is None:
        return False
    if line.bullet == _BULLET_NONE:
        return True
    if line.bullet != _BULLET_SYMBOL:
        return False
    later = _next_read(read, index)
    return later is None or later.bullet == _BULLET_NONE


def _symbols_head(read: list[_Line | None]) -> bool:
    """Dart ``_symbolsHead`` (#612): whether the lines that start with
    symbols are unpriced more than twice as often as priced, so the
    symbols mark the paste's headings, not its dishes."""
    priced = 0
    unpriced = 0
    for line in read:
        if line is None or line.bullet != _BULLET_SYMBOL:
            continue
        if line.priced:
            priced += 1
        else:
            unpriced += 1
    return priced * 2 < unpriced


def _next_is_priced(read: list[_Line | None], index: int) -> bool:
    """Whether the next line after ``index`` that was read is priced."""
    later = _next_read(read, index)
    return later is not None and later.priced
