"""Whether a photographed page was big enough to read (#565).

Tesseract writes gibberish on a photo it cannot read, and its words say how
sure it was. So the answer to a scan can say which pages to photograph again
(:func:`too_small_pages`, #588) and which hold no writing:

* ``readable``: enough words Tesseract was sure of, at a letter height a
  reader can work with.
* ``too_small``: the page is a small picture on which Tesseract was sure of
  few of its words, or its letters are only a few pixels tall. The app asks
  for the page to be photographed again, closer.
* ``no_text``: a picture big enough to read on which Tesseract was sure of
  almost nothing: a photo of food, a wall, a blurred page.

A page read from a PDF's text layer (``PageWords.styled``) is always
``readable``: no pixels were guessed at. Sizes are in the photograph's own
pixels (the words' units divided by :attr:`PageWords.scale`), so a small
photo scaled up before Tesseract read it is still judged as small.

How the numbers were chosen (2026-12-07, Tesseract 5.4 ``tessdata_fast``
through :class:`app.reading.reader.PageReader`, as served):

* The 14 units of #505, each read as a photo (the six PDF pages rendered at
  150 dpi), and copies of each shrunk to 0.6, 0.45, 0.35, 0.25 and 0.18 of
  its size: 84 pages. "Lettered words" below are words with a Hebrew or
  Latin letter; "sure" ones also have two characters or more and
  Tesseract's confidence of at least 60.
* Every unit at full size had a sure share of at least 0.85 when its short
  side was under 600 px (only the owner's PNG, 586 x 837: 427 of 504,
  median letter box 5.3 px). Units with a short side of 600 px or more had
  12 sure words or more (a fast-food price sign photo: 12 of 65, letters
  over 100 px) and a median letter box of 7.5 px or more.
* Shrunk copies whose reading had failed (a short side of 310 to 430 px for
  the PDF pages, 424 px for the synthetic phone photos, 352 px for the PNG)
  had a sure share between 0.07 and 0.31; those still read well, 0.40 and
  above.
* The owner's photos (checked locally, kept out of git): the two
  unreadable ones, 253 x 450 (2 sure words of 9) and 447 x 447 (39 of 138,
  0.28), are ``too_small``. So are two small photos on which Tesseract
  found 0 of 6 and 2 to 7 of 31 dishes (0.25, 0.24), where retaking is the
  right advice. Every other owner photo under 600 px read 0.36 or more.

The share threshold sits between 0.28 and 0.36, the closest pair; it is
measured on 23 owner photos and 84 pages, so treat it as a first setting.

Pure: no I/O, never raises.
"""

import re
import statistics
from collections.abc import Iterable, Sequence
from enum import StrEnum
from typing import Final

from app.reading.words import PageWords, Word

SMALL_PAGE_SIDE: Final = 600.0
"""A picture whose short side is under this many pixels is small: its
sure-word share decides (see the module docstring). Every #505 unit under
it read a share of 0.85."""

MIN_SURE_CONFIDENCE: Final = 60.0
"""Tesseract's confidence (0-100) from which a word counts as sure."""

MIN_SURE_WORDS: Final = 5
"""Fewer sure words than this: a small page is ``too_small``, a big one
``no_text``. The #505 unit with the fewest had 12."""

MIN_SURE_SHARE: Final = 0.32
"""A small page whose share of sure words among its lettered words is
under this is ``too_small``: 0.28 on the unreadable 447 x 447 photo, 0.36
on the worst small photo that still read."""

MIN_LETTER_PX: Final = 4.0
"""A page whose sure words' median box height is under this many pixels is
``too_small`` whatever its size. The #505 units' smallest was 5.3 px; the
failed shrunk copies went down to 3.3."""

MIN_BELIEVED_SHARE: Final = 0.5
"""A big page with under :data:`MIN_SURE_WORDS` sure words is still believed when
they are this share of its words."""


class Readability(StrEnum):
    """How well one page could be read."""

    READABLE = "readable"
    TOO_SMALL = "too_small"
    NO_TEXT = "no_text"


_LETTER: Final = re.compile("[A-Za-zא-ת]")


def readability(
    width: float, height: float, words: Sequence[Word], *, scale: float = 1.0
) -> Readability:
    """The answer for a picture of ``width`` x ``height`` (in the
    words' units) that Tesseract read as ``words``; ``scale`` is how many
    of those units make one pixel of the photograph (see the module
    docstring)."""
    factor = scale if scale > 0 else 1.0
    short_side = min(width, height) / factor
    lettered = lettered_words(words)
    sure = [word for word in lettered if is_sure(word)]
    if short_side < SMALL_PAGE_SIDE and (
        len(sure) < MIN_SURE_WORDS or len(sure) / len(lettered) < MIN_SURE_SHARE
    ):
        return Readability.TOO_SMALL
    if len(sure) < MIN_SURE_WORDS:
        return Readability.NO_TEXT
    letter_height = statistics.median(word.height for word in sure) / factor
    if letter_height < MIN_LETTER_PX:
        return Readability.TOO_SMALL
    return Readability.READABLE


def page_readability(page: PageWords) -> Readability:
    """:func:`readability` of ``page``; ``readable`` for a page read from
    a PDF's text layer."""
    if page.styled:
        return Readability.READABLE
    return readability(page.width, page.height, page.words, scale=page.scale)


def small_and_blank(page: PageWords) -> bool:
    """Whether ``page`` is a photograph on which Tesseract found no word at
    all and whose short side, in its own pixels, is under
    :data:`SMALL_PAGE_SIDE` (#614). Such a page is told it is too small to
    read, not that it holds no writing: under 600 px a menu's letters are
    too few pixels to read at all (the shrunk #505 copies failed from 430
    px down), and a lone 260 px photo of a grill menu gave no word. A page
    from a PDF's text layer, and a picture the reader could not measure
    (0 x 0), are not."""
    if page.styled or page.words or page.width <= 0 or page.height <= 0:
        return False
    factor = page.scale if page.scale > 0 else 1.0
    return min(page.width, page.height) / factor < SMALL_PAGE_SIDE


def too_small_pages(pages: Iterable[PageWords]) -> list[int]:
    """The scan page numbers, ascending and each once, of which some page
    read is ``too_small``."""
    return sorted(
        {page.page for page in pages if page_readability(page) is Readability.TOO_SMALL}
    )


def nothing_to_read(page: PageWords) -> bool:
    """Whether what Tesseract wrote for ``page`` is to be thrown away (#931): it
    is a ``no_text`` page, and Tesseract was sure of less than half of its few
    words. A board with three dishes, each read well, is kept."""
    return (
        page_readability(page) is Readability.NO_TEXT
        and sure_share(page.words) < MIN_BELIEVED_SHARE
    )


def sure_share(words: Iterable[Word]) -> float:
    """The share of the lettered words among ``words`` that Tesseract was sure
    of; 0.0 when there is none."""
    lettered = lettered_words(words)
    if not lettered:
        return 0.0
    return sum(map(is_sure, lettered)) / len(lettered)


def lettered_words(words: Iterable[Word]) -> list[Word]:
    """The ``words`` with a Hebrew or a Latin letter."""
    return [word for word in words if _LETTER.search(word.text)]


def is_sure(word: Word) -> bool:
    """Whether ``word`` counts as sure: two characters or more, and Tesseract's
    confidence of :data:`MIN_SURE_CONFIDENCE`."""
    return (
        word.confidence is not None
        and word.confidence >= MIN_SURE_CONFIDENCE
        and len(word.text) >= 2
    )
