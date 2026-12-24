"""What the reader itself was not sure of, turned into a question (D90).

Beside a dish's facts the reader gives ``unsure``: the facts that it had to
guess (:data:`DOUBTS`). :func:`with_doubts` runs last, on the record as it is
kept. Where a doubt is about one of :data:`ASKED` and the record says that the
group is not in the dish, the group becomes ``possible``: the role that every
preference, on the server and on the phone, already answers with "ask". So the
record carries the doubt, and nothing that reads one has to learn a new field.

Dairy has one more case. The record may hold only a light dairy, such as a hard
cheese, which lactose-free accepts. A doubt says that a heavier one may be there
too, and it goes where the dish table writes the same (D78): ``also_possible``.

**It only adds a question.** A group that is ``core`` or ``removable`` keeps its
role, so what does not fit still does not.

**The menu wins over the doubt.** Nothing is asked of a group that the menu's
own mark rules out ("vegan"), or that the reader wrote and the steps before this
one took away again (:mod:`app.facts.menu_says`: the milk of a coconut). A group
that the dish table already asks about is asked about once.

The other doubts change nothing yet. They are kept beside the facts, to be
counted (:mod:`app.services.facts`).

Pure: no I/O, no clock, no network.
"""

from collections.abc import Collection, Iterable, Mapping
from typing import Any, Final

from app.facts.edits import Record, put
from app.facts.menu_words import MenuLine, ruled_out
from app.facts.names import DairyKind, Group, Role
from app.facts.repair import answer_errors

LOGIC_VERSION: Final = 1
"""Raise it when the code here says something else of the same dish
(:data:`app.facts.reading.READING_FINGERPRINT`)."""

ASKED: Final[tuple[Group, ...]] = (
    Group.GLUTEN,
    Group.DAIRY,
    Group.MEAT,
    Group.FISH_SEAFOOD,
    Group.SHELLFISH,
    Group.EGG,
)
"""The groups a doubt about which becomes a question. Fish comes before
shellfish, which is never the stronger of the two."""

DOUBTS: Final[tuple[str, ...]] = (
    "food",
    *(group.value for group in ASKED),
    "added_sugar",
    "carbs",
    "protein",
)
"""What the instructions let a reader doubt."""

_LIGHT_DAIRY: Final = frozenset(
    {DairyKind.CLARIFIED, DairyKind.BUTTER, DairyKind.LOW_LACTOSE}
)


def readable_doubts(value: object) -> tuple[str, ...]:
    """The doubts of ``value``, each once and in :data:`DOUBTS`' order. What
    is no list, or no name of a doubt, is dropped and refuses nothing."""
    if not isinstance(value, list | tuple):
        return ()
    said = [item for item in value if isinstance(item, str)]
    return tuple(doubt for doubt in DOUBTS if doubt in said)


def with_doubts(
    record: Mapping[str, Any],
    line: MenuLine,
    doubts: Collection[str],
    read: Mapping[str, Any],
) -> Record:
    """``record``, as it is kept, with a question for each doubt that nothing
    settled (module docstring). ``read`` is the record as the reader wrote it.
    A new object."""
    fixed = dict(record)
    asked = [group for group in ASKED if group in doubts]
    if not asked or answer_errors(fixed) or fixed["item_type"] == "not_a_dish":
        return fixed
    line = line.heard()
    off = ruled_out(line.name, line.description, line.category)
    for group in asked:
        taken_away = (
            read["groups"][group] != Role.NONE and fixed["groups"][group] == Role.NONE
        )
        if group in off or taken_away:
            continue
        changed = _asked_about(fixed, group)
        if not answer_errors(changed):
            fixed = changed
    return fixed


def _asked_about(record: Record, group: Group) -> Record:
    """``record`` with a question about ``group``, unless it has one."""
    role = record["groups"][group]
    if role == Role.NONE:
        fixed = put(record, _with_the_wider(record, group))
        return {**fixed, "dairy_kind": "other"} if group is Group.DAIRY else fixed
    if group is Group.DAIRY and record["dairy_kind"] in _LIGHT_DAIRY:
        if role == Role.POSSIBLE:
            return {**record, "dairy_kind": "other"}
        also: Iterable[str] = record.get("also_possible", [])
        return {
            **record,
            "also_possible": list(dict.fromkeys([*also, group.value])),
            "also_dairy_kind": "other",
        }
    return record


def _with_the_wider(record: Record, group: Group) -> dict[Group, Role]:
    """The roles that make ``group`` a question. Shellfish that may be there is
    seafood that may be there."""
    roles = {group: Role.POSSIBLE}
    if group is Group.SHELLFISH and record["groups"][Group.FISH_SEAFOOD] == Role.NONE:
        roles[Group.FISH_SEAFOOD] = Role.POSSIBLE
    return roles
