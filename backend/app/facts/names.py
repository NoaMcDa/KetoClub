"""The names of dish facts and diet profiles (D64; version 3).

Every list here is in the order ``dish_facts.schema.json`` and
``docs/DIET_PROFILES.md`` give it; a test pins the lists to the schema file.
The values are the strings of the wire format, so each member compares equal
to its plain string.
"""

from collections.abc import Mapping
from enum import StrEnum
from types import MappingProxyType
from typing import Final


class Group(StrEnum):
    """The fourteen ingredient groups a fact record gives a role to."""

    DAIRY = "dairy"
    GLUTEN = "gluten"
    GRAINS = "grains"
    REFINED_GRAIN = "refined_grain"
    LEGUMES = "legumes"
    MEAT = "meat"
    FISH_SEAFOOD = "fish_seafood"
    SHELLFISH = "shellfish"
    EGG = "egg"
    HONEY = "honey"
    ADDED_SUGAR = "added_sugar"
    DEEP_FRIED = "deep_fried"
    PROCESSED_MEAT = "processed_meat"
    GELATIN = "gelatin"


class Role(StrEnum):
    """The role a group plays in a dish, from the weakest presence to the
    strongest: a written ingredient outranks a guessed one."""

    NONE = "none"
    POSSIBLE = "possible"
    REMOVABLE = "removable"
    CORE = "core"


class ProteinLevel(StrEnum):
    """How much protein one portion gives: a level, never a number."""

    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"
    UNKNOWN = "unknown"


class CarbLoad(StrEnum):
    """How much carbohydrate stays in the dish once everything removable or
    swappable is taken away: a level, never a number."""

    TRACE = "trace"
    MODERATE = "moderate"
    HIGH = "high"
    UNKNOWN = "unknown"


class DairyKind(StrEnum):
    """Which dairy is in the dish, from none to the heaviest. When several
    kinds are present the heaviest is recorded. ``low_lactose`` is hard
    cheese, mozzarella (the owner's answer of 2026-12-23, D78) and dairy
    the menu calls lactose-free."""

    NONE = "none"
    CLARIFIED = "clarified"
    BUTTER = "butter"
    LOW_LACTOSE = "low_lactose"
    OTHER = "other"


class SugarKind(StrEnum):
    """Which added sugar is in the dish. ``syrup`` is date syrup or maple
    syrup and nothing else; with any other sugar beside it, ``other``."""

    NONE = "none"
    SYRUP = "syrup"
    OTHER = "other"


class Bread(StrEnum):
    """What the bread around a dish is to it (the owner's rule of
    2026-12-23, D80). The server says it in code; no model is asked."""

    NONE = "none"
    """Nothing to say: no bread, or bread that is simply left off."""
    IS_THE_DISH = "is_the_dish"
    """A sandwich, a wrap, a taco: without its bread there is no dish."""
    ASK_FOR_PLATE = "ask_for_plate"
    """A filling sold in a pita or a laffa: ask for it on a plate."""


class Profile(StrEnum):
    """The diet profiles of version 1 of the app."""

    KETO = "keto"
    LOW_CARB = "low_carb"
    NO_ADDED_SUGAR = "no_added_sugar"
    HIGH_PROTEIN = "high_protein"
    DAIRY_FREE = "dairy_free"
    LACTOSE_FREE = "lactose_free"
    GLUTEN_FREE = "gluten_free"
    VEGETARIAN = "vegetarian"
    PESCATARIAN = "pescatarian"
    NO_SHELLFISH = "no_shellfish"
    VEGAN = "vegan"
    PALEO = "paleo"
    WHOLE_FOOD = "whole_food"


class Verdict(StrEnum):
    """What a profile says of a dish, from the best to the worst."""

    SUITABLE = "suitable"
    MODIFIABLE = "modifiable"
    NOT_SUITABLE = "notSuitable"
    NOT_A_DISH = "notADish"


class Note(StrEnum):
    """A remark that goes with a verdict and never changes it: a food the
    published versions of a diet disagree on, or a soft caution."""

    LOW_CARB_LEGUMES = "low_carb_legumes"
    DAIRY_COOKING_FAT = "dairy_cooking_fat"
    PALEO_BUTTER = "paleo_butter"
    PALEO_HONEY = "paleo_honey"
    PALEO_SYRUP = "paleo_syrup"
    PALEO_PROCESSED_MEAT = "paleo_processed_meat"
    PALEO_POTATO = "paleo_potato"
    LOW_LACTOSE = "low_lactose"


ROLE_STRENGTH: Final[Mapping[Role, int]] = MappingProxyType(
    {role: rank for rank, role in enumerate(Role)}
)
"""Each role's rank in :class:`Role`'s order, ``none`` 0 to ``core`` 3."""

SEVERITY: Final[Mapping[Verdict, int]] = MappingProxyType(
    {verdict: rank for rank, verdict in enumerate(Verdict)}
)
"""Each verdict's rank in :class:`Verdict`'s order: the worst is the highest."""

SWEETENERS: Final[frozenset[Group]] = frozenset({Group.ADDED_SUGAR, Group.HONEY})
"""The two groups that are sugar somebody added. Honey is recorded under
``honey`` only, never under ``added_sugar``, so both are always read."""

AVOID_SETS: Final[Mapping[Profile, frozenset[Group]]] = MappingProxyType(
    {
        Profile.NO_ADDED_SUGAR: SWEETENERS,
        Profile.DAIRY_FREE: frozenset({Group.DAIRY}),
        Profile.LACTOSE_FREE: frozenset({Group.DAIRY}),
        Profile.GLUTEN_FREE: frozenset({Group.GLUTEN}),
        Profile.VEGETARIAN: frozenset({Group.MEAT, Group.FISH_SEAFOOD, Group.GELATIN}),
        Profile.PESCATARIAN: frozenset({Group.MEAT}),
        Profile.NO_SHELLFISH: frozenset({Group.SHELLFISH}),
        Profile.VEGAN: frozenset(
            {
                Group.MEAT,
                Group.FISH_SEAFOOD,
                Group.EGG,
                Group.DAIRY,
                Group.HONEY,
                Group.GELATIN,
            }
        ),
        Profile.PALEO: frozenset(
            {Group.GRAINS, Group.LEGUMES, Group.ADDED_SUGAR, Group.DAIRY}
        ),
        Profile.WHOLE_FOOD: frozenset(
            {
                Group.REFINED_GRAIN,
                Group.ADDED_SUGAR,
                Group.DEEP_FRIED,
                Group.PROCESSED_MEAT,
            }
        ),
    }
)
"""The groups each avoidance profile avoids. Two profiles read ``dairy`` by
its kind (:data:`DAIRY_KINDS_AVOIDED`) and one reads ``added_sugar`` by its
kind (:data:`SUGAR_KINDS_AVOIDED`)."""

DAIRY_KINDS_AVOIDED: Final[Mapping[Profile, frozenset[DairyKind]]] = MappingProxyType(
    {
        Profile.LACTOSE_FREE: frozenset({DairyKind.OTHER}),
        Profile.PALEO: frozenset({DairyKind.LOW_LACTOSE, DairyKind.OTHER}),
    }
)
"""The kinds of dairy avoided by the profiles that do not avoid every kind.
Lactose-free accepts ghee, butter, lactose-free milk, and hard cheese and
mozzarella with :attr:`Note.LOW_LACTOSE`. Paleo accepts ghee, and butter with
:attr:`Note.PALEO_BUTTER`."""

SUGAR_KINDS_AVOIDED: Final[Mapping[Profile, frozenset[SugarKind]]] = MappingProxyType(
    {Profile.PALEO: frozenset({SugarKind.OTHER})}
)
"""The kinds of added sugar avoided by the profiles that do not avoid every
kind. Paleo accepts date syrup and maple syrup as it accepts honey, with
:attr:`Note.PALEO_SYRUP`."""

CARB_PROFILES: Final[frozenset[Profile]] = frozenset({Profile.KETO, Profile.LOW_CARB})
"""The profiles decided from the carbohydrate facts, not an avoid-set: keto
from Keton's carb facts and flags, low carb from ``carb_load``, the
sweetener groups and Keton's separable-starch facts."""

GOAL_PROFILES: Final[frozenset[Profile]] = frozenset({Profile.HIGH_PROTEIN})
"""The profiles that are a goal, not an avoidance: in a combined profile a
goal is reported beside the verdict and never makes it worse."""

NOT_MEDICAL_PROFILES: Final[frozenset[Profile]] = frozenset(
    {
        Profile.GLUTEN_FREE,
        Profile.DAIRY_FREE,
        Profile.LACTOSE_FREE,
        Profile.NO_SHELLFISH,
    }
)
"""The profiles that must always be shown with the fixed safety wording:
they are preferences, never a promise for coeliac disease, an allergy or an
intolerance."""

SUBSETS: Final[tuple[tuple[Group, Group], ...]] = (
    (Group.REFINED_GRAIN, Group.GRAINS),
    (Group.PROCESSED_MEAT, Group.MEAT),
    (Group.SHELLFISH, Group.FISH_SEAFOOD),
)
"""Each (narrower, wider) pair: whatever is in the narrower group is in the
wider one, so the wider group's role is never the weaker of the two."""

SEPARABLE_STARCH: Final[frozenset[str]] = frozenset(
    {"in_bread", "fixed_carb_side", "carb_choice", "carb_base_or_topping"}
)
"""Keton's carb facts that name a starch the diner can drop or swap: the
bread around or beside the dish, a side, a choice of sides, a base or a
topping. Low carb reads them as "fits with a change"."""

MAX_EVIDENCE_LENGTH: Final = 60
"""The most characters one group's evidence may hold (the schema's cap)."""
