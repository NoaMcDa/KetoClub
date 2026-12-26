"""Which way up a photographed page is, when its file does not say (#931, D111).

A camera writes how a photograph is to be turned, and :mod:`app.reading.images`
follows it. A screenshot, an edited picture or one sent through a chat has lost
that mark. Tesseract then reads a page that lies on its side, or upside down, as
words that are not there. Its own words show it, with nothing else run:

* **A page on its side** has words taller than they are wide
  (:func:`lies_sideways`): Tesseract finds the lines whichever way they run. Of
  the two sides it can read one, letters and all, but its boxes lie on their side
  and no layout can be made of them.
* **A page upside down** has words that lie as they should, and Tesseract is sure
  of few of them (:func:`read_poorly`).

So a page read well, the way it should lie, is never read twice. Any other is
turned and read again (:func:`turns_to_try`), and the reading with the most sure
words is kept.

Turns are counted in quarters, against the clock. Pure: no I/O, never raises.
"""

from collections.abc import Sequence
from dataclasses import replace
from typing import Final

import numpy as np

from app.reading.readable import MIN_SURE_WORDS, is_sure, lettered_words, sure_share
from app.reading.words import Word

GOOD_SHARE: Final = 0.5
"""A reading in which Tesseract was sure of this share of the words is of a page
the right way up: straight drawn pages gave 0.63 to 1.00, and upside down ones
0.09 to 0.38. A straight photograph under it costs one more reading."""

GOOD_SHARE_OF_FEW: Final = 0.8
"""The same for a page with under :data:`~app.reading.readable.MIN_SURE_WORDS`
sure words, where one lucky guess weighs much: four English dishes on their side
gave 3 sure words of 5."""

UPSIDE_DOWN_SHARE: Final = 0.4
"""A page that cannot be turned here (a WebP, which nothing on the server
decodes) and gave less than this is not to be believed: photographs that read
well gave 0.40 or more (:mod:`app.reading.readable`)."""

MIN_WORDS: Final = 3
"""With fewer words than this there is nothing to tell a direction by."""

_WIDE_WORD: Final = 3
"""A word of this many letters is wider than it is tall when it lies
straight."""


def lies_sideways(words: Sequence[Word]) -> bool:
    """Whether most of the longer ``words`` are taller than they are wide."""
    long = [word for word in words if len(word.text) >= _WIDE_WORD]
    tall = sum(word.y1 - word.y0 > word.x1 - word.x0 for word in long)
    return len(long) >= _WIDE_WORD and tall > len(long) / 2


def read_poorly(words: Sequence[Word]) -> bool:
    """Whether Tesseract was sure of too few of ``words`` for a page that lies as
    it should, and there are enough of them to say so."""
    if len(lettered_words(words)) < MIN_WORDS:
        return False
    few = sure_words(words) < MIN_SURE_WORDS
    return sure_share(words) < (GOOD_SHARE_OF_FEW if few else GOOD_SHARE)


def not_to_be_believed(words: Sequence[Word]) -> bool:
    """Whether ``words`` may be those of a page upside down, when nobody can turn
    it to see (:data:`UPSIDE_DOWN_SHARE`)."""
    return (
        len(lettered_words(words)) >= MIN_WORDS
        and sure_share(words) < UPSIDE_DOWN_SHARE
    )


def turns_to_try(words: Sequence[Word]) -> tuple[int, ...]:
    """The turns that may set right the page read as ``words``, the likeliest
    first; none for a page that was read as it should lie."""
    if lies_sideways(words):
        # On one side Tesseract reads the letters by itself. That side first,
        # when it was sure of them.
        return (3, 1) if read_poorly(words) else (1, 3)
    return (2,) if read_poorly(words) else ()


def sure_words(words: Sequence[Word]) -> int:
    """How many of ``words`` have letters that Tesseract was sure of."""
    return sum(map(is_sure, lettered_words(words)))


def turned_picture(pgm: bytes, quarters: int) -> bytes:
    """The grey picture ``pgm``, as :func:`app.reading.pdf.grey_image` writes
    it, turned by ``quarters``."""
    kind, size, depth, pixels = pgm.split(b"\n", 3)
    width, height = map(int, size.split())
    grey = np.frombuffer(pixels, dtype=np.uint8).reshape(height, width)
    turned = np.rot90(grey, quarters)
    header = b"%s\n%d %d\n%s\n" % (kind, turned.shape[1], turned.shape[0], depth)
    return header + turned.tobytes()


def stood_up(words: Sequence[Word], width: float) -> list[Word]:
    """``words``, which Tesseract read well on a page ``width`` wide that lies on
    its side, with their boxes where they are once it is turned by one quarter. A
    little worse than reading the turned page, and it costs nothing."""
    return [
        replace(
            word,
            x0=word.y0,
            y0=width - word.x1,
            x1=word.y1,
            y1=width - word.x0,
            size=word.x1 - word.x0,
        )
        for word in words
    ]
