"""One dish's fact record and its validator (D64; version 3).

:func:`validate` checks a parsed JSON value against
``dish_facts.schema.json`` (written out by hand: the backend has no JSON
Schema library) and against the rules a schema cannot say. It returns every
broken rule as a short sentence, the way Keton's
:func:`app.model.decision.consistency` does, and :func:`parse` turns a valid
value into a :class:`DishFacts` or raises :class:`FactsError`.

The rules beyond the schema, each named in ``docs/DIET_PROFILES.md``:

* evidence is given only for a group that is not ``none``, and is not blank;
* ``option_exists`` names only groups whose role is ``removable``;
* ``dairy_kind`` is ``none`` (or left out) exactly when ``dairy`` is
  ``none``;
* ``sugar_kind`` is ``none`` (or left out) exactly when ``added_sugar`` is
  ``none``;
* an item that is not a dish has no group, evidence, option, dairy kind,
  sugar kind, protein level, carb load, carb tag or potato;
* ``refined_grain`` is never stronger than ``grains``, ``processed_meat``
  than ``meat``, nor ``shellfish`` than ``fish_seafood``
  (:data:`app.facts.names.SUBSETS`);
* ``also_possible`` names only groups whose role is ``removable`` or
  ``core``, and ``also_dairy_kind`` is given only when it names ``dairy``;
* ``bread`` is given only on a dish with ``in_bread``, and says that the
  bread is the dish only when ``grains`` is ``core`` and nothing is a
  ``keto_core``;
* ``ruled_out`` names only groups whose role is ``none``;
* the item type, carb facts and carb flags pass Keton's own nine checks;
* ``carb_load`` and the two sweetener groups agree with Keton's carb facts
  (:func:`carb_consistency`), which is what keeps low carb from ever being
  stricter than keto.

**Five keys are the server's own** (:data:`SERVER_KEYS`, D78 and D80). They
are not in the schema file, so no model is asked for them and none may write
them: :mod:`app.facts.dish_table`, :mod:`app.facts.bread` and
:mod:`app.facts.menu_says` add them to a record that was read. A record without
them is complete.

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
    SWEETENERS,
    Bread,
    CarbLoad,
    DairyKind,
    Group,
    ProteinLevel,
    Role,
    SugarKind,
)
from app.model.decision import FACTS, FLAGS, ITEM_TYPES, consistency, derive

REQUIRED_KEYS: Final[tuple[str, ...]] = (
    "item_type",
    "groups",
    "protein_level",
    "carb_load",
    "carb_facts",
    "carb_flags",
)
"""The keys every record has, in the schema's order."""

OPTIONAL_KEYS: Final[tuple[str, ...]] = (
    "evidence",
    "option_exists",
    "dairy_kind",
    "sugar_kind",
)
"""The keys a record may leave out; a missing one reads as empty or none."""

SERVER_KEYS: Final[tuple[str, ...]] = (
    "also_possible",
    "also_dairy_kind",
    "potato",
    "bread",
    "ruled_out",
)
"""The keys the server adds in code (module docstring)."""

_GROUP_NAMES: Final = frozenset(Group)
_ROLE_NAMES: Final = frozenset(Role)
_SOLID_LOADS: Final = frozenset({CarbLoad.MODERATE, CarbLoad.HIGH})
_KETON_SEES_NOTHING: Final = frozenset({"G1", "G2", "G3", "Y6"})
"""Keton's rule codes for a dish it finds no carbohydrate to change in."""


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
    """The role of every one of the fourteen groups."""
    protein_level: ProteinLevel
    """How much protein one portion gives."""
    carb_load: CarbLoad
    """How much carbohydrate stays once everything removable is taken away."""
    carb_facts: frozenset[str]
    """Keton's carb facts that are true of the dish."""
    carb_flags: frozenset[str]
    """Keton's flags that are raised for the dish."""
    evidence: Mapping[Group, str] = MappingProxyType({})
    """The dish's own words that show a group, where the extractor gave them."""
    option_exists: frozenset[Group] = frozenset()
    """The ``removable`` groups the menu itself lets the diner avoid."""
    dairy_kind: DairyKind = DairyKind.NONE
    """Which dairy is in the dish; ``none`` when there is none."""
    sugar_kind: SugarKind = SugarKind.NONE
    """Which added sugar is in the dish; ``none`` when there is none."""
    also_possible: frozenset[Group] = frozenset()
    """The written groups that such a dish usually hides in another part
    too: the flour of a falafel mix, in a pita."""
    also_dairy_kind: DairyKind = DairyKind.NONE
    """Which dairy hides there, when :attr:`also_possible` names it."""
    potato: bool = False
    """Whether the dish's words name a potato, which is in no group."""
    bread: Bread = Bread.NONE
    """What the bread around the dish is to it."""
    ruled_out: frozenset[Group] = frozenset()
    """The groups that the menu's own mark says are not in a dish it says
    little else about: a vegan soup of the day."""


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


_ENUM_KEYS: Final[tuple[tuple[str, frozenset[str]], ...]] = (
    ("item_type", frozenset(ITEM_TYPES)),
    ("dairy_kind", frozenset(DairyKind)),
    ("sugar_kind", frozenset(SugarKind)),
    ("protein_level", frozenset(ProteinLevel)),
    ("carb_load", frozenset(CarbLoad)),
    ("also_dairy_kind", frozenset(DairyKind)),
    ("bread", frozenset(Bread)),
)
_LIST_KEYS: Final[tuple[tuple[str, frozenset[str]], ...]] = (
    ("option_exists", _GROUP_NAMES),
    ("carb_facts", frozenset(FACTS)),
    ("carb_flags", frozenset(FLAGS)),
    ("also_possible", _GROUP_NAMES),
    ("ruled_out", _GROUP_NAMES),
)


def _shape_errors(record: Mapping[str, object]) -> list[str]:
    """What ``dish_facts.schema.json`` itself refuses, and the same for
    :data:`SERVER_KEYS`."""
    known = {*REQUIRED_KEYS, *OPTIONAL_KEYS, *SERVER_KEYS}
    errors = [f"missing key: {key}" for key in REQUIRED_KEYS if key not in record]
    errors += [f"unknown key: {key!r}" for key in record if key not in known]
    for key, allowed in _ENUM_KEYS:
        if key in record:
            errors += _enum_error(key, record[key], allowed)
    if "groups" in record:
        errors += _groups_errors(record["groups"])
    if "evidence" in record:
        errors += _evidence_errors(record["evidence"])
    for key, allowed in _LIST_KEYS:
        if key in record:
            errors += _name_list_errors(key, record[key], allowed)
    if not isinstance(record.get("potato", False), bool):
        errors.append("potato: not true or false")
    return errors


def _build(record: Mapping[str, object]) -> DishFacts:
    """A record with no shape error, as a :class:`DishFacts`."""
    groups = cast(Mapping[str, str], record["groups"])
    evidence = cast(Mapping[str, str], record.get("evidence", {}))
    options = cast(list[str], record.get("option_exists", []))
    also = frozenset(map(Group, cast(list[str], record.get("also_possible", []))))
    # Dairy of an unknown kind is the kind that everyone who avoids it avoids.
    also_kind = "other" if Group.DAIRY in also else "none"
    return DishFacts(
        item_type=cast(str, record["item_type"]),
        groups=MappingProxyType({group: Role(groups[group]) for group in Group}),
        protein_level=ProteinLevel(cast(str, record["protein_level"])),
        carb_load=CarbLoad(cast(str, record["carb_load"])),
        carb_facts=frozenset(cast(list[str], record["carb_facts"])),
        carb_flags=frozenset(cast(list[str], record["carb_flags"])),
        evidence=MappingProxyType(
            {Group(name): words for name, words in evidence.items()}
        ),
        option_exists=frozenset(Group(name) for name in options),
        dairy_kind=DairyKind(cast(str, record.get("dairy_kind", "none"))),
        sugar_kind=SugarKind(cast(str, record.get("sugar_kind", "none"))),
        also_possible=also,
        also_dairy_kind=DairyKind(
            cast(str, record.get("also_dairy_kind", also_kind)),
        ),
        potato=cast(bool, record.get("potato", False)),
        bread=Bread(cast(str, record.get("bread", "none"))),
        ruled_out=frozenset(map(Group, cast(list[str], record.get("ruled_out", [])))),
    )


def carb_consistency(facts: DishFacts) -> list[str]:
    """The rules that tie ``carb_load`` and the sweetener groups to Keton's
    carb facts; returns the ones ``facts`` breaks.

    Each says that low carb may not see more carbohydrate in a dish than
    Keton's own tree does. Together they are why low carb is never stricter
    than keto (``docs/DIET_PROFILES.md``, section 9.4). An item that is not
    a dish is checked by its own rule and breaks none of these.
    """
    if facts.item_type == "not_a_dish":
        return []
    label, rule = derive(facts.item_type, facts.carb_facts, facts.carb_flags, False)
    refused = label == "nonKeto"
    sweet = {facts.groups[group] for group in SWEETENERS}
    errors: list[str] = []
    for fact in ("carb_body", "coated"):
        if fact in facts.carb_facts and facts.carb_load not in _SOLID_LOADS:
            errors.append(f"carb_load: {fact} needs moderate or high")
    if facts.carb_load is CarbLoad.HIGH and not refused:
        errors.append("carb_load: high on a dish Keton's tree does not refuse")
    if facts.carb_load is CarbLoad.UNKNOWN and label == "orderAsIs":
        errors.append("carb_load: unknown on a dish Keton's tree orders as is")
    if Role.CORE in sweet and not refused:
        errors.append("sweetener: core on a dish Keton's tree does not refuse")
    if Role.REMOVABLE in sweet and rule in _KETON_SEES_NOTHING:
        errors.append("sweetener: removable on a dish Keton's tree changes nothing in")
    if "sweet_sauce_separable" in facts.carb_facts and sweet == {Role.NONE}:
        errors.append("sweet_sauce_separable with no added_sugar or honey")
    return errors


def _not_a_dish_errors(facts: DishFacts) -> list[str]:
    if facts.item_type != "not_a_dish":
        return []
    errors: list[str] = []
    if (
        any(role is not Role.NONE for role in facts.groups.values())
        or facts.evidence
        or facts.protein_level is not ProteinLevel.UNKNOWN
    ):
        errors.append("not_a_dish with a group, evidence or a protein level")
    if (
        facts.carb_load is not CarbLoad.UNKNOWN
        or facts.dairy_kind is not DairyKind.NONE
        or facts.sugar_kind is not SugarKind.NONE
    ):
        errors.append("not_a_dish with a carb load, a dairy kind or a sugar kind")
    if facts.potato:
        errors.append("not_a_dish with a potato")
    if facts.ruled_out:
        errors.append("not_a_dish with a group that is ruled out")
    return errors


def _kind_errors(facts: DishFacts) -> list[str]:
    """A kind is given exactly when its group is in the dish."""
    errors: list[str] = []
    for key, group, given in (
        ("dairy_kind", Group.DAIRY, facts.dairy_kind is not DairyKind.NONE),
        ("sugar_kind", Group.ADDED_SUGAR, facts.sugar_kind is not SugarKind.NONE),
    ):
        present = facts.groups[group] is not Role.NONE
        if present and not given:
            errors.append(f"{key}: missing on a dish with {group}")
        if given and not present:
            errors.append(f"{key}: given on a dish with no {group}")
    return errors


def _bread_errors(facts: DishFacts) -> list[str]:
    if facts.bread is Bread.NONE:
        return []
    if "in_bread" not in facts.carb_facts:
        return ["bread: given on a dish that is not in bread"]
    if facts.bread is Bread.IS_THE_DISH and (
        facts.groups[Group.GRAINS] is not Role.CORE or "keto_core" in facts.carb_facts
    ):
        return ["bread: is the dish, and the record says that it comes off"]
    return []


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
    errors += [
        f"also_possible.{group}: the group is not written in the dish"
        for group in Group
        if group in facts.also_possible
        and facts.groups[group] not in (Role.REMOVABLE, Role.CORE)
    ]
    if (facts.also_dairy_kind is not DairyKind.NONE) != (
        Group.DAIRY in facts.also_possible
    ):
        errors.append("also_dairy_kind: given exactly when dairy may also hide")
    errors += [
        f"ruled_out.{group}: the group is in the dish"
        for group in Group
        if group in facts.ruled_out and facts.groups[group] is not Role.NONE
    ]
    errors += _bread_errors(facts)
    errors += _kind_errors(facts)
    errors += _not_a_dish_errors(facts)
    errors += [
        f"{narrow} is stronger than {wide}"
        for narrow, wide in SUBSETS
        if ROLE_STRENGTH[facts.groups[narrow]] > ROLE_STRENGTH[facts.groups[wide]]
    ]
    broken = consistency(facts.item_type, facts.carb_facts, facts.carb_flags)
    errors += [f"carb tags: {rule}" for rule in broken]
    if not broken:
        errors += carb_consistency(facts)
    return errors


def validate(record: object) -> list[str]:
    """Every rule ``record`` breaks, as short sentences; empty when valid.

    The schema's own rules are checked first; the rules beyond it only on a
    record the schema accepts, and the rules that read Keton's tree only on
    carb tags that pass Keton's own checks.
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
