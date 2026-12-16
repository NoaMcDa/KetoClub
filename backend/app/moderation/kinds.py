"""What each kind of contribution may hold (#660).

:func:`clean_content` checks a contribution's content against its kind's
rules and answers the cleaned copy, or raises :class:`ContentProblem` with
the reason the route answers as a 422. The operator's edit goes through the
same rules as a diner's submission, so an edit can never store what a
submission could not.

A kind with no rules here cannot be edited: a restaurant's report holds
only what the map showed when it was reported.
"""

from collections.abc import Callable, Mapping
from typing import Any, Final

from app.moderation.contributions import RESTAURANT_REPORT


class ContentProblem(Exception):
    """The content breaks its kind's rules; ``reason`` names how."""

    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


ContentRule = Callable[[Mapping[str, Any]], dict[str, Any]]

RULES: Final[dict[str, ContentRule]] = {}
"""Each editable kind's rule (none yet beyond the report, which has none)."""

NOT_EDITABLE: Final = frozenset({RESTAURANT_REPORT})


def is_editable(kind: str) -> bool:
    """Whether the operator may edit a contribution of ``kind``."""
    return kind in RULES and kind not in NOT_EDITABLE


def clean_content(kind: str, content: Mapping[str, Any]) -> dict[str, Any]:
    """``content`` cleaned by ``kind``'s rule; :class:`ContentProblem`
    ``notEditable`` for a kind with none."""
    rule = RULES.get(kind)
    if rule is None or kind in NOT_EDITABLE:
        raise ContentProblem("notEditable")
    return rule(content)
