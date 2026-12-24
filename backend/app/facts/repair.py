"""What the server does with a model's record before it trusts it.

:func:`repair` mends a contradiction that has exactly one careful reading,
and :func:`answer_errors` then says what is still wrong. The rules a record
must keep are :mod:`app.facts.record`'s.

**Mended**, and never so that a profile answers better than it does on the
record as the model wrote it:

* ``coated`` with ``check_coating``: the flag goes. A coating that is there
  needs no question, and the dish is refused for it either way;
* ``carb_body`` with ``keto_core``: ``keto_core`` goes. Keton's tree reads
  ``carb_body`` first, so the answer is the same;
* a narrower group stronger than its wider one: the wider one is raised;
* dairy or added sugar with no kind: the kind is ``other``, which every
  profile that avoids the group avoids;
* ``option_exists`` on a ``core`` or ``possible`` group: the option goes and
  the role stays;
* ``in_bread`` with ``keto_core`` on a ``dip``: bread that comes with a dip lies
  beside it, so the fact becomes ``fixed_carb_side``, which every profile reads
  as strictly. Without ``keto_core`` it says that the bread cannot go, and the
  record stays refused;
* missing evidence (allowed, but the waiter's sentence is poorer): the words
  of ``gluten`` for ``grains`` and ``refined_grain``, of ``meat`` for
  ``processed_meat`` and of ``fish_seafood`` for ``shellfish``. Only with the
  same role: a soy sauce that is ``core`` does not name the rice that is
  ``removable``.

**Left refused**, because mending would be a guess or would drop a caution:

* evidence, an option or a kind for a group whose role is ``none``: it may
  prove that the group is there, and nothing says in which role;
* evidence for a group that does not exist: it may mean another group;
* anything on an item that is ``not_a_dish``: it may be a dish;
* ``adjustable_drink`` on a non-drink, ``in_bread`` on another non-dish: the fact
  or the item type may be the wrong one, and without the fact the dish
  could "fit";
* ``missing_info`` with a red fact: dropping either loses a warning;
* a ``carb_load`` that disagrees with the carb facts (C1 to C3): the load,
  or the place of the starch, would be invented;
* a sweetener that disagrees with the carb facts (C4 to C6): which fact is
  missing, or which sweetener in which role, would be invented.

What the schema itself refuses never gets here. Blank evidence is dropped by
the caller (:func:`app.services.facts_extract.tidied`).

Pure: no I/O, no clock, no network.
"""

from collections.abc import Mapping
from typing import Any, Final

from app.facts.names import ROLE_STRENGTH, SUBSETS, Group, Profile, Role, Verdict
from app.facts.profiles import verdict
from app.facts.record import parse, validate

_SAME_WORDS: Final[tuple[tuple[Group, Group], ...]] = (
    (Group.GLUTEN, Group.GRAINS),
    (Group.GLUTEN, Group.REFINED_GRAIN),
    (Group.MEAT, Group.PROCESSED_MEAT),
    (Group.FISH_SEAFOOD, Group.SHELLFISH),
)
"""Each (given, missing) pair of groups that one food usually shows."""

_PLACED: Final = frozenset(
    {"carb_body", "coated", "sweet_or_starch_cooked_in", "in_bread"}
)
"""The carb facts that say where a grain that cannot be left out is."""


def repair(record: Mapping[str, Any]) -> dict[str, Any]:
    """``record``, which the schema accepts, with what has one careful
    reading mended (module docstring). A new object; ``record`` is not
    changed, and what is still wrong is for :func:`answer_errors`."""
    fixed = dict(record)
    groups = fixed["groups"] = dict(record["groups"])
    for narrow, wide in SUBSETS:
        if ROLE_STRENGTH[groups[narrow]] > ROLE_STRENGTH[groups[wide]]:
            groups[wide] = groups[narrow]
    for key, group in (
        ("dairy_kind", Group.DAIRY),
        ("sugar_kind", Group.ADDED_SUGAR),
    ):
        if groups[group] != Role.NONE and record.get(key, "none") == "none":
            fixed[key] = "other"
    if "option_exists" in record:
        fixed["option_exists"] = [
            group
            for group in record["option_exists"]
            if groups[group] not in (Role.CORE, Role.POSSIBLE)
        ]
    if record["item_type"] == "dip" and {"in_bread", "keto_core"} <= {
        *record["carb_facts"]
    }:
        beside = [f for f in record["carb_facts"] if f != "in_bread"]
        beside += [] if "fixed_carb_side" in beside else ["fixed_carb_side"]
        record = {**record, "carb_facts": beside}
        fixed["carb_facts"] = beside
    if "carb_body" in record["carb_facts"]:
        fixed["carb_facts"] = [f for f in record["carb_facts"] if f != "keto_core"]
    if "coated" in record["carb_facts"]:
        fixed["carb_flags"] = [f for f in record["carb_flags"] if f != "check_coating"]
    if "evidence" in record:
        evidence = fixed["evidence"] = dict(record["evidence"])
        for given, missing in _SAME_WORDS:
            if given in evidence and groups[given] == groups[missing] != Role.NONE:
                evidence.setdefault(missing.value, evidence[given])
    return fixed


def answer_errors(record: object) -> list[str]:
    """Every reason not to trust a model's ``record``: what
    :func:`~app.facts.record.validate` refuses and, on a record it accepts,
    a dish that would fit keto or low carb although a grain is ``core`` in
    it and no carb fact says where (cabbage stuffed with rice). How much
    starch that is would be a guess, so the dish is not read.

    A dish that both profiles already answer with a change or a question is
    accepted. The rule is here and not in ``validate``, which the phone
    ports, because only a model's answer can break it: no verdict changes.
    """
    errors = validate(record)
    if errors:
        return errors
    facts = parse(record)
    if (
        facts.item_type == "dish"
        and facts.groups[Group.GRAINS] is Role.CORE
        and not facts.carb_facts & _PLACED
        and any(
            verdict(facts, profile).verdict is Verdict.SUITABLE
            for profile in (Profile.KETO, Profile.LOW_CARB)
        )
    ):
        return ["grains: core on a dish with no carb fact that says where"]
    return []
