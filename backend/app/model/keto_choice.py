"""Name the keto option of a mandatory choice (#525).

A dish whose facts include ``carb_choice`` (a mandatory choice in which some
options are carbs) gets the generic waiter line "Choose the option without
carbs", which leaves the diner to work out which option that is.
:func:`keto_choice` reads the dish's mandatory option groups and, when it is
safe, returns a line that names the keto values instead ("Choose: X, Y"),
in the place of the generic ``carb_choice`` line, or of the generic
``sweet_sauce_separable`` line when the group read is a sauce choice and
``carb_choice`` is not among the facts.

Naming a carb as keto is worse than naming none, so the rule is
conservative and anything uncertain returns ``None`` (the generic line
stays):

* **Only mandatory groups.** A group is read only when its ``required`` is
  ``True`` (#516). ``None`` (10bis, pasted and website menus) is treated as
  not mandatory; nothing is guessed from the group's title.
* **Only a carb choice.** A group is read only when at least one of its
  values is one :func:`app.keto.rules.match` calls ``red`` or ``yellow``;
  this skips a size, weight or doneness choice. A group whose title is a
  drink heading (:func:`app.keto.dish_kind.category_kind_of`) is skipped
  too: the rule vocabulary does not know every sweet drink by name. So is
  a group whose title itself ``match`` calls ``red`` or ``yellow`` ("Choice
  of bread", "Rice type"): its values are kinds of that carb, and the
  vocabulary does not know every bread or rice by name either.
* **Only keto-looking values are named.** A removal value ("No onions",
  "ללא ...", :func:`app.keto.normaliser.is_removal_option_value`) and a
  value ``match`` calls ``red`` or ``yellow`` are never named; "not green"
  means "do not name". At most :data:`MAX_NAMED` values, in menu order,
  joined with ``", "``.
* **One group only.** When more than one group would name values, the
  diner would read options from separate choices as alternatives, so the
  generic line stays.
* **The script fits.** When the dish's joined script, with this line in
  place, would exceed the 300 UTF-16-unit ``maxModificationLength``, the
  generic line stays.

The wording is :data:`app.model.templates.DRAFT_COPY`'s ``choose_options``
(``ketonChooseOptions*`` in ``lib/utils/constants.dart``), a **draft the
owner has not approved**. The language follows the dish, as every Keton
text does. Values are quoted as the menu prints them, trimmed and without
the invisible bidi controls some menus wrap them in.

Pure: no I/O, no clock, no network.
"""

import re
from collections.abc import Iterable
from dataclasses import dataclass
from typing import Final

from app.keto.dart_text import dart_trim, utf16_len
from app.keto.dish_kind import DishKind, category_kind_of
from app.keto.models import Dish, DishOption
from app.keto.normaliser import is_removal_option_value, normalise
from app.keto.rules import is_hebrew_dish, match
from app.keto.vocabulary import vocabulary
from app.model import templates

MAX_NAMED: Final = 3
"""The most values one line names."""

CARB_CHOICE: Final = "carb_choice"
"""The fact whose generic line the named line replaces first."""

SWEET_SAUCE_SEPARABLE: Final = "sweet_sauce_separable"
"""The fact whose generic line is replaced for a sauce choice when
:data:`CARB_CHOICE` is not among the facts."""

_SAUCE_WORDS_EN: Final = frozenset(
    {"sauce", "sauces", "dressing", "dressings", "dip", "dips"}
)
_SAUCE_WORDS_HE: Final = frozenset({"רוטב", "רטבים", "רוטבים", "רטב"})
_HEBREW_PARTICLES: Final = re.compile("^[הובלמשכ]{1,2}")
"""Hebrew one-letter particles a sauce word may carry in front ("והרוטב");
nothing may follow it (permissive left, strict right)."""

_BIDI_CONTROLS: Final = re.compile("[\u200e\u200f\u202a-\u202e\u2066-\u2069]")


@dataclass(frozen=True)
class KetoChoice:
    """The named line and the generic line it takes the place of."""

    fact: str
    """:data:`CARB_CHOICE` or :data:`SWEET_SAUCE_SEPARABLE`."""
    line: str
    """The line, in the dish's language."""
    group: str
    """The name of the option group the values come from."""
    values: tuple[str, ...]
    """The values named, in menu order, as printed."""


def _is_sauce_group(name: str) -> bool:
    for word in normalise(name).split(" "):
        if word in _SAUCE_WORDS_EN or word in _SAUCE_WORDS_HE:
            return True
        if _HEBREW_PARTICLES.sub("", word) in _SAUCE_WORDS_HE:
            return True
    return False


def _printed(value: str) -> str:
    return dart_trim(_BIDI_CONTROLS.sub("", value))


def _is_carb(value: str) -> bool:
    return match(value).kind != "green"


def _nameable(group: DishOption) -> tuple[str, ...]:
    """The values of ``group`` that may be named, or none when the group is
    not a mandatory carb choice."""
    if group.required is not True:
        return ()
    if category_kind_of(group.name) is DishKind.DRINK or _is_carb(group.name):
        return ()
    if not any(_is_carb(value) for value in group.values):
        return ()
    named: list[str] = []
    for value in group.values:
        printed = _printed(value)
        if not printed or printed in named:
            continue
        if is_removal_option_value(value) or _is_carb(value):
            continue
        named.append(printed)
    return tuple(named[:MAX_NAMED])


def keto_choice(dish: Dish, facts: Iterable[str]) -> KetoChoice | None:
    """The line naming the keto values of ``dish``'s mandatory choice, or
    ``None`` when the generic line should stay.

    ``facts`` are Keton's fact names over their thresholds. The line
    replaces the ``carb_choice`` line when that fact is present, else the
    ``sweet_sauce_separable`` line when that fact is present and the group
    read is a sauce choice; with neither, ``None``.
    """
    given = set(facts)
    if CARB_CHOICE not in given and SWEET_SAUCE_SEPARABLE not in given:
        return None

    found = [(group, values) for group in dish.options if (values := _nameable(group))]
    if len(found) != 1:
        return None
    group, values = found[0]

    if CARB_CHOICE in given:
        fact = CARB_CHOICE
    elif _is_sauce_group(group.name):
        fact = SWEET_SAUCE_SEPARABLE
    else:
        return None

    hebrew = is_hebrew_dish(dish)
    line = templates.DRAFT_COPY.choose_options.pick(hebrew=hebrew).replace(
        templates.CHOOSE_OPTIONS_PLACEHOLDER, ", ".join(values)
    )
    script = [
        line if name == fact else templates.WAITER_LINES[name].pick(hebrew=hebrew)
        for name in templates.SCRIPT_FACT_ORDER
        if name in given
    ]
    if utf16_len("\n".join(script)) > vocabulary().caps.max_modification_length:
        return None
    return KetoChoice(fact=fact, line=line, group=group.name, values=values)
