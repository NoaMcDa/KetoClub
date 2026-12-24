"""From a model's record to the one the server keeps (D77, D80, D89, D90, D96, D98).

:func:`as_kept` runs the steps that no model does, in their order:

1. :func:`app.facts.repair.repair` mends a contradiction;
2. :func:`app.facts.by_kind.before_the_table` asks about a milk that is only
   guessed, and keeps the meat that a pizza is named for (D96), and
   :func:`app.facts.menu_says.before_the_table` corrects what the menu's words
   settle;
3. :func:`app.facts.rulings.before_the_table` applies the rulings on dishes the
   menu describes only in part (D89), and
   :func:`app.facts.known_dishes.before_the_table` what a dish's name says. Then
   :func:`app.facts.sauces.before_the_table` says which sauces are asked about
   sugar (D98);
4. :func:`app.facts.bread.with_bread` reads the bread by the owner's rule;
5. :func:`app.facts.dish_table.with_usual` adds what such a dish usually hides;
6. :func:`app.facts.rulings.after_the_table`,
   :func:`app.facts.known_dishes.after_the_table`,
   :func:`app.facts.menu_says.after_the_table` and
   :func:`app.facts.by_kind.after_the_table` look at the whole record;
7. :func:`app.facts.doubts.with_doubts` asks about what the reader was not sure
   of and nothing above settled (D90).

Pure: no I/O, no clock, no network.
"""

import hashlib
import re
from collections.abc import Collection, Mapping
from enum import Enum
from types import ModuleType
from typing import Any, Final

from app.facts import (
    bread,
    by_kind,
    doubts,
    known_dishes,
    menu_says,
    menu_words,
    rulings,
    sauces,
)
from app.facts.dish_table import TABLE_WORDS, with_usual
from app.facts.menu_words import MenuLine
from app.facts.repair import repair


def as_kept(
    record: Mapping[str, Any], line: MenuLine, unsure: Collection[str] = ()
) -> dict[str, Any]:
    """The record of the dish ``line`` as the server keeps it, where ``unsure``
    names what its reader had to guess. A record that is refused is only mended:
    the caller asks again."""
    fixed = by_kind.before_the_table(repair(record), line)
    fixed = menu_says.before_the_table(fixed, line)
    fixed = rulings.before_the_table(fixed, line)
    fixed = known_dishes.before_the_table(fixed, line)
    fixed = sauces.before_the_table(fixed, line)
    fixed = bread.with_bread(fixed, line)
    fixed = with_usual(
        fixed, name=line.name, description=line.description, category=line.category
    )
    fixed = rulings.after_the_table(fixed, line)
    fixed = known_dishes.after_the_table(fixed, line)
    fixed = menu_says.after_the_table(fixed, line)
    fixed = by_kind.after_the_table(fixed, line)
    return doubts.with_doubts(fixed, line, unsure, record)


def _plain(value: object) -> object:
    """``value`` as something whose ``repr`` is the same in every process."""
    if isinstance(value, re.Pattern):
        return value.pattern
    if isinstance(value, frozenset):
        return sorted(map(repr, value))
    if isinstance(value, tuple):
        return [_plain(each) for each in value]
    if isinstance(value, Enum):
        return value.value
    return value


def _words_of(module: ModuleType) -> list[tuple[str, str]]:
    """The word lists of ``module``, and its version."""
    kinds = (re.Pattern, frozenset, tuple, int)
    return [
        (name, repr(_plain(value)))
        for name, value in sorted(vars(module).items())
        if name.isupper() and isinstance(value, kinds)
    ]


READING_FINGERPRINT: Final = hashlib.sha256(
    repr(
        [
            TABLE_WORDS,
            *map(
                _words_of,
                (
                    menu_words,
                    menu_says,
                    rulings,
                    known_dishes,
                    bread,
                    doubts,
                    by_kind,
                    sauces,
                ),
            ),
        ]
    ).encode("utf-8")
).hexdigest()
"""Changes with the words these steps look for and with their versions, so that
facts kept under older ones are read again
(:attr:`app.services.facts_extract.ModelExtractor.fingerprint`)."""
