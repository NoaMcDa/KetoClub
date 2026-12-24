"""Checking a model's copy of a photograph against Tesseract's reading of it
(D107).

A model is asked only about a page Tesseract struggled with
(:mod:`app.reading.struggled`). It copies more dishes off it than Tesseract
finds, and now and then it writes one that is not there. Tesseract makes other
mistakes, but it does not make up words, so each copied name is looked for among
the words it read on that page (:func:`merged`).

**Nothing is left out.** Tesseract misses many real dishes, so a name it did not
read may be real or invented, and nobody here can tell. Such a dish is shown and
marked ``unsure``, as is one the model itself doubted: the app says to check it
on the menu, and it is never "order as it is" (:mod:`app.keto.unsure`). On a page
where Tesseract read next to nothing, that is every dish.

The page itself is named as doubtful (D106: a dish may be missing) when the
model said it missed one or answered in part with nonsense, when it copied fewer
dishes than Tesseract found, and when Tesseract could not read the page.

:data:`SAME_WORD` and :data:`NAME_FOUND` are guesses until they are measured.

Pure: no I/O, never raises.
"""

from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass, replace
from difflib import SequenceMatcher
from typing import Final

from app.keto.normaliser import normalise
from app.reading.readable import Readability, page_readability
from app.reading.structure import DOUBT_MAX_WORDS, ReadDish, unique_dishes
from app.reading.words import PageWords

SAME_WORD: Final = 0.7
"""How alike two words must be to be one word that Tesseract misread: a word of
four letters with one of them wrong is 0.75."""

NAME_FOUND: Final = 0.75
"""The share of a name's letters that must be in words Tesseract read. Half is
not enough: a menu's other dish can lend "fillet of" to one that is not there."""


@dataclass(frozen=True, slots=True)
class CopiedPage:
    """A model's copy of one scan page: its dishes, those it doubted marked
    ``unsure``, and whether nothing says that one is missing."""

    dishes: tuple[ReadDish, ...]
    complete: bool


@dataclass(frozen=True, slots=True)
class Merged:
    """A scan's dishes in page order; the pages whose dishes are the model's;
    and those of them on which a dish may be missing."""

    dishes: list[ReadDish]
    copied: frozenset[int]
    doubtful: frozenset[int]


def merged(
    read: Sequence[PageWords],
    dishes: Sequence[ReadDish],
    copies: Mapping[int, CopiedPage],
) -> Merged:
    """Tesseract's ``dishes`` from ``read``, with the model's ``copies`` in
    place of its own on the pages they are of."""
    words = {page.page: page for page in read}
    in_order: list[ReadDish] = []
    doubtful: set[int] = set()
    for number in sorted({dish.page for dish in dishes} | copies.keys()):
        own = [dish for dish in dishes if dish.page == number]
        copy = copies.get(number)
        if copy is None:
            in_order += own
            continue
        page = words.get(number)
        in_order += _checked(copy.dishes, page)
        if (
            not copy.complete
            or len(copy.dishes) < len(own)
            or page is None
            or page_readability(page) is not Readability.READABLE
        ):
            doubtful.add(number)
    return Merged(unique_dishes(in_order), frozenset(copies), frozenset(doubtful))


def _checked(dishes: Sequence[ReadDish], page: PageWords | None) -> list[ReadDish]:
    """``dishes``, each whose name is not among the words of ``page`` marked
    ``unsure``. A page of too many words to look through checks nothing."""
    looked_at = page is not None and len(page.words) <= DOUBT_MAX_WORDS
    texts = [word.text for word in page.words] if page and looked_at else []
    shares = _found_shares(dishes, texts)
    return [
        dish if share >= NAME_FOUND else replace(dish, unsure=True)
        for dish, share in zip(dishes, shares, strict=True)
    ]


def _found_shares(dishes: Sequence[ReadDish], texts: Iterable[str]) -> list[float]:
    """For each dish, the share of its name's letters that are in words among
    ``texts``; 0.0 for a name with nothing to look for."""
    known = {word for text in texts for word in _words(text)}
    looked_up: dict[str, bool] = {}
    shares: list[float] = []
    for dish in dishes:
        words = _words(dish.name)
        for word in words:
            if word not in looked_up:
                looked_up[word] = word in known or _is_misread(word, known)
        letters = sum(map(len, words))
        found = sum(len(word) for word in words if looked_up[word])
        shares.append(found / letters if letters else 0.0)
    return shares


def _words(text: str) -> list[str]:
    return [word for word in normalise(text).split() if not word.isdigit()]


def _is_misread(word: str, known: Iterable[str]) -> bool:
    matcher = SequenceMatcher(autojunk=False)
    matcher.set_seq2(word)
    for other in known:
        matcher.set_seq1(other)
        if (
            matcher.real_quick_ratio() >= SAME_WORD
            and matcher.quick_ratio() >= SAME_WORD
            and matcher.ratio() >= SAME_WORD
        ):
            return True
    return False
