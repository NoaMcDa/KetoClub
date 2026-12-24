"""Finding a restaurant by its name among every pin of the map (D101).

The rules are the app's own (``lib/utils/restaurant_name_search.dart``), so
that the map finds the same names whether the server, the file shipped with
the web app or the map's own filter looks for them.
``test/fixtures/map/name_search.json`` holds the cases that both must answer.

Both sides are folded by :func:`app.keto.normaliser.normalise`: upper and lower
case, a geresh or gershayim, Hebrew points, a hyphen or a run of spaces, and
Hebrew final letters make no difference. A name is found when **every** word
typed is somewhere in it, also inside a word, so a Hebrew prefix on the name
hides nothing. Order: a name that begins with what was typed, then one where
each word typed begins a word, then the rest; within each by name, then by id.
"""

from collections.abc import Iterable
from dataclasses import dataclass
from typing import Final, Self

from app.keto.normaliser import normalise
from app.store.base import Pin

SEARCH_MIN_LETTERS: Final = 2
"""The fewest letters and digits a name is searched by."""

SEARCH_MAX_CHARS: Final = 80
"""The longest text a name is searched by."""

SEARCH_MAX_RESULTS: Final = 10
"""The most restaurants one search answers."""


@dataclass(frozen=True, slots=True)
class NamedPin:
    """A pin with its name folded once, when the list is read."""

    pin: Pin
    name: str

    @classmethod
    def of(cls, pin: Pin) -> Self:
        """``pin`` with its name folded."""
        return cls(pin=pin, name=normalise(pin.name))


def query_words(typed: str) -> list[str] | None:
    """The folded words of ``typed``, or None when it is too short or too
    long to search by."""
    if len(typed) > SEARCH_MAX_CHARS:
        return None
    words = normalise(typed).split()
    return words if sum(map(len, words)) >= SEARCH_MIN_LETTERS else None


def _rank(name: str, words: list[str]) -> int:
    if name.startswith(" ".join(words)):
        return 0
    padded = " " + name
    return 1 if all(" " + word in padded for word in words) else 2


def find(pins: Iterable[NamedPin], words: list[str]) -> list[Pin]:
    """Every pin whose name holds all of ``words``, best first."""
    found = [entry for entry in pins if all(word in entry.name for word in words)]
    found.sort(key=lambda entry: (_rank(entry.name, words), entry.name, entry.pin.id))
    return [entry.pin for entry in found]
