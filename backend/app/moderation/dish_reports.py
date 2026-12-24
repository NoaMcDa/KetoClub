"""A report that one dish was marked wrong (#543, D103): what it may say
and what is kept of it.

One queue item per dish (:func:`dish_report_id`): a dish of a restaurant on
the map by the restaurant, its heading and its name, normalised, and a dish
of a menu that is not on the map by its own words. Its content is the dish as
the menu prints it, and two counts: what the app had shown
(:data:`SHOWN_VERDICTS`) and what the reporters say is in it
(:data:`CONTAINS`). Reporters write no words of their own, and nothing says
who they are or which preferences they chose.

A dish report changes nothing a diner sees, whatever the owner decides:
approving it records that the verdict was wrong, rejecting it that it was
not.
"""

import hashlib
from collections.abc import Mapping, Sequence
from typing import Any, Final, Literal, get_args

from app.keto.normaliser import normalise
from app.moderation.contributions import Target

DishReportReason = Literal["unsuitable", "suitable", "waiterLine", "misread", "other"]
"""What is wrong: the dish holds something that does not suit, it suits
after all, the line for the waiter is wrong, its name or description was
misread, or something else."""

DISH_REPORT_REASONS: Final[tuple[str, ...]] = get_args(DishReportReason)

ShownVerdict = Literal["orderAsIs", "modifiable", "nonKeto", "unread"]
"""What the app showed: a verdict by its wire name, or ``unread`` for a dish
that was not read."""

SHOWN_VERDICTS: Final[tuple[str, ...]] = get_args(ShownVerdict)

Contained = Literal["sugar", "flour", "dairy", "egg", "meat", "fish", "shellfish"]
"""What an ``unsuitable`` dish holds, by its reporter."""

CONTAINS: Final[tuple[str, ...]] = get_args(Contained)


def dish_report_id(
    target: Target | None, *, category: str, name: str, description: str
) -> str:
    """The one report item of a dish: the same for every report of it. The
    description tells two dishes apart only off the map, where no restaurant
    does."""
    where = (
        ("off-map", normalise(name), normalise(description))
        if target is None
        else (target.restaurant_id, normalise(category), normalise(name))
    )
    digest = hashlib.sha256("\n".join(("dish", *where)).encode("utf-8")).hexdigest()
    return f"report_{digest[:40]}"


def _counted(before: object, more: Sequence[str]) -> dict[str, int]:
    counts = dict(before) if isinstance(before, dict) else {}
    for key in more:
        counts[key] = counts.get(key, 0) + 1
    return counts


def dish_report_content(
    before: Mapping[str, Any],
    dish: Mapping[str, Any],
    *,
    shown: str,
    contains: Sequence[str],
) -> dict[str, Any]:
    """The item's content after one more report: ``dish`` as it reads now,
    and the counts of ``before`` with this report's added."""
    return {
        **dish,
        "shown": _counted(before.get("shown"), [shown]),
        "contains": _counted(before.get("contains"), contains),
    }
