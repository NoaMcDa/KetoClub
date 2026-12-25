"""Whether Tesseract struggled with a photographed page (D107).

Only such a page may go to a paid model, and only while ``FACTS_ENGINE`` sends
photographs. A page that was read well never leaves the server.

A page counts as well read only when every sign agrees; in doubt it struggled,
because the reader does not say when it is wrong:

* It found enough writing, in letters big enough (:mod:`app.reading.readable`).
* It was sure of :data:`WELL_READ_SHARE` of the words.
* It found :data:`WELL_READ_DISHES` dishes or more.
* No price stands without a name and no row is missing
  (:func:`app.reading.structure.doubtful_pages`).

**What this cannot catch** is a mistake Tesseract is sure of: a wrong word with
a high confidence, or a dish that leaves no trace. Such a page stays here, with
the mistake. Both numbers are guesses until they are measured on real photos.

Pure: no I/O, never raises.
"""

from typing import Final

from app.reading.readable import Readability, page_readability, sure_share
from app.reading.structure import DOUBT_MAX_WORDS, doubtful_pages
from app.reading.words import PageWords

WELL_READ_SHARE: Final = 0.85
"""The share of a page's words that Tesseract must be sure of. Clean pages of
the #505 units had at least this; it was not measured on phone photos."""

WELL_READ_DISHES: Final = 5
"""The fewest dishes of a page that was read well: a menu page rarely has
fewer."""


def struggled(page: PageWords | None, dishes: int) -> bool:
    """Whether Tesseract, which read ``page`` (``None``: it could not) and
    found ``dishes`` dishes on it, struggled with it."""
    if page is None:
        return True
    if page.styled:  # A PDF's own text: nothing was guessed.
        return False
    return (
        page_readability(page) is not Readability.READABLE
        or sure_share(page.words) < WELL_READ_SHARE
        or dishes < WELL_READ_DISHES
        or len(page.words) > DOUBT_MAX_WORDS
        or bool(doubtful_pages([page]))
    )
