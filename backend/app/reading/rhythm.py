"""How a photographed page sets its dish names apart from their descriptions
(D106).

A photograph gives no fonts, so the structurer knows a dish's name by its
price. When Tesseract loses the price (``84`` read as ``4``, or not read at
all) the name looks like one more line of the dish above, and the dish is
lost. The page still shows what the line is: a name is printed larger than a
description, and further from the line above it. This module measures both on
the lines whose price *was* read, and says which kind an unpriced line is.

Tesseract's boxes hug the ink, so a word's box depends on its letters: ``ק``
hangs below the line, ``ל`` stands above it. A line is therefore measured by
its *core*: where its letters stand (the baseline), and how tall a plain
letter is.

Pure: no I/O, never raises on any input.
"""

import re
import statistics
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Final

from app.reading.words import Word

_HANGING: Final = re.compile("[קךןףץ]")
_STANDING: Final = re.compile("ל")
_PLAIN: Final = re.compile("[אבגדהוזחטכםמנסעפצרשת]")

HANG: Final = 0.3
"""How far ``ק`` and the long final letters reach below the line, in plain
letters."""

STAND: Final = 0.25
"""How far ``ל`` reaches above a plain letter, in plain letters."""

MIN_SAMPLES: Final = 3
"""A page's habit is known from at least this many names, and as many lines
right under a name."""

MIN_APART: Final = 1.1
"""Names are set apart by a measure when theirs is at least this many times
the descriptions'."""

MIN_AGREE: Final = 0.75
"""... and at least this share of the lines of each kind is on its own side
of the middle: a measure that mixes them says nothing."""

CLEAR: Final = 0.3
"""A line this close to the middle (1.0 is the usual name or description)
has no say in that measure."""


@dataclass(frozen=True, slots=True)
class Core:
    """Where one line's letters stand and how tall its plain letters are."""

    base: float
    height: float


def core_of(words: Sequence[Word]) -> Core | None:
    """The :class:`Core` of one line's ``words``: the middle value over its
    Hebrew words, ``None`` when it has no Hebrew word to measure."""
    bases: list[float] = []
    heights: list[float] = []
    for word in words:
        if len(word.text) < 2 or _PLAIN.search(word.text) is None:
            continue
        below = HANG if _HANGING.search(word.text) else 0.0
        above = STAND if _STANDING.search(word.text) else 0.0
        height = word.height / (1.0 + below + above)
        heights.append(height)
        bases.append(word.y1 - below * height)
    if not heights:
        return None
    return Core(statistics.median(bases), statistics.median(heights))


@dataclass(frozen=True, slots=True)
class _Measure:
    """One measure that sets names (``name``) apart from descriptions
    (``text``): the usual value of each."""

    name: float
    text: float

    def vote(self, value: float) -> float:
        """From -1 (a description) to 1 (a name); 0 when ``value`` is too
        near the middle to say."""
        middle = (self.name + self.text) / 2
        place = (value - middle) / ((self.name - self.text) / 2)
        return 0.0 if abs(place) < CLEAR else max(-1.0, min(1.0, place))


def _measure(names: Sequence[float], texts: Sequence[float]) -> _Measure | None:
    if len(names) < MIN_SAMPLES or len(texts) < MIN_SAMPLES:
        return None
    name, text = statistics.median(names), statistics.median(texts)
    if text <= 0 or name < MIN_APART * text:
        return None
    middle = (name + text) / 2
    own_side = min(
        sum(1 for value in names if value > middle) / len(names),
        sum(1 for value in texts if value < middle) / len(texts),
    )
    return _Measure(name, text) if own_side >= MIN_AGREE else None


@dataclass(frozen=True, slots=True)
class Rhythm:
    """What sets a page's names apart: the distance from the line above, the
    size of the letters, or neither."""

    distance: _Measure | None = None
    size: _Measure | None = None

    @property
    def known(self) -> bool:
        return self.distance is not None or self.size is not None

    def vote(self, core: Core | None, above: Core | None) -> float:
        """How much a line measured as ``core``, under a line measured as
        ``above``, is set like a name: from -2 (a description by both
        measures) to 2, and 0 when the page does not say."""
        if core is None:
            return 0.0
        votes = 0.0
        if self.size is not None:
            votes += self.size.vote(core.height)
        if self.distance is not None and above is not None:
            votes += self.distance.vote(core.base - above.base)
        return votes

    def larger_than_a_name(self, core: Core | None) -> bool:
        """Whether a line's letters are clearly larger than the names', as a
        heading's are."""
        return (
            self.size is not None
            and core is not None
            and core.height >= MIN_APART * self.size.name
        )


def rhythm_of(
    names: Sequence[tuple[Core, Core | None]], under: Sequence[tuple[Core, Core]]
) -> Rhythm:
    """The :class:`Rhythm` of a page. ``names`` are the lines whose price was
    read, each with the description line above it (``None`` under a heading
    or another name). ``under`` are the unpriced lines right under a name,
    each with that name's line: descriptions, but for a name now and then
    whose price was lost, which the middle values pass over."""
    return Rhythm(
        distance=_measure(
            [core.base - above.base for core, above in names if above is not None],
            [core.base - above.base for core, above in under],
        ),
        size=_measure(
            [core.height for core, _ in names], [core.height for core, _ in under]
        ),
    )
