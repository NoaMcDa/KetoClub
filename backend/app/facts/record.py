"""One dish's fact record and its validator (D64, proposed).

:func:`validate` checks a parsed JSON value against
``dish_facts.schema.json`` (written out by hand: the backend has no JSON
Schema library) and against the rules a schema cannot say. It returns every
broken rule as a short sentence, the way Keton's
:func:`app.model.decision.consistency` does, and :func:`parse` turns a valid
value into a :class:`DishFacts` or raises :class:`FactsError`.

The rules beyond the schema, each named in ``docs/DIET_PROFILES.md``:

* evidence is given only for a group that is not ``none``, and is not blank;
* ``option_exists`` names only groups whose role is ``removable``;
* an item that is not a dish has no group, evidence, option, protein level
  or carb tag;
* ``refined_grain`` is never stronger than ``grains``, nor
  ``processed_meat`` than ``meat`` (:data:`app.facts.names.SUBSETS`);
* the item type, carb facts and carb flags pass Keton's own nine checks.

Pure: no I/O, no clock, no network.
"""

from collections.abc import Mapping
from dataclasses import dataclass
from types import MappingProxyType
from typing import Final, cast

from app.facts.names import (
    MAX_EVIDENCE_LENGTH,
    ROLE_STRENGTH,
    SUBSETS,
    Group,
    ProteinLevel,
    Role,
)
from app.model.decision import FACTS, FLAGS, ITEM_TYPES, consistency

REQUIRED_KEYS: Final[tuple[str, ...]] = (
    "item_type",
    "groups",
    "protein_level",
    "carb_facts",
    "carb_flags",
)
"""The keys every record has, in the schema's order."""

OPTIONAL_KEYS: Final[tuple[str, ...]] = ("evidence", "option_exists")
"""The keys a record may leave out; a missing one reads as empty."""

_GROUP_NAMES: Final = frozenset(Group)
_ROLE_NAMES: Final = frozenset(Role)


class FactsError(ValueError):
    """A fact record that breaks the schema or its rules; ``errors`` holds
    every broken rule, in the order :func:`validate` found them."""

    def __init__(self, errors: list[str]) -> None:
        super().__init__("; ".join(errors))
        self.errors = tuple(errors)


@dataclass(frozen=True)
class DishFacts:
    """The diet-neutral facts of one menu dish."""

    item_type: str
    """One of Keton's item types (:data:`app.model.decision.ITEM_TYPES`)."""
    groups: Mapping[Group, Role]
    """The role of every one of the twelve groups."""
    protein_level: ProteinLevel
    """How much protein one portion gives."""
    carb_facts: frozenset[str]
    """Keton's carb facts that are true of the dish."""
    carb_flags: frozenset[str]
    """Keton's flags that are raised for the dish."""
    evidence: Mapping[Group, str] = MappingProxyType({})
    """The dish's own words that show a group, where the extractor gave them."""
    option_exists: frozenset[Group] = frozenset()
    """The ``removable`` groups the menu itself lets the diner avoid."""


def _enum_error(key: str, value: object, allowed: frozenset[str]) -> list[str]:
    if isinstance(value, str) and value in allowed:
        return []
    return [f"{key}: unknown value {value!r}"]


def _name_list_errors(key: str, value: object, allowed: frozenset[str]) -> list[str]:
    """The schema's rule for an array of unique names from ``allowed``."""
    if not isinstance(value, list):
        return [f"{key}: not a list"]
    errors: list[str] = []
    seen: set[str] = set()
    for item in value:
        if not isinstance(item, str) or item not in allowed:
            errors.append(f"{key}: unknown name {item!r}")
        elif item in seen:
            errors.append(f"{key}: {item} is repeated")
        else:
            seen.add(item)
    return errors


def _groups_errors(value: object) -> list[str]:
    if not isinstance(value, Mapping):
        return ["groups: not an object"]
    errors = [f"groups: missing group {group}" for group in Group if group not in value]
    for name, role in value.items():
        if name not in _GROUP_NAMES:
            errors.append(f"groups: unknown group {name!r}")
        elif not isinstance(role, str) or role not in _ROLE_NAMES:
            errors.append(f"groups.{name}: unknown role {role!r}")
    return errors


def _evidence_errors(value: object) -> list[str]:
    if not isinstance(value, Mapping):
        return ["evidence: not an object"]
    errors: list[str] = []
    for name, words in value.items():
        if not isinstance(words, str):
            errors.append(f"evidence.{name}: not a string")
        elif len(words) > MAX_EVIDENCE_LENGTH:
            errors.append(
                f"evidence.{name}: longer than {MAX_EVIDENCE_LENGTH} characters"
            )
    return errors


def _shape_errors(record: Mapping[str, object]) -> list[str]:
    """What ``dish_facts.schema.json`` itself refuses."""
    known = {*REQUIRED_KEYS, *OPTIONAL_KEYS}
    errors = [f"missing key: {key}" for key in REQUIRED_KEYS if key not in record]
    errors += [f"unknown key: {key!r}" for key in record if key not in known]
    if "item_type" in record:
        errors += _enum_error("item_type", record["item_type"], frozenset(ITEM_TYPES))
    if "groups" in record:
        errors += _groups_errors(record["groups"])
    if "evidence" in record:
        errors += _evidence_errors(record["evidence"])
    if "option_exists" in record:
        errors += _name_list_errors(
            "option_exists", record["option_exists"], _GROUP_NAMES
        )
    if "protein_level" in record:
        errors += _enum_error(
            "protein_level", record["protein_level"], frozenset(ProteinLevel)
        )
    if "carb_facts" in record:
        errors += _name_list_errors(
            "carb_facts", record["carb_facts"], frozenset(FACTS)
        )
    if "carb_flags" in record:
        errors += _name_list_errors(
            "carb_flags", record["carb_flags"], frozenset(FLAGS)
        )
    return errors


def _build(record: Mapping[str, object]) -> DishFacts:
    """A record with no shape error, as a :class:`DishFacts`."""
    groups = cast(Mapping[str, str], record["groups"])
    evidence = cast(Mapping[str, str], record.get("evidence", {}))
    options = cast(list[str], record.get("option_exists", []))
    return DishFacts(
        item_type=cast(str, record["item_type"]),
        groups=MappingProxyType({group: Role(groups[group]) for group in Group}),
        protein_level=ProteinLevel(cast(str, record["protein_level"])),
        carb_facts=frozenset(cast(list[str], record["carb_facts"])),
        carb_flags=frozenset(cast(list[str], record["carb_flags"])),
        evidence=MappingProxyType(
            {Group(name): words for name, words in evidence.items()}
        ),
        option_exists=frozenset(Group(name) for name in options),
    )


def _rule_errors(record: Mapping[str, object]) -> list[str]:
    """The rules beyond the schema, for a record with no shape error."""
    evidence = cast(Mapping[str, str], record.get("evidence", {}))
    errors = [
        f"evidence: unknown group {name!r}"
        for name in evidence
        if name not in _GROUP_NAMES
    ]
    if errors:
        return errors
    facts = _build(record)
    for group, words in facts.evidence.items():
        if facts.groups[group] is Role.NONE:
            errors.append(f"evidence.{group}: the group's role is none")
        elif not words.strip():
            errors.append(f"evidence.{group}: blank")
    errors += [
        f"option_exists.{group}: the group's role is not removable"
        for group in Group
        if group in facts.option_exists and facts.groups[group] is not Role.REMOVABLE
    ]
    if facts.item_type == "not_a_dish" and (
        any(role is not Role.NONE for role in facts.groups.values())
        or facts.evidence
        or facts.protein_level is not ProteinLevel.UNKNOWN
    ):
        errors.append("not_a_dish with a group, evidence or a protein level")
    errors += [
        f"{narrow} is stronger than {wide}"
        for narrow, wide in SUBSETS
        if ROLE_STRENGTH[facts.groups[narrow]] > ROLE_STRENGTH[facts.groups[wide]]
    ]
    errors += [
        f"carb tags: {broken}"
        for broken in consistency(facts.item_type, facts.carb_facts, facts.carb_flags)
    ]
    return errors


def validate(record: object) -> list[str]:
    """Every rule ``record`` breaks, as short sentences; empty when valid.

    The schema's own rules are checked first; the rules beyond it only on a
    record the schema accepts.
    """
    if not isinstance(record, Mapping):
        return ["not an object"]
    return _shape_errors(record) or _rule_errors(record)


def parse(record: object) -> DishFacts:
    """``record`` as a :class:`DishFacts`.

    Raises :class:`FactsError`, carrying every broken rule, when
    :func:`validate` finds one.
    """
    errors = validate(record)
    if errors:
        raise FactsError(errors)
    return _build(cast(Mapping[str, object], record))
