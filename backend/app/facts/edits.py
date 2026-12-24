"""Small changes to a fact record, and how a list of them is applied.

:mod:`app.facts.menu_says` and :mod:`app.facts.rulings` are lists of steps.
Each step takes a record and the menu's words and gives a record back.

Pure: no I/O, no clock, no network.
"""

from collections.abc import Callable, Iterable, Mapping
from typing import Any

from app.facts.menu_words import MenuLine
from app.facts.names import ROLE_STRENGTH, Group, Role
from app.facts.repair import answer_errors

Record = dict[str, Any]


def put(record: Record, roles: Mapping[Group, Role]) -> Record:
    """``record`` with these roles, and with the evidence, options and kinds
    that go with them."""
    fixed = {
        **record,
        "groups": {**record["groups"], **{g.value: r.value for g, r in roles.items()}},
    }
    none = {g for g, role in roles.items() if role is Role.NONE}
    kept = {g for g, role in roles.items() if role is not Role.REMOVABLE}
    if "evidence" in record:
        fixed["evidence"] = {
            g: words for g, words in record["evidence"].items() if g not in none
        }
    if "option_exists" in record:
        fixed["option_exists"] = [g for g in record["option_exists"] if g not in kept]
    if Group.DAIRY in none:
        fixed["dairy_kind"] = "none"
    if Group.ADDED_SUGAR in none:
        fixed["sugar_kind"] = "none"
    return fixed


def change_facts(
    record: Record, *, add: Iterable[str] = (), drop: Iterable[str] = ()
) -> Record:
    added, gone = tuple(add), {*drop, *add}
    kept = [fact for fact in record["carb_facts"] if fact not in gone]
    return {**record, "carb_facts": [*kept, *added]}


def has(record: Record, *facts: str) -> bool:
    return not set(facts).isdisjoint(record["carb_facts"])


def guessed(record: Record, groups: Iterable[Group]) -> dict[Group, Role]:
    """The groups of ``groups`` that the record only asks about, at none."""
    return {g: Role.NONE for g in groups if record["groups"][g] == Role.POSSIBLE}


def shown_by(record: Record, group: Group) -> str:
    words: str = record.get("evidence", {}).get(group, "")
    return words


def at_least(
    record: Record, groups: tuple[Group, ...], role: Role, word: str
) -> Record:
    low = {
        g: role
        for g in groups
        if ROLE_STRENGTH[record["groups"][g]] < ROLE_STRENGTH[role]
        and record["groups"][g] in (Role.NONE, Role.POSSIBLE)
    }
    if not low:
        return record
    fixed = put(record, low)
    shown = {g.value: word for g in low}
    fixed["evidence"] = {**fixed.get("evidence", {}), **shown}
    return record if answer_errors(fixed) else fixed


Step = Callable[[Record, MenuLine], Record]


def taken(record: Mapping[str, Any], line: MenuLine, steps: Iterable[Step]) -> Record:
    fixed, line = dict(record), line.heard()
    if answer_errors(fixed) or fixed["item_type"] == "not_a_dish":
        return fixed
    for step in steps:
        changed = step(fixed, line)
        if not answer_errors(changed):
            fixed = changed
    return fixed
