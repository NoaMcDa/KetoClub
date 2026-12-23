"""The diet profiles: a fact record to a verdict (D64; version 3).

:func:`verdict` answers one profile and :func:`combined_verdict` several
chosen together. Each answer carries the verdict, the rule code that decided
it, the ingredient groups responsible and the notes that go with it.
``delivery=True`` is Keton's delivery mode (its ``v3`` labels): the diner
cannot talk to a waiter, so a change the menu itself does not offer makes
the dish not suitable.

The rule codes, each defined in ``docs/DIET_PROFILES.md``:

* ``N1``: not a dish, under every profile.
* keto: Keton's own codes (``G1`` to ``R7``), from
  :func:`app.model.decision.derive`, which this module calls and never
  copies.
* low carb, a carbohydrate budget about three to four times keto's:
  ``LX1`` the carbohydrate that stays is high, ``LX2`` sugar or honey is
  cooked in, ``LM3`` nothing is known, ``LM1`` a sweet sauce can be left
  off, ``LM2`` a starch can be dropped, swapped or halved, ``LX3``
  (delivery only) such a change is needed and the menu offers none, ``LS0``
  suitable.
* an avoidance profile: ``X1`` a core group, ``X2`` (delivery only) a
  removable group the menu offers no way round, ``M1`` a removable group,
  ``M2`` a possible group, ``M3`` nothing known about the dish, ``S0``
  suitable. A group that is written in one part of the dish and usually
  hidden in another (``also_possible``, D78) counts as both.
* high protein: ``P1`` high, ``P2`` medium, ``P3`` low, ``P4`` unknown, and
  ``P0`` for a drink or a dip, which is not judged.

A note (:class:`app.facts.names.Note`) never changes a verdict. It says
that the published versions of a diet disagree about something in the dish,
or adds a soft caution, and it is given only with a dish the profile does
not refuse.

A dish the menu says too little about (``missing_info``) is never suitable
for low carb, and for an avoidance profile only when the menu's own mark rules
out every group it avoids (``ruled_out``: a vegan soup of the day, D80). What
its text does state is said to the waiter first, and the question what the dish
contains after it.

**Bread** (D80). A sandwich's bread is ``core``, so its rules are the ones
above, and :func:`only_the_bread` says when nothing else refuses the dish. A
filling sold in a pita keeps a ``removable`` pita, and the waiter is asked for
the plate instead of being told to leave the pita out.

Pure: no I/O, no clock, no network.
"""

from collections.abc import Iterable
from dataclasses import dataclass
from typing import Final

from app.facts.names import (
    AVOID_SETS,
    DAIRY_KINDS_AVOIDED,
    GOAL_PROFILES,
    SEPARABLE_STARCH,
    SEVERITY,
    SUGAR_KINDS_AVOIDED,
    SWEETENERS,
    Bread,
    CarbLoad,
    DairyKind,
    Group,
    Note,
    Profile,
    ProteinLevel,
    Role,
    SugarKind,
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

NOT_JUDGED_FOR_PROTEIN: Final = frozenset({"drink", "dip"})
"""The item types high protein does not judge unless their level is high."""

STARCH_ACTIONS: Final[tuple[tuple[str, frozenset[str]], ...]] = (
    ("without_bread", frozenset({"in_bread"})),
    ("swap_side", frozenset({"fixed_carb_side", "carb_choice"})),
    ("without_topping", frozenset({"carb_base_or_topping"})),
)
"""Low carb's waiter action for each of Keton's separable-starch facts, in
the order Keton's tree reads them."""

BREAD_GROUPS: Final = frozenset({Group.GLUTEN, Group.GRAINS, Group.REFINED_GRAIN})
"""The groups that the bread around a filling belongs to."""

_REFUSED: Final = frozenset({Verdict.NOT_SUITABLE, Verdict.NOT_A_DISH})
_SOFT_ROLES: Final = frozenset({Role.POSSIBLE, Role.REMOVABLE})
_WRITTEN_ROLES: Final = frozenset({Role.REMOVABLE, Role.CORE})
_EVERY_DAIRY: Final = frozenset(DairyKind)
_EVERY_SUGAR: Final = frozenset(SugarKind)
_COOKING_FATS: Final = frozenset({DairyKind.CLARIFIED, DairyKind.BUTTER})

Answer = tuple[Verdict, str, tuple[Group, ...]]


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
    for a suitable dish and for the rules the groups do not decide."""
    notes: tuple[Note, ...] = ()
    """What goes with the verdict without changing it, in :class:`Note`'s
    order. Empty for a dish the profile refuses."""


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
    notes: tuple[Note, ...] = ()
    """The notes of every chosen profile, when the dish is not refused."""


@dataclass(frozen=True)
class WaiterAction:
    """One thing to say to the waiter, before any wording is chosen."""

    kind: str
    """``without`` (leave it out), ``choose`` (pick the menu's own option
    without it, such as the plate version), ``ask`` (does the dish contain
    it), ``ask_for_plate`` (is there a version without the pita),
    ``ask_contents`` (ask what the dish contains), or one of low
    carb's three: ``without_bread``, ``swap_side``, ``without_topping``."""
    group: Group | None
    """The group it is about; none for an action that names no group."""
    evidence: str
    """The dish's own words for the group, or empty when none were given."""


def _having(
    facts: DishFacts, groups: frozenset[Group], *roles: Role
) -> tuple[Group, ...]:
    """The members of ``groups`` whose role is one of ``roles``."""
    return tuple(g for g in Group if g in groups and facts.groups[g] in roles)


def _keto(facts: DishFacts, delivery: bool) -> Answer:
    label, rule = derive(facts.item_type, facts.carb_facts, facts.carb_flags, delivery)
    return _KETON_VERDICT[label], rule, ()


def _low_carb(facts: DishFacts, delivery: bool) -> Answer:
    """Low carb: what stays in the dish, sugar first, then what can go."""
    if facts.carb_load is CarbLoad.HIGH:
        return Verdict.NOT_SUITABLE, "LX1", ()
    cooked_in = _having(facts, SWEETENERS, Role.CORE)
    if cooked_in:
        return Verdict.NOT_SUITABLE, "LX2", cooked_in
    sweet = _having(facts, SWEETENERS, Role.REMOVABLE)
    if "missing_info" in facts.carb_facts:
        return Verdict.MODIFIABLE, "LM3", sweet
    starch = bool(facts.carb_facts & SEPARABLE_STARCH)
    if sweet or starch:
        offered = "keto_option_exists" in facts.carb_facts
        stuck = tuple(g for g in sweet if g not in facts.option_exists)
        if delivery and not offered and (stuck or starch):
            return Verdict.NOT_SUITABLE, "LX3", stuck
        return Verdict.MODIFIABLE, ("LM1" if sweet else "LM2"), sweet
    if facts.carb_load is CarbLoad.UNKNOWN:
        return Verdict.MODIFIABLE, "LM3", ()
    return Verdict.SUITABLE, "LS0", ()


def _high_protein(facts: DishFacts) -> Answer:
    level = facts.protein_level
    if level is ProteinLevel.HIGH:
        return Verdict.SUITABLE, "P1", ()
    if facts.item_type in NOT_JUDGED_FOR_PROTEIN:
        return Verdict.SUITABLE, "P0", ()
    if level is ProteinLevel.MEDIUM:
        return Verdict.MODIFIABLE, "P2", ()
    if level is ProteinLevel.LOW:
        return Verdict.NOT_SUITABLE, "P3", ()
    return Verdict.MODIFIABLE, "P4", ()


def avoid_set(facts: DishFacts, profile: Profile) -> frozenset[Group]:
    """The groups ``profile`` avoids in this dish.

    It is the profile's avoid-set, less ``dairy`` or ``added_sugar`` when the
    profile accepts the kind this dish has
    (:data:`app.facts.names.DAIRY_KINDS_AVOIDED`,
    :data:`app.facts.names.SUGAR_KINDS_AVOIDED`).
    """
    avoided = AVOID_SETS[profile]
    if facts.dairy_kind not in DAIRY_KINDS_AVOIDED.get(profile, _EVERY_DAIRY):
        avoided -= {Group.DAIRY}
    if facts.sugar_kind not in SUGAR_KINDS_AVOIDED.get(profile, _EVERY_SUGAR):
        avoided -= {Group.ADDED_SUGAR}
    return avoided


def _also_hidden(facts: DishFacts, profile: Profile) -> frozenset[Group]:
    """The groups ``profile`` avoids that the dish writes in one part and
    usually hides in another. A sugar that is only usual is of kind
    ``other``, which everyone who avoids added sugar avoids."""
    avoided = AVOID_SETS[profile]
    if facts.also_dairy_kind not in DAIRY_KINDS_AVOIDED.get(profile, _EVERY_DAIRY):
        avoided -= {Group.DAIRY}
    return avoided & facts.also_possible


def _avoidance(facts: DishFacts, profile: Profile, delivery: bool) -> Answer:
    avoid = avoid_set(facts, profile)
    hidden = _also_hidden(facts, profile)
    core = _having(facts, avoid, Role.CORE)
    if core:
        return Verdict.NOT_SUITABLE, "X1", core
    removable = _having(facts, avoid, Role.REMOVABLE)
    stuck = tuple(g for g in removable if g not in facts.option_exists)
    if delivery and stuck:
        return Verdict.NOT_SUITABLE, "X2", stuck
    asked = {*_having(facts, avoid, Role.POSSIBLE), *hidden}
    if removable:
        soft = tuple(g for g in Group if g in asked or g in removable)
        return Verdict.MODIFIABLE, "M1", soft
    possible = tuple(g for g in Group if g in asked)
    if possible:
        return Verdict.MODIFIABLE, "M2", possible
    if "missing_info" in facts.carb_facts and not (
        AVOID_SETS[profile] <= facts.ruled_out
    ):
        return Verdict.MODIFIABLE, "M3", ()
    return Verdict.SUITABLE, "S0", ()


def _speaks_of_lactose(words: str) -> bool:
    """Whether the menu's own words say it: a milk "ללא לקטוז" needs no
    note that it has a little."""
    return "לקטוז" in words or "lactose" in words.lower()


def _notes(facts: DishFacts, profile: Profile) -> tuple[Note, ...]:
    """The notes ``profile`` adds to a dish it does not refuse."""

    def has(group: Group) -> bool:
        return facts.groups[group] is not Role.NONE

    dairy = facts.groups[Group.DAIRY]
    found = {
        Note.LOW_CARB_LEGUMES: profile is Profile.LOW_CARB
        and facts.groups[Group.LEGUMES] is Role.CORE
        and facts.carb_load is CarbLoad.MODERATE,
        Note.DAIRY_COOKING_FAT: profile is Profile.DAIRY_FREE
        and dairy in _SOFT_ROLES
        and facts.dairy_kind in _COOKING_FATS,
        Note.PALEO_BUTTER: profile is Profile.PALEO
        and has(Group.DAIRY)
        and facts.dairy_kind is DairyKind.BUTTER,
        Note.PALEO_HONEY: profile is Profile.PALEO and has(Group.HONEY),
        Note.PALEO_SYRUP: profile is Profile.PALEO
        and facts.sugar_kind is SugarKind.SYRUP,
        Note.PALEO_PROCESSED_MEAT: profile is Profile.PALEO
        and has(Group.PROCESSED_MEAT),
        Note.PALEO_POTATO: profile is Profile.PALEO and facts.potato,
        Note.LOW_LACTOSE: profile is Profile.LACTOSE_FREE
        and dairy in _WRITTEN_ROLES
        and facts.dairy_kind is DairyKind.LOW_LACTOSE
        and not _speaks_of_lactose(facts.evidence.get(Group.DAIRY, "")),
    }
    return tuple(note for note in Note if found[note])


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
        answer = _keto(facts, delivery)
    elif chosen is Profile.LOW_CARB:
        answer = _low_carb(facts, delivery)
    elif chosen is Profile.HIGH_PROTEIN:
        answer = _high_protein(facts)
    else:
        answer = _avoidance(facts, chosen, delivery)
    notes = () if answer[0] in _REFUSED else _notes(facts, chosen)
    return ProfileVerdict(chosen, *answer, notes)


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
    noted = {note for a in answers for note in a.notes}
    return CombinedVerdict(
        verdict=worst.verdict,
        rule=worst.rule,
        profile=worst.profile,
        groups=tuple(g for g in Group if g in responsible),
        by_profile=answers,
        goals=goals,
        notes=() if worst.verdict in _REFUSED else tuple(n for n in Note if n in noted),
    )


def only_the_bread(facts: DishFacts, answer: ProfileVerdict) -> bool:
    """Whether ``answer`` refuses the dish because its bread is the dish, and
    for nothing else the record shows: a similar salad or plate may then fit,
    which the app says (D80).

    A breaded filling has flour of its own, so there only low carb, which
    accepts a coating, is refused for the bread alone.
    """
    if (
        answer.verdict is not Verdict.NOT_SUITABLE
        or facts.bread is not Bread.IS_THE_DISH
    ):
        return False
    other = {"carb_body", "sweet_or_starch_cooked_in"} & facts.carb_facts
    if answer.profile is Profile.LOW_CARB:
        return not other and not _having(facts, SWEETENERS, Role.CORE)
    if "coated" in facts.carb_facts:
        return False
    if answer.profile is Profile.KETO:
        return not other
    return bool(answer.groups) and BREAD_GROUPS.issuperset(answer.groups)


def _group_actions(
    facts: DishFacts, profile: Profile, group: Group
) -> list[WaiterAction]:
    """What to say about one responsible group: the change for the part that
    is written, and the question for the part that may hide."""
    if profile is Profile.LOW_CARB:
        return [_group_action(facts, group)]
    actions = []
    if group in avoid_set(facts, profile):
        actions.append(_group_action(facts, group))
    if group in _also_hidden(facts, profile):
        actions.append(WaiterAction("ask", group, ""))
    return actions


def _group_action(facts: DishFacts, group: Group) -> WaiterAction:
    if facts.groups[group] is Role.POSSIBLE:
        kind = "ask"
    elif group in facts.option_exists:
        kind = "choose"
    elif group in BREAD_GROUPS and facts.bread is Bread.ASK_FOR_PLATE:
        kind = "ask_for_plate"
    else:
        kind = "without"
    return WaiterAction(kind, group, facts.evidence.get(group, ""))


def waiter_actions(
    facts: DishFacts, answer: ProfileVerdict
) -> tuple[WaiterAction, ...]:
    """What to say to the waiter for a ``modifiable`` answer of an avoidance
    profile or of low carb, in the order the waiter should hear it.

    An avoidance profile gives one action per responsible group, in
    :class:`Group`'s order, and a question after the change for a group that
    may also hide elsewhere in the dish. Low carb gives the sweet sauce
    first, then one action per separable starch (:data:`STARCH_ACTIONS`). A
    dish the menu says too little about ends with ``ask_contents``. Empty for
    any other answer: keto's lines are Keton's own
    (:mod:`app.model.templates`) and high protein's one line is fixed.
    """
    if answer.verdict is not Verdict.MODIFIABLE:
        return ()
    if answer.profile is not Profile.LOW_CARB and answer.profile not in AVOID_SETS:
        return ()
    actions = [
        action
        for group in answer.groups
        for action in _group_actions(facts, answer.profile, group)
    ]
    if answer.profile is Profile.LOW_CARB:
        ask = facts.bread is Bread.ASK_FOR_PLATE
        actions += [
            WaiterAction(
                "ask_for_plate" if ask and kind == "without_bread" else kind, None, ""
            )
            for kind, named in STARCH_ACTIONS
            if facts.carb_facts & named
        ]
    if answer.rule == "LM3" or "missing_info" in facts.carb_facts:
        actions.append(WaiterAction("ask_contents", None, ""))
    return tuple(actions)
