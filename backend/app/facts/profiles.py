"""The diet profiles: a fact record to a verdict (D64, proposed).

:func:`verdict` answers one profile and :func:`combined_verdict` several
chosen together. Each answer carries the verdict, the rule code that decided
it and the ingredient groups responsible. ``delivery=True`` is Keton's
delivery mode (its ``v3`` labels): the diner cannot talk to a waiter, so a
change the menu itself does not offer makes the dish not suitable.

The rule codes, each defined in ``docs/DIET_PROFILES.md``:

* ``N1``: not a dish, under every profile.
* keto: Keton's own codes (``G1`` to ``R7``), from
  :func:`app.model.decision.derive`, which this module calls and never
  copies.
* low carb: ``L`` and Keton's code for the dish with the small carbs low
  carb tolerates taken out (:func:`low_carb_facts`).
* an avoidance profile: ``X1`` a core group, ``X2`` (delivery only) a
  removable group the menu offers no way round, ``M1`` a removable group,
  ``M2`` a possible group, ``M3`` nothing known about the dish, ``S0``
  suitable.
* high protein: ``P1`` high, ``P2`` medium, ``P3`` low, ``P4`` unknown, and
  ``P0`` for a drink or a dip, which is not judged.

Pure: no I/O, no clock, no network.
"""

from collections.abc import Iterable
from dataclasses import dataclass
from typing import Final

from app.facts.names import (
    AVOID_SETS,
    GOAL_PROFILES,
    SEVERITY,
    Group,
    Profile,
    ProteinLevel,
    Role,
    Verdict,
)
from app.facts.record import DishFacts
from app.model.decision import derive

_KETON_VERDICT: Final = {
    "orderAsIs": Verdict.SUITABLE,
    "modifiable": Verdict.MODIFIABLE,
    "nonKeto": Verdict.NOT_SUITABLE,
    "notADish": Verdict.NOT_A_DISH,
}

LOW_CARB_TOLERATED: Final = frozenset({"sweet_sauce_separable", "adjustable_drink"})
"""The carb facts low carb ignores: a sauce on the side, a drink with milk."""

LOW_CARB_SMALL: Final = frozenset({"coated", "sweet_or_starch_cooked_in"})
"""The two small carbs that cannot be taken out of a dish. Low carb
tolerates either one alone and refuses the two together."""

NOT_JUDGED_FOR_PROTEIN: Final = frozenset({"drink", "dip"})
"""The item types high protein does not judge unless their level is high."""


@dataclass(frozen=True)
class ProfileVerdict:
    """What one profile says of one dish."""

    profile: Profile
    """The profile that was asked."""
    verdict: Verdict
    """Its verdict."""
    rule: str
    """The rule code that decided it."""
    groups: tuple[Group, ...] = ()
    """The ingredient groups responsible, in :class:`Group`'s order. Empty
    for a suitable dish and for the profiles the groups do not decide."""


@dataclass(frozen=True)
class CombinedVerdict:
    """What several profiles chosen together say of one dish."""

    verdict: Verdict
    """The worst verdict among the profiles that count."""
    rule: str
    """The rule code of :attr:`profile`."""
    profile: Profile
    """The first profile, in :class:`Profile`'s order, with that verdict."""
    groups: tuple[Group, ...]
    """The groups responsible in every counting profile with that verdict."""
    by_profile: tuple[ProfileVerdict, ...]
    """Every chosen profile's own answer, in :class:`Profile`'s order."""
    goals: tuple[ProfileVerdict, ...]
    """The chosen goal profiles' answers: shown beside the verdict."""


@dataclass(frozen=True)
class WaiterAction:
    """One thing to say to the waiter, before any wording is chosen."""

    kind: str
    """``without`` (leave it out), ``choose`` (pick the menu's own option
    without it), ``ask`` (does the dish contain it) or ``ask_contents``
    (ask what the dish contains)."""
    group: Group | None
    """The group it is about; none for ``ask_contents``."""
    evidence: str
    """The dish's own words for the group, or empty when none were given."""


def low_carb_facts(carb_facts: frozenset[str]) -> frozenset[str]:
    """The carb facts low carb judges: Keton's, without the small carbs it
    tolerates."""
    kept = carb_facts - LOW_CARB_TOLERATED
    return kept if LOW_CARB_SMALL <= kept else kept - LOW_CARB_SMALL


def _low_carb(facts: DishFacts, delivery: bool) -> tuple[Verdict, str]:
    label, rule = derive(
        facts.item_type, low_carb_facts(facts.carb_facts), (), delivery
    )
    return _KETON_VERDICT[label], f"L{rule}"


def _keto(facts: DishFacts, delivery: bool) -> tuple[Verdict, str]:
    label, rule = derive(facts.item_type, facts.carb_facts, facts.carb_flags, delivery)
    return _KETON_VERDICT[label], rule


def _high_protein(facts: DishFacts) -> tuple[Verdict, str]:
    level = facts.protein_level
    if level is ProteinLevel.HIGH:
        return Verdict.SUITABLE, "P1"
    if facts.item_type in NOT_JUDGED_FOR_PROTEIN:
        return Verdict.SUITABLE, "P0"
    if level is ProteinLevel.MEDIUM:
        return Verdict.MODIFIABLE, "P2"
    if level is ProteinLevel.LOW:
        return Verdict.NOT_SUITABLE, "P3"
    return Verdict.MODIFIABLE, "P4"


def _avoidance(
    facts: DishFacts, avoid: frozenset[Group], delivery: bool
) -> tuple[Verdict, str, tuple[Group, ...]]:
    def having(*roles: Role) -> tuple[Group, ...]:
        return tuple(g for g in Group if g in avoid and facts.groups[g] in roles)

    core = having(Role.CORE)
    if core:
        return Verdict.NOT_SUITABLE, "X1", core
    removable = having(Role.REMOVABLE)
    stuck = tuple(g for g in removable if g not in facts.option_exists)
    if delivery and stuck:
        return Verdict.NOT_SUITABLE, "X2", stuck
    if removable:
        return Verdict.MODIFIABLE, "M1", having(Role.REMOVABLE, Role.POSSIBLE)
    possible = having(Role.POSSIBLE)
    if possible:
        return Verdict.MODIFIABLE, "M2", possible
    if "missing_info" in facts.carb_facts:
        return Verdict.MODIFIABLE, "M3", ()
    return Verdict.SUITABLE, "S0", ()


def verdict(
    facts: DishFacts, profile: Profile | str, delivery: bool = False
) -> ProfileVerdict:
    """What ``profile`` says of the dish with these facts.

    ``delivery`` is Keton's delivery mode. Raises :class:`ValueError` for a
    name that is not a :class:`Profile`.
    """
    chosen = Profile(profile)
    if facts.item_type == "not_a_dish":
        return ProfileVerdict(chosen, Verdict.NOT_A_DISH, "N1")
    if chosen is Profile.KETO:
        return ProfileVerdict(chosen, *_keto(facts, delivery))
    if chosen is Profile.LOW_CARB:
        return ProfileVerdict(chosen, *_low_carb(facts, delivery))
    if chosen is Profile.HIGH_PROTEIN:
        return ProfileVerdict(chosen, *_high_protein(facts))
    return ProfileVerdict(chosen, *_avoidance(facts, AVOID_SETS[chosen], delivery))


def combined_verdict(
    facts: DishFacts, profiles: Iterable[Profile | str], delivery: bool = False
) -> CombinedVerdict:
    """What the chosen profiles say of the dish together: the worst verdict.

    A goal profile (:data:`app.facts.names.GOAL_PROFILES`) is answered in
    :attr:`CombinedVerdict.goals` and counts toward the verdict only when no
    other kind of profile is chosen. Raises :class:`ValueError` for an
    unknown name and when no profile is chosen.
    """
    wanted = {Profile(name) for name in profiles}
    if not wanted:
        raise ValueError("no profile chosen")
    answers = tuple(verdict(facts, p, delivery) for p in Profile if p in wanted)
    goals = tuple(a for a in answers if a.profile in GOAL_PROFILES)
    counting = tuple(a for a in answers if a.profile not in GOAL_PROFILES) or goals
    worst = max(counting, key=lambda a: SEVERITY[a.verdict])
    responsible = {
        group for a in counting if a.verdict is worst.verdict for group in a.groups
    }
    return CombinedVerdict(
        verdict=worst.verdict,
        rule=worst.rule,
        profile=worst.profile,
        groups=tuple(g for g in Group if g in responsible),
        by_profile=answers,
        goals=goals,
    )


def waiter_actions(
    facts: DishFacts, answer: ProfileVerdict
) -> tuple[WaiterAction, ...]:
    """What to say to the waiter for a ``modifiable`` answer of an avoidance
    profile, one action per responsible group, in :class:`Group`'s order.

    Empty for any other answer: keto's lines are Keton's own
    (:mod:`app.model.templates`), low carb reuses them by rule code, and
    high protein's one line is fixed.
    """
    if answer.verdict is not Verdict.MODIFIABLE or answer.profile not in AVOID_SETS:
        return ()
    if answer.rule == "M3":
        return (WaiterAction("ask_contents", None, ""),)

    def kind(group: Group) -> str:
        if facts.groups[group] is Role.POSSIBLE:
            return "ask"
        return "choose" if group in facts.option_exists else "without"

    return tuple(
        WaiterAction(kind(group), group, facts.evidence.get(group, ""))
        for group in answer.groups
    )
