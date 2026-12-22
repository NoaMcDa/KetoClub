"""Which preferences each dish of a menu suits, small enough for a map pin
(D64).

A pin cannot carry a menu's facts, and the server must not be asked again
for every choice a person makes. So a pin carries a tally: how many food
dishes get each combination of answers from the thirteen profiles. A
combination is one number. Bit ``i`` is set when the ``i``-th
:class:`~app.facts.names.Profile`, in the enum's order, says the dish suits
**as it is**; bit ``13 + i`` when that profile refuses it; neither, when it
suits with a change or a question::

    {"v": 1, "dishes": {"8191": 4, "139276": 2}}

Several chosen profiles together answer the worst of those that count
(:func:`app.facts.profiles.combined_verdict`), so from the tally the phone
works out how many dishes suit, need a change or do not suit under any
choice, with no request: the very counts the menu screen shows.

Pure: no I/O, no clock, no network.
"""

from collections import Counter
from collections.abc import Iterable, Mapping
from typing import Any, Final

from app.facts.names import Profile, Verdict
from app.facts.profiles import verdict
from app.facts.record import DishFacts

FIT_VERSION: Final = 1
"""The rules and the profile order a tally was made with. The phone ignores
a tally of a version it does not know. Bump it, here and in
``lib/models/menu_fit.dart``, whenever a verdict or the order of
:class:`~app.facts.names.Profile` changes (a test holds this)."""

MAX_MASK: Final = (1 << 2 * len(Profile)) - 1


def answers_mask(facts: DishFacts) -> int | None:
    """What every profile says of this dish, as one number (module
    docstring); None for a record that is not a dish."""
    mask = 0
    for bit, profile in enumerate(Profile):
        answer = verdict(facts, profile).verdict
        if answer is Verdict.NOT_A_DISH:
            return None
        if answer is Verdict.SUITABLE:
            mask |= 1 << bit
        elif answer is Verdict.NOT_SUITABLE:
            mask |= 1 << len(Profile) + bit
    return mask


def menu_fit(dishes: Iterable[DishFacts]) -> dict[str, Any] | None:
    """The tally of ``dishes`` (a menu's food dishes with facts), masks in
    order, or None when there is none to count."""
    counts = Counter(
        mask for mask in (answers_mask(facts) for facts in dishes) if mask is not None
    )
    if not counts:
        return None
    return {
        "v": FIT_VERSION,
        "dishes": {str(mask): counts[mask] for mask in sorted(counts)},
    }


def readable_fit(value: object) -> dict[str, Any] | None:
    """A stored tally as the routes answer it, or None when it is of another
    version or does not read."""
    if not isinstance(value, Mapping) or value.get("v") != FIT_VERSION:
        return None
    dishes = value.get("dishes")
    if not isinstance(dishes, Mapping) or not dishes:
        return None
    for mask, count in dishes.items():
        if not isinstance(mask, str) or not mask.isascii() or not mask.isdigit():
            return None
        if int(mask) > MAX_MASK or type(count) is not int or count <= 0:
            return None
    return {"v": FIT_VERSION, "dishes": dict(dishes)}
