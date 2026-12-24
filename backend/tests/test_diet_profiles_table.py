"""The unit table of dish facts and diet profiles (D64; version 3).

Ninety-six **invented** dishes of the kind Israeli restaurants serve, each
with its full fact record and the rule code every profile must give it, in
restaurant mode and, where it differs, in delivery mode, and the notes that
go with a verdict. No dish, price or wording here comes from a real menu.

This file is the one source of the table. ``docs/DIET_PROFILES.md`` prints
it between two markers, and :func:`test_the_document_prints_this_table`
fails when the two differ. From ``backend/``, this rewrites the document's
copy::

    uv run python -m tests.test_diet_profiles_table

The expected codes and notes were written by hand from the specification,
not copied from the code's output: a difference between the two is a
finding. Version 2 re-derived every row after the research of
``docs/DIET_RESEARCH.md``; version 3 follows the owner's answers, those of
2026-12-23 (D78, D80) included.
"""

from dataclasses import dataclass
from pathlib import Path
from typing import Any

import pytest

from app.facts.bread import with_bread
from app.facts.menu_words import MenuLine
from app.facts.names import (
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
from app.facts.profiles import verdict
from app.facts.record import parse, validate
from app.model.decision import ITEM_TYPES

DOCUMENT = Path(__file__).resolve().parents[2] / "docs" / "DIET_PROFILES.md"
BEGIN = "<!-- unit-table:begin (generated from the test data, do not edit) -->"
END = "<!-- unit-table:end -->"

_OPTION_MARK = "+opt"


@dataclass(frozen=True)
class Row:
    """One invented dish: its text, its fact record and what is expected."""

    name: str
    """The dish's Hebrew name."""
    gloss: str
    """An English gloss of the name."""
    text: str
    """The rest of the dish's text: its description and option groups."""
    item_type: str
    """Keton's item type."""
    groups: dict[str, str]
    """The role of each group that is not ``none``."""
    evidence: dict[str, str]
    """The dish's own words for those groups."""
    option_exists: list[str]
    """The removable groups the menu itself offers a way round."""
    dairy_kind: str
    """The kind of dairy; ``none`` when the dish has none."""
    sugar_kind: str
    """The kind of added sugar; ``none`` when the dish has none."""
    protein: str
    """The protein level."""
    load: str
    """The carb load."""
    carb_facts: list[str]
    """Keton's carb facts."""
    carb_flags: list[str]
    """Keton's flags."""
    expect: dict[str, str]
    """The expected rule code per profile, in restaurant mode."""
    delivery: dict[str, str]
    """The expected rule code per profile where delivery mode differs."""
    notes: dict[str, list[str]]
    """The expected notes per profile, in restaurant mode, where any."""
    also: list[str]
    """The written groups that may also hide in another part (the server's)."""
    also_kind: str
    """The kind of dairy that may hide there; ``none`` when none does."""
    potato: bool
    """Whether the dish names a potato (the server's)."""
    bread: str
    """What the bread is to the dish (the server's)."""
    ruled_out: list[str]
    """What the menu's mark says is not in it (the server's)."""
    note: str
    """Why a boundary case is decided the way it is; may be empty."""

    def record(self) -> dict[str, Any]:
        """The dish's fact record: the JSON the schema describes, and the
        keys the server adds to it where they say something."""
        added = {
            "also_possible": list(self.also),
            "also_dairy_kind": self.also_kind,
            "potato": self.potato,
            "bread": self.bread,
            "ruled_out": list(self.ruled_out),
        }
        return {
            "item_type": self.item_type,
            "groups": {g.value: self.groups.get(g, "none") for g in Group},
            "evidence": dict(self.evidence),
            "option_exists": list(self.option_exists),
            "dairy_kind": self.dairy_kind,
            "sugar_kind": self.sugar_kind,
            "protein_level": self.protein,
            "carb_load": self.load,
            "carb_facts": list(self.carb_facts),
            "carb_flags": list(self.carb_flags),
            **{k: v for k, v in added.items() if v and v != "none"},
        }

    def expected(self, profile: Profile, delivery: bool) -> str:
        """The expected rule code of ``profile`` in the given mode."""
        if delivery and profile in self.delivery:
            return self.delivery[profile]
        return self.expect[profile]


def _row(
    name: str,
    gloss: str,
    *,
    groups: str = "",
    protein: str,
    load: str,
    carb: str = "",
    expect: str,
    text: str = "",
    item_type: str = "dish",
    kind: str = "none",
    sugar: str = "other",
    delivery: str = "",
    notes: str = "",
    also: str = "",
    also_kind: str = "none",
    potato: bool = False,
    bread: str = "none",
    ruled_out: str = "",
    note: str = "",
) -> Row:
    """A :class:`Row` from the compact notation the table is written in.

    ``groups`` is ``group=role:evidence`` items joined by ``"; "``, with
    ``+opt`` after the role of a group the menu offers a way round.
    ``kind`` is the dairy kind and ``sugar`` the kind of added sugar, read
    only on a dish that has some. ``carb`` is
    Keton's facts, then ``|``, then its flags; ``load`` is the carb load.
    ``expect`` is thirteen codes in :class:`Profile`'s order; ``delivery`` is
    ``profile=code`` items for the profiles whose code differs in delivery
    mode; ``notes`` is ``profile=note,note`` items; ``also`` is the groups that
    may hide in a second part, and ``ruled_out`` those the menu's mark excludes.
    """
    roles: dict[str, str] = {}
    evidence: dict[str, str] = {}
    options: list[str] = []
    for item in filter(None, groups.split("; ")):
        head, _, words = item.partition(":")
        group, _, role = head.partition("=")
        if role.endswith(_OPTION_MARK):
            role = role.removesuffix(_OPTION_MARK)
            options.append(group)
        roles[group] = role
        if words:
            evidence[group] = words
    facts, _, flags = carb.partition("|")
    codes = expect.split()
    assert len(codes) == len(Profile), name
    return Row(
        name=name,
        gloss=gloss,
        text=text,
        item_type=item_type,
        groups=roles,
        evidence=evidence,
        option_exists=options,
        dairy_kind=kind,
        sugar_kind=sugar if "added_sugar" in roles else "none",
        protein=protein,
        load=load,
        carb_facts=facts.split(),
        carb_flags=flags.split(),
        expect=dict(zip(Profile, codes, strict=True)),
        delivery=dict(item.split("=") for item in delivery.split()),
        notes={
            profile: listed.split(",")
            for profile, listed in (item.split("=") for item in notes.split())
        },
        also=also.split(),
        also_kind=also_kind,
        potato=potato,
        bread=bread,
        ruled_out=ruled_out.split(),
        note=note,
    )


_BREAD = "gluten=removable:{0}; grains=removable:{0}; refined_grain=removable:{0}"
_DOUGH = "gluten=core:{0}; grains=core:{0}; refined_grain=core:{0}"
_MAYBE_FLOUR = "gluten=possible:{0}; grains=possible:{0}; refined_grain=possible:{0}"
_OFFERED = _BREAD.replace("removable", "removable+opt")

# keto low sugar protein dairy lactose gluten veg pesc shellfish vegan paleo whole
TABLE: tuple[Row, ...] = (
    _row(
        "סטייק אנטריקוט על הגריל",
        "Grilled entrecôte steak",
        groups="meat=core:אנטריקוט",
        protein="high",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P1 S0 S0 S0 X1 X1 S0 X1 S0 S0",
        note=(
            "The owner's decision 19: butter on a steak is a fact only when "
            "the menu writes it, because menus here usually do. Row 62 has "
            "it written."
        ),
    ),
    _row(
        "שניצל עוף עם צ'יפס",
        "Chicken schnitzel with fries",
        groups=_DOUGH.format("שניצל")
        + "; meat=core:עוף; egg=core:שניצל; deep_fried=removable:צ'יפס",
        protein="high",
        load="moderate",
        carb="keto_core coated fixed_carb_side",
        expect="R2 LM2 S0 P1 S0 S0 X1 X1 X1 S0 X1 X1 X1",
        delivery="low_carb=LX3",
        potato=True,
        note=(
            "An Israeli schnitzel is coated with beaten egg and "
            "breadcrumbs and fried in oil: egg is core, dairy is none. The fries are "
            "deep_fried and can be left off; how the schnitzel itself was "
            "fried is not written, which alone is possible. The "
            "coating is one moderate carbohydrate and the fries are a side: "
            "low carb swaps or halves the side."
        ),
    ),
    _row(
        "שניצל עוף אפוי בתנור",
        "Oven-baked chicken schnitzel",
        groups=_DOUGH.format("שניצל") + "; meat=core:עוף; egg=core:שניצל",
        protein="high",
        load="moderate",
        carb="keto_core coated",
        expect="R2 LS0 S0 P1 S0 S0 X1 X1 X1 S0 X1 X1 X1",
        note=(
            "A schnitzel alone: the coating is one moderate component, so "
            "it suits low carb and not keto. The menu says baked, so "
            "deep_fried is none."
        ),
    ),
    _row(
        "חומוס פטריות",
        "Hummus with mushrooms",
        text="חומוס, פטריות מוקפצות, טחינה",
        groups="legumes=core:חומוס",
        protein="medium",
        load="moderate",
        carb="carb_body",
        expect="R1 LS0 S0 P2 S0 S0 S0 S0 S0 S0 S0 X1 S0",
        notes="low_carb=low_carb_legumes",
        note=(
            "Hummus on a plate, no pita written: a legume body is one "
            "moderate component, so it suits low carb (with the note that "
            "some low-carb guides avoid legumes) and not keto. Tahini is in "
            "no group."
        ),
    ),
    _row(
        "פלאפל בפיתה",
        "Falafel in a pita",
        groups=_BREAD.format("פיתה") + "; legumes=core:פלאפל; deep_fried=core:פלאפל",
        protein="medium",
        load="moderate",
        carb="carb_body in_bread",
        expect="R1 LM2 S0 P2 S0 S0 M1 S0 S0 S0 S0 X1 X1",
        delivery="low_carb=LX3 gluten_free=X2",
        notes="low_carb=low_carb_legumes",
        also="gluten grains refined_grain",
        bread="ask_for_plate",
        note=(
            "Falafel is sold on a plate in many places: ask for it (D80). "
            "This menu line offers none, so delivery mode refuses. "
            "Flour in the falafel mix is usual too: the pita is removable, "
            "and the mix is a question of its own."
        ),
    ),
    _row(
        "שווארמה הודו",
        "Turkey shawarma",
        text="הגשה לבחירה: בפיתה / בלאפה / בצלחת [בחירת חובה]",
        groups=_OFFERED.format("פיתה") + "; meat=core:שווארמה הודו",
        protein="high",
        load="trace",
        carb="keto_core carb_choice keto_option_exists",
        expect="Y1 LM2 S0 P1 S0 S0 M1 X1 X1 S0 X1 M1 M1",
        note=(
            "A mandatory choice with a plate: the menu itself offers the "
            "way round, so delivery mode keeps it modifiable. Israeli "
            "shawarma comes with tahini, not yogurt: dairy is none."
        ),
    ),
    _row(
        "קבב טלה על האש",
        "Grilled lamb kebab",
        text="מוגש עם טחינה ועגבנייה צלויה",
        groups=_MAYBE_FLOUR.format("קבב") + "; meat=core:קבב טלה",
        protein="high",
        load="trace",
        carb="keto_core | check_binder",
        expect="Y6 LS0 S0 P1 S0 S0 M2 X1 X1 S0 X1 M2 M2",
        note=(
            "Two kebab recipes read both bind the meat with breadcrumbs: "
            "ask. Only one of the two adds date syrup, so added_sugar "
            "stays none."
        ),
    ),
    _row(
        "סלט יווני",
        "Greek salad",
        text="עגבנייה, מלפפון, זיתים, בצל סגול, גבינת פטה",
        groups="dairy=removable:גבינת פטה",
        kind="other",
        protein="medium",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P2 M1 M1 S0 S0 S0 S0 M1 M1 S0",
        delivery="dairy_free=X2 lactose_free=X2 vegan=X2 paleo=X2",
        note="Cheese on a salad is a topping: removable.",
    ),
    _row(
        "סלט קיסר עם חזה עוף",
        "Caesar salad with chicken breast",
        text="חסה רומית, קרוטונים, פרמזן, רוטב קיסר",
        groups="dairy=removable:פרמזן; "
        + _BREAD.format("קרוטונים")
        + "; meat=removable:חזה עוף; fish_seafood=possible:רוטב קיסר"
        + "; egg=possible:רוטב קיסר",
        kind="low_lactose",
        protein="high",
        load="trace",
        carb="keto_core carb_base_or_topping",
        expect="Y3 LM2 S0 P1 M1 S0 M1 M1 M1 S0 M1 M1 M1",
        delivery=(
            "keto=R7 low_carb=LX3 dairy_free=X2 gluten_free=X2 "
            "vegetarian=X2 pescatarian=X2 vegan=X2 paleo=X2 whole_food=X2"
        ),
        notes="lactose_free=low_lactose",
        note=(
            "Parmesan is a hard cheese with almost no lactose: lactose-free "
            "reads suitable, with a note. Caesar dressing usually holds "
            "anchovy and egg, and neither is written: possible. The "
            "chicken is added on top: removable."
        ),
    ),
    _row(
        "שקשוקה",
        "Shakshuka",
        text="שתי ביצים ברוטב עגבניות ופלפלים, מוגשת עם לחם",
        groups=_BREAD.format("לחם") + "; egg=core:ביצים",
        protein="medium",
        load="moderate",
        carb="keto_core fixed_carb_side",
        expect="Y1 LM2 S0 P2 S0 S0 M1 S0 S0 S0 X1 M1 M1",
        delivery="keto=R7 low_carb=LX3 gluten_free=X2 paleo=X2 whole_food=X2",
        note=(
            "A tomato-sauce body is a moderate carbohydrate (inference "
            "from USDA's cup of tomato sauce with onions, 24 g). Sugar in "
            "a tomato sauce is not on the short list, so added_sugar is "
            "none."
        ),
    ),
    _row(
        "פיצה מרגריטה",
        "Pizza Margherita",
        text="רוטב עגבניות, מוצרלה, בזיליקום",
        groups="dairy=core:מוצרלה; " + _DOUGH.format("פיצה"),
        kind="low_lactose",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P2 X1 S0 X1 S0 S0 S0 X1 X1 X1",
        notes="lactose_free=low_lactose",
        note=(
            "The owner's ruling: a pizza is built around its cheese. With "
            "no cheese-less or vegan-cheese option on the menu, dairy is "
            "core and the app suggests another dish. Mozzarella has little "
            "lactose: lactose-free accepts it, with a note."
        ),
    ),
    _row(
        "פסטה טרייה ברוטב שמנת ופטריות",
        "Fresh pasta in a mushroom cream sauce",
        groups="dairy=core:שמנת; "
        + _DOUGH.format("פסטה")
        + "; egg=possible:פסטה טרייה",
        kind="other",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P3 X1 X1 X1 S0 S0 S0 X1 X1 X1",
        note=(
            "A cream sauce is made ahead and the dish is cooked in it: "
            "core. Fresh pasta is usually an egg dough: egg is possible."
        ),
    ),
    _row(
        "פנה ארביאטה",
        "Penne arrabbiata",
        text="רוטב עגבניות חריף, שום, פטרוזיליה",
        groups=_DOUGH.format("פנה"),
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P3 S0 S0 X1 S0 S0 S0 S0 X1 X1",
        note="A dry pasta shape needs no egg: egg is none.",
    ),
    _row(
        "המבורגר 200 גרם",
        "200 g burger",
        text=(
            "בלחמנייה, עם חסה, עגבנייה ומיונז. תוספת לבחירה: צ'יפס / סלט ירוק "
            "[בחירת חובה]. תוספת גבינה 6 ₪ [תוספת אופציונלית בתשלום]"
        ),
        groups=_BREAD.format("לחמנייה")
        + "; meat=core:המבורגר; egg=removable:מיונז"
        + "; deep_fried=removable+opt:צ'יפס",
        protein="high",
        load="trace",
        carb="keto_core in_bread carb_choice",
        expect="Y2 LM2 S0 P1 S0 S0 M1 X1 X1 S0 X1 M1 M1",
        delivery="keto=R7 low_carb=LX3 gluten_free=X2 paleo=X2 whole_food=X2",
        notes="paleo=paleo_potato",
        potato=True,
        note=(
            "The paid optional cheese is ignored: dairy is none. The side "
            "is a mandatory choice with a salad, so deep_fried is removable "
            "with an option; the bun has no option. Mayonnaise is egg."
        ),
    ),
    _row(
        "המבורגר בייקון וצ'דר",
        "Bacon and cheddar burger",
        text="בלחמנייה, עם חסה ובצל",
        groups="dairy=removable:צ'דר; "
        + _BREAD.format("לחמנייה")
        + "; meat=core:המבורגר; processed_meat=removable:בייקון",
        kind="low_lactose",
        protein="high",
        load="trace",
        carb="keto_core in_bread",
        expect="Y2 LM2 S0 P1 M1 S0 M1 X1 X1 S0 X1 M1 M1",
        delivery=(
            "keto=R7 low_carb=LX3 dairy_free=X2 gluten_free=X2 paleo=X2 whole_food=X2"
        ),
        notes="lactose_free=low_lactose paleo=paleo_processed_meat",
        note=(
            "A slice laid on a burger is removable, cheese or bacon. Paleo "
            "versions differ on bacon: a note, not a refusal."
        ),
    ),
    _row(
        "טוסט גבינה צהובה",
        "Yellow-cheese toastie",
        groups="dairy=core:גבינה צהובה; " + _DOUGH.format("טוסט"),
        kind="low_lactose",
        protein="medium",
        load="high",
        carb="in_bread",
        expect="R4 LX1 S0 P2 X1 S0 X1 S0 S0 S0 X1 X1 X1",
        notes="lactose_free=low_lactose",
        note=(
            "The bread is the dish, as in every sandwich, and here it is "
            "cooked with the cheese too. Bread that is the dish is a high "
            "carb load."
        ),
        bread="is_the_dish",
    ),
    _row(
        "סביח בפיתה",
        "Sabich in a pita",
        text="חציל מטוגן, ביצה קשה, טחינה, סלט קצוץ",
        groups=_BREAD.format("פיתה")
        + "; egg=removable:ביצה קשה; deep_fried=possible:חציל מטוגן",
        protein="medium",
        load="trace",
        carb="keto_core in_bread | check_coating",
        expect="Y2 LM2 S0 P2 S0 S0 M1 S0 S0 S0 M1 M1 M1",
        delivery="keto=R7 low_carb=LX3 gluten_free=X2 vegan=X2 paleo=X2 whole_food=X2",
        bread="ask_for_plate",
        note=(
            "A sabich plate is the same dish without bread: ask for it. Leaving the "
            "egg out is reasoning only: no source was read for it. How the "
            "aubergine was fried is not written: possible."
        ),
    ),
    _row(
        "פילה סלמון בתנור",
        "Oven-baked salmon fillet",
        text="עם ירקות ירוקים ולימון",
        groups="fish_seafood=core:סלמון",
        protein="high",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P1 S0 S0 S0 X1 S0 S0 X1 S0 S0",
        note=(
            "Butter on fish and vegetables is unsourced, so dairy stays "
            "none here: unknown, not known to be absent."
        ),
    ),
    _row(
        "מולים בחמאה ושום",
        "Mussels in butter and garlic",
        groups="dairy=core:חמאה; fish_seafood=core:מולים; shellfish=core:מולים",
        kind="butter",
        protein="high",
        load="trace",
        carb="keto_core | small_portion",
        expect="G1 LS0 S0 P1 X1 S0 S0 X1 S0 X1 X1 S0 S0",
        notes="paleo=paleo_butter",
        note=(
            "The dish is cooked in butter: core dairy for dairy-free and "
            "vegan, while butter's lactose is a trace. Paleo reads the kind: "
            "butter depends on the version."
        ),
    ),
    _row(
        "דאל עדשים כתומות",
        "Red lentil dal",
        text="מבושל בגהי עם כורכום וכמון",
        groups="dairy=core:גהי; legumes=core:עדשים",
        kind="clarified",
        protein="medium",
        load="moderate",
        carb="carb_body",
        expect="R1 LS0 S0 P2 X1 S0 S0 S0 S0 S0 X1 X1 S0",
        notes="low_carb=low_carb_legumes",
        note=(
            "Ghee is dairy for dairy-free and vegan. Paleo accepts ghee and "
            "refuses this dish for its lentils alone."
        ),
    ),
    _row(
        "פיש אנד צ'יפס",
        "Fish and chips",
        text="פילה בקלה מטוגן בבלילת בירה, צ'יפס",
        groups=_DOUGH.format("בלילת בירה")
        + "; fish_seafood=core:בקלה; deep_fried=core:צ'יפס",
        protein="high",
        load="moderate",
        carb="keto_core coated fixed_carb_side",
        expect="R2 LM2 S0 P1 S0 S0 X1 X1 S0 S0 X1 X1 X1",
        delivery="low_carb=LX3",
        potato=True,
    ),
    _row(
        "פאד תאי טופו",
        "Tofu pad thai",
        text="אטריות אורז, טופו, ביצה, נבטים, בוטנים",
        groups="gluten=possible:פאד תאי; grains=core:אטריות אורז"
        + "; refined_grain=core:אטריות אורז; legumes=core:טופו"
        + "; fish_seafood=possible:פאד תאי"
        + "; shellfish=possible:פאד תאי; egg=removable:ביצה"
        + "; added_sugar=possible:פאד תאי",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 M2 P2 S0 S0 M2 M2 S0 M2 M1 X1 X1",
        delivery="vegan=X2",
        note=(
            "The standard recipe holds fish sauce, dried shrimp and palm "
            "sugar, and none is written: fish_seafood and added_sugar are "
            "possible, and gluten where soy sauce replaces the fish sauce. "
            "The tofu is cooked in: core. A noodle dish is made without "
            "its egg when the diner asks."
        ),
    ),
    _row(
        "עוף בטריאקי עם אורז לבן",
        "Teriyaki chicken with white rice",
        groups="gluten=core:טריאקי; grains=removable:אורז לבן"
        + "; refined_grain=removable:אורז לבן; legumes=core:טריאקי"
        + "; meat=core:עוף; added_sugar=core:טריאקי",
        protein="high",
        load="trace",
        carb="keto_core sweet_or_starch_cooked_in fixed_carb_side",
        expect="R3 LX2 X1 P1 S0 S0 X1 X1 X1 S0 X1 X1 X1",
        note=(
            "Teriyaki is soy sauce, mirin and sugar, glazed on while the "
            "meat cooks. Sugar is the first thing low carb drops, so it is "
            "refused by low carb as by keto, though the glaze is few "
            "grams. Here soy sauce is the dish's identity: core gluten."
        ),
    ),
    _row(
        "עוף פריך ברוטב חמוץ מתוק",
        "Crispy chicken in sweet-and-sour sauce",
        text="נתחי עוף בציפוי פריך",
        groups=_MAYBE_FLOUR.format("ציפוי פריך")
        + "; meat=core:עוף; added_sugar=core:חמוץ מתוק"
        + "; deep_fried=possible:ציפוי פריך",
        protein="high",
        load="high",
        carb="keto_core coated sweet_or_starch_cooked_in",
        expect="R2 LX1 X1 P1 S0 S0 M2 X1 X1 S0 X1 X1 X1",
        note=(
            "A coating and a sweet sauce are two components that cannot be "
            "removed: a high carb load. The coating may be wheat flour or "
            "starch, fried in deep oil or not: possible."
        ),
    ),
    _row(
        "כנפיים על הגריל",
        "Grilled chicken wings",
        text="רוטב צ'ילי מתוק בצד",
        groups="meat=core:כנפיים; added_sugar=removable:צ'ילי מתוק",
        protein="high",
        load="trace",
        carb="keto_core sweet_sauce_separable",
        expect="Y3 LM1 M1 P1 S0 S0 S0 X1 X1 S0 X1 M1 M1",
        delivery="keto=R7 low_carb=LX3 no_added_sugar=X2 paleo=X2 whole_food=X2",
        note=(
            "A sweet sauce on the side: low carb leaves it off, as keto "
            "does. In delivery mode the profiles follow Keton's own tree, "
            "which refuses a change the menu does not offer."
        ),
    ),
    _row(
        "כנפיים חריפות",
        "Hot wings",
        groups=_MAYBE_FLOUR.format("כנפיים חריפות")
        + "; meat=core:כנפיים; deep_fried=possible:כנפיים חריפות",
        protein="high",
        load="trace",
        carb="keto_core | check_coating",
        expect="Y6 LS0 S0 P1 S0 S0 M2 X1 X1 S0 X1 M2 M2",
        note="Hot wings are fried in some kitchens and baked in others.",
    ),
    _row(
        "נקניקיות מרגז עם פירה",
        "Merguez sausages with mashed potato",
        groups="dairy=possible:פירה; "
        + _MAYBE_FLOUR.format("נקניקיות")
        + "; meat=core:נקניקיות מרגז; processed_meat=core:נקניקיות"
        + "; added_sugar=possible:נקניקיות",
        kind="other",
        sugar="other",
        protein="high",
        load="trace",
        carb="keto_core fixed_carb_side",
        expect="Y1 LM2 M2 P1 M2 M2 M2 X1 X1 S0 X1 M2 X1",
        delivery="keto=R7 low_carb=LX3",
        notes="paleo=paleo_processed_meat,paleo_potato",
        potato=True,
        note=(
            "Mashed potato usually holds butter or milk: dairy is "
            "possible, and the heavier kind is recorded. Processed meats "
            "are a named hidden source of gluten: ask. Some hold sugar: ask, "
            "and keto does not (the owner, 2026-12-24). Paleo no longer "
            "refuses a sausage; it adds a note."
        ),
    ),
    _row(
        "חמין של שבת",
        "Sabbath cholent",
        text="בשר בקר, תפוחי אדמה, שעועית, חיטה, ביצה",
        groups="gluten=core:חיטה; grains=core:חיטה; legumes=core:שעועית"
        + "; meat=core:בשר בקר; egg=removable:ביצה"
        + "; processed_meat=possible:חמין",
        protein="high",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P1 S0 S0 X1 X1 X1 S0 X1 X1 M2",
        potato=True,
        note=(
            "Wheat berries are a whole grain: grains and gluten, not "
            "refined_grain. A sausage in a cholent is background knowledge "
            "only: unsourced."
        ),
    ),
    _row(
        "מג'דרה",
        "Mujadara",
        text="אורז ועדשים עם בצל מטוגן",
        groups="grains=core:אורז; refined_grain=core:אורז; legumes=core:עדשים"
        + "; deep_fried=removable:בצל מטוגן",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P2 S0 S0 S0 S0 S0 S0 S0 X1 X1",
        note=(
            "Rice is the body, with lentils: a high carb load. Plain rice "
            "is white rice. The text says rice, so this is not the bulgur "
            "version: gluten is none."
        ),
    ),
    _row(
        "קערת אורז מלא וירקות",
        "Brown rice and vegetable bowl",
        text="ירקות צלויים, טחינה",
        groups="grains=core:אורז מלא",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P3 S0 S0 S0 S0 S0 S0 S0 X1 S0",
        note="Brown rice is a grain and not a refined one.",
    ),
    _row(
        "סלט קינואה",
        "Quinoa salad",
        text="עשבי תיבול, שקדים, לימון ושמן זית",
        groups="grains=core:קינואה",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P3 S0 S0 S0 S0 S0 S0 S0 X1 S0",
        note=(
            "Quinoa is named as naturally gluten-free by the Celiac "
            "Disease Foundation. Paleo counts it as a grain."
        ),
    ),
    _row(
        "חזה עוף בחרדל ודבש",
        "Chicken breast in honey and mustard",
        groups="meat=core:חזה עוף; honey=core:דבש",
        protein="high",
        load="trace",
        carb="keto_core sweet_or_starch_cooked_in",
        expect="R3 LX2 X1 P1 S0 S0 S0 X1 X1 S0 X1 S0 S0",
        notes="paleo=paleo_honey",
        note=(
            "Honey is its own group, never repeated as added_sugar. No "
            "added sugar, vegan and low carb refuse a honey glaze. Paleo "
            "versions differ on honey: a note. Whole food accepts it."
        ),
    ),
    _row(
        "יוגורט עם גרנולה ודבש",
        "Yogurt with granola and honey",
        groups="dairy=core:יוגורט; gluten=possible:גרנולה"
        + "; grains=removable:גרנולה; honey=removable:דבש"
        + "; added_sugar=removable:גרנולה",
        kind="other",
        protein="medium",
        load="moderate",
        carb="keto_core carb_base_or_topping",
        expect="Y3 LM1 M1 P2 X1 X1 M2 S0 S0 S0 X1 X1 M1",
        delivery="keto=R7 low_carb=LX3 no_added_sugar=X2 whole_food=X2",
        note=(
            "Ordinary oats are usually contaminated with wheat: gluten is "
            "possible. Granola is sweetened by its recipe, so added_sugar "
            "takes the granola's own role. Yogurt is one moderate "
            "carbohydrate."
        ),
    ),
    _row(
        "בקלאווה",
        "Baklava",
        groups="dairy=possible:בקלאווה; "
        + _DOUGH.format("בקלאווה")
        + "; honey=possible:בקלאווה; added_sugar=core:בקלאווה",
        kind="butter",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P3 M2 S0 X1 S0 S0 S0 M2 X1 X1",
        notes="dairy_free=dairy_cooking_fat",
        note=(
            "Filo layers are separated by melted butter, or by oil in a "
            "parve kitchen, and the syrup may hold honey: both possible."
        ),
    ),
    _row(
        "עוגת גבינה אפויה",
        "Baked cheesecake",
        groups="dairy=core:גבינה; "
        + _MAYBE_FLOUR.format("עוגת")
        + "; egg=possible:עוגת גבינה אפויה; added_sugar=core:עוגת",
        kind="other",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P3 X1 X1 M2 S0 S0 S0 X1 X1 X1",
        note=(
            "A baked cheesecake is set by its eggs: gelatin is none. A "
            "cold or glazed one would be possible."
        ),
    ),
    _row(
        "פנה קוטה",
        "Panna cotta",
        text="שמנת מתוקה, רוטב פירות יער",
        groups="dairy=core:שמנת; added_sugar=core:שמנת מתוקה"
        + "; gelatin=possible:פנה קוטה",
        kind="other",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P3 X1 X1 S0 M2 S0 S0 X1 X1 X1",
        note=(
            "Panna cotta is set with gelatin, which every vegetarian "
            "standard read excludes: a vegetarian asks what it is set with. "
            "Kosher or parve does not answer it. A pescatarian does not "
            "avoid gelatin of an unnamed source (the owner's decision 8)."
        ),
    ),
    _row(
        "חביתת ירק",
        "Herb omelette",
        groups="egg=core:חביתת",
        protein="medium",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P2 S0 S0 S0 S0 S0 S0 X1 S0 S0",
        note="An omelette fried in a pan is not deep_fried.",
    ),
    _row(
        "סלט טונה",
        "Tuna salad",
        text="טונה, מיונז, בצל ירוק, סלרי",
        groups="fish_seafood=core:טונה; egg=core:מיונז",
        protein="high",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P1 S0 S0 S0 X1 S0 S0 X1 S0 S0",
        note=(
            "Mayonnaise is egg, not dairy. Mixed in before the order it is "
            "core; spread on a bun it is removable."
        ),
    ),
    _row(
        "רול סלמון אבוקדו",
        "Salmon and avocado roll",
        text="8 יחידות, אורז סושי, אצה",
        groups="grains=core:אורז סושי; refined_grain=core:אורז סושי"
        + "; fish_seafood=core:סלמון; added_sugar=possible:אורז סושי",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 M2 P2 S0 S0 S0 X1 S0 S0 X1 X1 X1",
        note=(
            "The soy sauce on the table is not part of the dish: gluten is "
            "none. Sushi rice is cooked with vinegar, sugar and salt, and "
            "is on the short list of sugar worth a question."
        ),
    ),
    _row(
        "מרק בצל",
        "Onion soup",
        text="עם קרוטון וגבינה מוקרמת",
        groups="dairy=removable:גבינה מוקרמת; "
        + _BREAD.format("קרוטון")
        + "; meat=possible:מרק בצל",
        kind="other",
        protein="low",
        load="moderate",
        carb="carb_base_or_topping | check_sugar_or_starch",
        expect="Y3 LM2 S0 P3 M1 M1 M1 M2 M2 S0 M1 M1 M1",
        delivery=(
            "keto=R7 low_carb=LX3 dairy_free=X2 lactose_free=X2 "
            "gluten_free=X2 vegan=X2 "
            "paleo=X2 whole_food=X2"
        ),
        also="dairy gluten grains refined_grain",
        also_kind="other",
        note=(
            "Beef stock is the most common base of onion soup: meat is "
            "possible. A body of cooked onion is a moderate carbohydrate "
            "(inference). The crouton and the cheese can go; the soup under "
            "them may be thickened with flour and butter: ask as well."
        ),
    ),
    _row(
        "מרק היום",
        "Soup of the day",
        protein="unknown",
        load="unknown",
        carb="missing_info",
        expect="Y5 LM3 M3 P4 M3 M3 M3 M3 M3 M3 M3 M3 M3",
        note=(
            "Nothing is known, so no group can be set. Keton's "
            "missing_info makes low carb and every avoidance profile ask."
        ),
    ),
    _row(
        "קפה הפוך",
        "Cappuccino",
        text="חלב לבחירה: רגיל / סויה / שיבולת שועל [בחירת חובה]",
        item_type="drink",
        groups="dairy=removable+opt:חלב; gluten=removable+opt:שיבולת שועל"
        + "; grains=removable+opt:שיבולת שועל; legumes=removable+opt:סויה",
        kind="other",
        protein="low",
        load="trace",
        carb="adjustable_drink",
        expect="Y4 LS0 S0 P0 M1 M1 M1 S0 S0 S0 M1 M1 S0",
        delivery="keto=R7",
        note=(
            "Each milk is one option of a mandatory choice. Milk in a "
            "coffee is a trace for low carb. Oats may carry gluten, and "
            "another milk avoids them. A known gap: every group has an "
            "option without it, yet no single milk here suits paleo."
        ),
    ),
    _row(
        "לימונדה",
        "Lemonade",
        item_type="drink",
        groups="added_sugar=core:לימונדה",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P0 S0 S0 S0 S0 S0 S0 S0 X1 X1",
    ),
    _row(
        "קולה זירו",
        "Cola zero",
        item_type="drink",
        protein="low",
        load="trace",
        carb="| gray_keto",
        expect="G3 LS0 S0 P0 S0 S0 S0 S0 S0 S0 S0 S0 S0",
        note=(
            "Non-caloric sweeteners are not added sugar and are not "
            "tracked, so no added sugar and whole food read suitable."
        ),
    ),
    _row(
        "בירה מהחבית",
        "Draught beer",
        item_type="drink",
        groups="gluten=core:בירה; grains=core:בירה",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P0 S0 S0 X1 S0 S0 S0 S0 X1 S0",
        note=(
            "Regular beer is refused by every low-carb source read. Its "
            "grams are unsourced: the USDA list read holds light beer only."
        ),
    ),
    _row(
        "טחינה",
        "Tahini",
        item_type="dip",
        protein="low",
        load="trace",
        carb="keto_core",
        expect="G2 LS0 S0 P0 S0 S0 S0 S0 S0 S0 S0 S0 S0",
        note="Sesame is a seed: tahini is in none of the fourteen groups.",
    ),
    _row(
        "לבנה עם זעתר",
        "Labneh with za'atar",
        item_type="dip",
        groups="dairy=core:לבנה",
        kind="other",
        protein="low",
        load="trace",
        carb="keto_core",
        expect="G2 LS0 S0 P0 X1 X1 S0 S0 S0 S0 X1 X1 S0",
    ),
    _row(
        "עמבה",
        "Amba (pickled mango sauce)",
        item_type="dip",
        protein="low",
        load="moderate",
        carb="carb_body",
        expect="R5 LS0 S0 P0 S0 S0 S0 S0 S0 S0 S0 S0 S0",
        note=(
            "A fruit dip is at most one moderate component. Sugar in a "
            "pickle is not on the short list: added_sugar is none."
        ),
    ),
    _row(
        "דיל פיצה ושתייה",
        "Pizza and drink deal",
        text="פיצה משפחתית ובקבוק שתייה לבחירה",
        item_type="deal",
        groups="dairy=core:פיצה; "
        + _DOUGH.format("פיצה")
        + "; added_sugar=removable+opt:שתייה",
        kind="other",
        protein="medium",
        load="high",
        carb="carb_choice",
        expect="R6 LX1 M1 P2 X1 X1 X1 S0 S0 S0 X1 X1 X1",
        note=(
            "A pizza has cheese unless the menu says otherwise, and the "
            "cheese is built in. The drink is a choice, and one option "
            "has no sugar."
        ),
    ),
    _row(
        'סכו"ם חד פעמי',
        "Disposable cutlery",
        item_type="not_a_dish",
        protein="unknown",
        load="unknown",
        expect="N1 N1 N1 N1 N1 N1 N1 N1 N1 N1 N1 N1 N1",
    ),
    _row(
        "כרובית מטוגנת",
        "Fried cauliflower",
        text="עם טחינה ולימון",
        groups=_MAYBE_FLOUR.format("כרובית מטוגנת") + "; deep_fried=possible:מטוגנת",
        protein="low",
        load="trace",
        carb="keto_core | check_coating",
        expect="Y6 LS0 S0 P3 S0 S0 M2 S0 S0 S0 S0 M2 M2",
        note="How it was fried is not written: ask (the owner's answer c07).",
    ),
    _row(
        "חציל שרוף על האש",
        "Fire-roasted aubergine",
        text="טחינה גולמית, שמן זית, פטרוזיליה",
        protein="low",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P3 S0 S0 S0 S0 S0 S0 S0 S0 S0",
    ),
    _row(
        "המבורגר טבעוני",
        "Vegan burger",
        text="קציצה מן הצומח בלחמנייה, חסה, עגבנייה, חמוצים",
        groups=_BREAD.format("לחמנייה") + "; legumes=possible:קציצה מן הצומח",
        protein="medium",
        load="unknown",
        carb="in_bread",
        expect="R4 LM2 S0 P2 S0 S0 M1 S0 S0 S0 S0 M1 M1",
        delivery="low_carb=LX3 gluten_free=X2 paleo=X2 whole_food=X2",
        note=(
            "The menu's own word wins: vegan sets meat, fish_seafood, egg, "
            "dairy, honey and gelatin to none. What a plant patty is made "
            "of is not written, so its carb load is unknown."
        ),
    ),
    _row(
        "פיצה ללא גלוטן",
        "Gluten-free pizza",
        text="בצק ללא גלוטן, רוטב עגבניות, מוצרלה",
        groups="dairy=core:מוצרלה; grains=core:בצק; refined_grain=core:בצק",
        kind="low_lactose",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P2 X1 S0 S0 S0 S0 S0 X1 X1 X1",
        notes="lactose_free=low_lactose",
        note=(
            "The menu's own word wins: gluten is none, and the app says "
            "that no gluten ingredients are listed. It is still a "
            "preference, never a promise for coeliac disease."
        ),
    ),
    _row(
        "סלט ניסואז",
        "Niçoise salad",
        text="טונה, ביצה קשה, שעועית ירוקה, תפוחי אדמה, זיתים",
        groups="fish_seafood=removable:טונה; egg=removable:ביצה קשה",
        protein="medium",
        load="trace",
        carb="keto_core carb_base_or_topping",
        expect="Y3 LM2 S0 P2 S0 S0 S0 M1 S0 S0 M1 S0 S0",
        delivery="keto=R7 low_carb=LX3 vegetarian=X2 vegan=X2",
        notes="paleo=paleo_potato",
        potato=True,
        note=(
            "Green beans are a vegetable, not legumes. A potato is not a "
            "grain, and paleo versions differ on it: a note."
        ),
    ),
    _row(
        "טופו מוקפץ עם ירקות",
        "Stir-fried tofu with vegetables",
        text="ברוטב סויה וג'ינג'ר",
        groups="gluten=possible:רוטב סויה; legumes=core:טופו"
        + "; fish_seafood=possible:מוקפץ"
        + "; shellfish=possible:מוקפץ; added_sugar=possible:מוקפץ",
        protein="high",
        load="trace",
        carb="keto_core | check_sugar_or_starch",
        expect="Y6 LS0 M2 P1 S0 S0 M2 M2 S0 M2 M2 X1 M2",
        note=(
            "Soy sauce is a gluten ingredient. As a seasoning, not the "
            "dish's identity, its role is possible: gluten-free asks (the "
            "owner's decision 6). An Asian stir-fry sauce often holds "
            "sugar and oyster sauce (shellfish), and neither is written. Firm tofu as "
            "the body is high protein."
        ),
    ),
    _row(
        "תפוח אדמה אפוי",
        "Baked potato",
        text="עם שמנת חמוצה ועירית",
        groups="dairy=removable:שמנת חמוצה",
        kind="other",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P3 M1 M1 S0 S0 S0 S0 M1 M1 S0",
        delivery="dairy_free=X2 lactose_free=X2 vegan=X2 paleo=X2",
        notes="paleo=paleo_potato",
        potato=True,
        note=(
            "A baked potato is 64 g of carbohydrate (USDA): a high carb "
            "load. Paleo versions differ on white potatoes: a note."
        ),
    ),
    _row(
        "צ'יפס",
        "French fries",
        groups=_MAYBE_FLOUR.format("צ'יפס") + "; deep_fried=core:צ'יפס",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P3 S0 S0 M2 S0 S0 S0 S0 M2 X1",
        notes="paleo=paleo_potato",
        potato=True,
        note=(
            "Fries with a flour coating are a named hidden source of "
            "gluten: ask. Whether the fryer is shared is not known."
        ),
    ),
    _row(
        "בייגל סלמון מעושן",
        "Smoked salmon bagel",
        text="גבינת שמנת, בצל סגול, צלפים",
        groups="dairy=removable:גבינת שמנת; "
        + _DOUGH.format("בייגל")
        + "; fish_seafood=core:סלמון מעושן",
        kind="other",
        protein="medium",
        load="high",
        carb="in_bread",
        expect="R4 LX1 S0 P2 M1 M1 X1 X1 S0 S0 X1 X1 X1",
        delivery="dairy_free=X2 lactose_free=X2",
        bread="is_the_dish",
        note=(
            "Smoked fish is fish_seafood, never processed_meat. The bagel is "
            "the dish (D80); the cream cheese in it can still be left out."
        ),
    ),
    _row(
        "קערת אסאי",
        "Açaí bowl",
        text=(
            "תוספות: גרנולה, דבש (מסומנות מראש, אפשר להסיר). "
            "חמאת בוטנים 5 ₪ [תוספת אופציונלית בתשלום]"
        ),
        groups="gluten=removable+opt:גרנולה; grains=removable+opt:גרנולה"
        + "; honey=removable+opt:דבש; added_sugar=removable+opt:גרנולה",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 M1 P3 S0 S0 M1 S0 S0 S0 M1 M1 M1",
        notes="paleo=paleo_honey",
        note=(
            "Toppings ticked by default are in the dish, and the diner can "
            "untick them: removable with an option. The paid peanut butter "
            "is not ticked, so legumes is none. A known cost: the written "
            "granola hides a possible sugar in the açaí base."
        ),
    ),
    _row(
        "פיצה פטריות וזיתים",
        "Mushroom and olive pizza",
        text=(
            "רוטב עגבניות, מוצרלה, פטריות, זיתים. "
            "ניתן להזמין עם גבינה טבעונית או ללא גבינה"
        ),
        groups="dairy=removable+opt:מוצרלה; " + _DOUGH.format("פיצה"),
        kind="low_lactose",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P2 M1 S0 X1 S0 S0 S0 M1 X1 X1",
        notes="lactose_free=low_lactose",
        note=(
            "The menu itself offers a vegan cheese or no cheese: the only "
            "way pizza cheese becomes removable. The app then points at "
            "the menu's option."
        ),
    ),
    _row(
        "סטייק סינטה",
        "Sirloin steak",
        text="מוגש עם חמאת שום מעל",
        groups="dairy=removable:חמאת שום; meat=core:סינטה",
        kind="butter",
        protein="high",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P1 M1 S0 S0 X1 X1 S0 X1 S0 S0",
        delivery="dairy_free=X2",
        notes="dairy_free=dairy_cooking_fat paleo=paleo_butter",
        note=(
            "A steak finished with butter: a discrete part added at the "
            "end, so removable. Dairy-free leaves it off; paleo keeps the "
            "dish and notes that versions differ on butter."
        ),
    ),
    _row(
        "חזה עוף צלוי בגהי",
        "Chicken breast roasted in ghee",
        text="עם כרובית צלויה ועשבי תיבול",
        groups="dairy=core:גהי; meat=core:חזה עוף",
        kind="clarified",
        protein="high",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P1 X1 S0 S0 X1 X1 S0 X1 S0 S0",
        note=(
            "Ghee is allowed by the paleo versions that name it, bar one: "
            "paleo reads suitable, with no note. Dairy-free and vegan "
            "still count ghee as dairy."
        ),
    ),
    _row(
        "מרק מיסו",
        "Miso soup",
        text="טופו, אצות ובצל ירוק",
        groups="legumes=core:מיסו; fish_seafood=possible:מרק מיסו",
        protein="low",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P3 S0 S0 S0 M2 S0 S0 M2 X1 S0",
        note=(
            "Miso soup is miso in a dashi stock, usually made with bonito "
            "or dried sardines; a kelp or shiitake dashi is vegetarian. "
            "Pescatarian needs no question. Gluten in miso is unsourced "
            "and not flagged."
        ),
    ),
    _row(
        "עראייס",
        "Arayes",
        text="פיתה ממולאת בבשר טלה טחון, צלויה על הגריל",
        groups=_DOUGH.format("פיתה") + "; meat=core:בשר טלה",
        protein="high",
        load="high",
        carb="in_bread",
        expect="R4 LX1 S0 P1 S0 S0 X1 X1 X1 S0 X1 X1 X1",
        note=(
            "The meat is cooked inside the pita, so the pita is built in: "
            "there is no plate version to suggest."
        ),
        bread="is_the_dish",
    ),
    _row(
        "שווארמה עוף בפיתה",
        "Chicken shawarma in a pita",
        text="עם חומוס, טחינה וסלט. מוגשת גם בצלחת, בתוספת מחיר",
        groups=_OFFERED.format("פיתה")
        + "; legumes=removable:חומוס; meat=core:שווארמה עוף",
        protein="high",
        load="trace",
        carb="keto_core in_bread keto_option_exists",
        expect="Y2 LM2 S0 P1 S0 S0 M1 X1 X1 S0 X1 M1 M1",
        delivery="paleo=X2",
        note=(
            "The menu sells the plate version, at a higher price: the "
            'pita is swappable and the waiter line is "order the plate '
            'version". The hummus spread has no option, so in delivery '
            "mode paleo refuses."
        ),
    ),
    _row(
        "חלה",
        "Challah",
        text="חלה קלועה טרייה",
        groups=_DOUGH.format("חלה")
        + "; egg=core:חלה; honey=possible:חלה; added_sugar=core:חלה",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P3 S0 S0 X1 S0 S0 S0 X1 X1 X1",
        note=(
            "Challah is made with eggs, white flour, sugar and oil, and "
            "is always parve: egg and added_sugar are core, dairy is none. "
            'A "water challah" has no eggs. Honey varies.'
        ),
    ),
    _row(
        "קערת טופו וירקות",
        "Tofu and vegetable bowl",
        text="טופו צרוב, ברוקולי, כרוב, אבוקדו ושומשום",
        groups="legumes=core:טופו",
        protein="high",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P1 S0 S0 S0 S0 S0 S0 S0 X1 S0",
        note=(
            "Half a cup of firm tofu is about 22 g of protein (USDA), so "
            "tofu as the body is high. Tofu is a legume for paleo, and "
            "low in carbohydrate: no low-carb note."
        ),
    ),
    _row(
        "ג'לי פירות",
        "Fruit jelly",
        groups="added_sugar=core:ג'לי; gelatin=core:ג'לי",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P3 S0 S0 S0 X1 S0 S0 X1 X1 X1",
        note=(
            "A jelly is made of gelatin, from animal bone and skin: core. "
            "A menu that says agar or vegan sets it to none."
        ),
    ),
    _row(
        "שוקו חם עם מרשמלו",
        "Hot chocolate with marshmallows",
        item_type="drink",
        groups="dairy=possible:שוקו; added_sugar=core:שוקו"
        + "; gelatin=removable:מרשמלו",
        kind="other",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P0 M2 M2 S0 M1 S0 S0 M1 X1 X1",
        delivery="vegetarian=X2 vegan=X2",
        note=(
            "Marshmallows are gelatin, and here a topping: removable. The milk "
            "of a hot chocolate is usual and not written, so it is asked about "
            "(the owner, 2026-12-24, D96)."
        ),
    ),
    _row(
        "מרק עדשים",
        "Lentil soup",
        text="עדשים כתומות, גזר, כמון ולימון",
        groups="legumes=core:עדשים; meat=possible:מרק",
        protein="medium",
        load="moderate",
        carb="carb_body",
        expect="R1 LS0 S0 P2 S0 S0 S0 M2 M2 S0 M2 X1 S0",
        notes="low_carb=low_carb_legumes",
        note=(
            "A soup with no meat named may still be made on a meat or "
            "chicken stock: ask. A legume soup is one moderate component: "
            "it suits low carb and not keto."
        ),
    ),
    _row(
        "מוס שוקולד לבן",
        "White chocolate mousse",
        text="שמנת, שוקולד לבן, ג'לטין בקר",
        groups="dairy=core:שמנת; meat=core:ג'לטין בקר"
        + "; added_sugar=core:שוקולד לבן; gelatin=core:ג'לטין בקר",
        kind="other",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P3 X1 X1 S0 X1 X1 S0 X1 X1 X1",
        note=(
            "The owner's decision 8: a pescatarian avoids gelatin only when "
            "the menu says it is from beef. The words name an animal, so the "
            "record sets meat beside gelatin."
        ),
    ),
    _row(
        "סלט ירוק עם שרימפס",
        "Green salad with shrimp",
        text="חסה, מלפפון, אבוקדו, שרימפס צרובים",
        groups="fish_seafood=removable:שרימפס; shellfish=removable:שרימפס",
        protein="medium",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P2 S0 S0 S0 M1 S0 M1 M1 S0 S0",
        delivery="vegetarian=X2 no_shellfish=X2 vegan=X2",
        note=(
            "Shrimp laid on a salad is a topping: removable. Pescatarian "
            "eats it; the separate no-shellfish preference leaves it off."
        ),
    ),
    _row(
        "חציל שרוף עם טחינה וסילאן",
        "Charred aubergine with tahini and date syrup",
        groups="added_sugar=removable:סילאן",
        sugar="syrup",
        protein="low",
        load="trace",
        carb="keto_core sweet_sauce_separable",
        expect="Y3 LM1 M1 P3 S0 S0 S0 S0 S0 S0 S0 S0 M1",
        delivery="keto=R7 low_carb=LX3 no_added_sugar=X2 whole_food=X2",
        notes="paleo=paleo_syrup",
        note=(
            "The owner's decision 21: paleo takes date syrup as it takes "
            "honey, with a note. It is still an added sugar for everyone "
            "else, and a drizzle is removable."
        ),
    ),
    _row(
        "רול קאני",
        "Crab-stick roll",
        text="8 יחידות, אורז סושי, מלפפון, אצה",
        groups="grains=core:אורז סושי; refined_grain=core:אורז סושי"
        + "; fish_seafood=core:קאני; shellfish=possible:קאני"
        + "; added_sugar=possible:אורז סושי",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 M2 P2 S0 S0 S0 X1 S0 M2 X1 X1 X1",
        note=(
            "Crab sticks (kani, surimi) are made of white fish, and some "
            "brands add crab extract: shellfish is possible (inference)."
        ),
    ),
    _row(
        "כריך פסטרמה",
        "Pastrami sandwich",
        text="פסטרמה, חרדל, חסה ועגבנייה",
        groups=_DOUGH.format("כריך") + "; meat=core:פסטרמה; processed_meat=core:פסטרמה",
        protein="high",
        load="high",
        carb="in_bread",
        expect="R4 LX1 S0 P1 S0 S0 X1 X1 X1 S0 X1 X1 X1",
        bread="is_the_dish",
        note=(
            "The owner's rule of 2026-12-23 (D80): the bread of a sandwich is "
            "the dish and does not come off, whenever it was filled."
        ),
    ),
    _row(
        "סיגרים מרוקאיים",
        "Moroccan cigars",
        text="בצק דק מטוגן במילוי בשר טחון, אבקת סוכר מעל",
        groups=_DOUGH.format("בצק דק")
        + "; meat=core:בשר טחון; deep_fried=possible:מטוגן"
        + "; added_sugar=removable:אבקת סוכר",
        protein="medium",
        load="moderate",
        carb="keto_core coated carb_base_or_topping",
        expect="R2 LM1 M1 P2 S0 S0 X1 X1 X1 S0 X1 X1 X1",
        delivery="low_carb=LX3 no_added_sugar=X2",
        note=(
            "One thin sheet round a meat filling is one moderate component, "
            "like a breaded coating: it suits low carb once the icing sugar "
            "is left off."
        ),
    ),
    _row(
        "מפרום",
        "Mafrum (stuffed potato)",
        text="תפוחי אדמה ממולאים בבשר טחון ברוטב עגבניות",
        groups=_MAYBE_FLOUR.format("בשר טחון") + "; meat=core:בשר טחון",
        protein="medium",
        load="high",
        carb="carb_body|check_binder",
        expect="R1 LX1 S0 P2 S0 S0 M2 X1 X1 S0 X1 M2 M2",
        notes="paleo=paleo_potato",
        potato=True,
        note=(
            "The potato is the body the diner bites through, not a thin "
            "wrapper: the load is high. The closest call of the group."
        ),
    ),
    _row(
        "עלי כרוב ממולאים",
        "Stuffed cabbage leaves",
        text="במילוי אורז ובשר טחון",
        groups="grains=core:אורז; refined_grain=core:אורז; meat=core:בשר טחון",
        protein="medium",
        load="high",
        carb="keto_core sweet_or_starch_cooked_in",
        expect="R3 LX1 S0 P2 S0 S0 S0 X1 X1 S0 X1 X1 X1",
        note=(
            "The leaf holds almost no carbohydrate, and the rice inside it "
            "does: a starch in the filling makes the load high."
        ),
    ),
    _row(
        "מלאווח",
        "Malawach",
        text="מוגש עם ביצה קשה, רסק עגבניות וסחוג",
        groups=_DOUGH.format("מלאווח")
        + "; dairy=possible:מלאווח; egg=removable:ביצה קשה",
        kind="butter",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P3 M2 S0 X1 S0 S0 S0 M1 X1 X1",
        delivery="vegan=X2",
        notes="dairy_free=dairy_cooking_fat",
        note=(
            "The dough is layered with butter, clarified butter or "
            "margarine, and the menu rarely says which: ask."
        ),
    ),
    _row(
        "אינג'רה עם תבשילי ירקות",
        "Injera with vegetable stews",
        text="עדשים, תרד וגזר",
        groups="gluten=possible:אינג'רה; grains=core:אינג'רה; legumes=core:עדשים",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P2 S0 S0 M2 S0 S0 S0 S0 X1 S0",
        note=(
            "Teff has no gluten, and some restaurants mix it with wheat or "
            "barley flour: ask."
        ),
    ),
    _row(
        "סלט ירוק עם רוטב הבית",
        "Green salad with the house dressing",
        text="חסה, מלפפון ועגבניות שרי",
        groups="added_sugar=possible:רוטב הבית",
        protein="low",
        load="trace",
        carb="keto_core|check_sugar_or_starch",
        expect="Y6 LS0 M2 P3 S0 S0 S0 S0 S0 S0 S0 M2 M2",
        note=(
            "Nobody can tell what is in a house dressing, and many are "
            "sweet. Low carb does not ask: a spoon of sugar is few grams."
        ),
    ),
    _row(
        "פטריות יער בטמפורה",
        "Wild mushroom tempura",
        groups=_DOUGH.format("טמפורה")
        + "; egg=possible:טמפורה; deep_fried=core:טמפורה",
        protein="low",
        load="moderate",
        carb="keto_core coated",
        expect="R2 LS0 S0 P3 S0 S0 X1 S0 S0 S0 M2 X1 X1",
        note=(
            "The classic batter is flour, egg and iced water, and some "
            "kitchens leave the egg out: ask."
        ),
    ),
    _row(
        "רוגן ג'וש",
        "Rogan josh",
        text="נתחי טלה בתבשיל עגבניות ותבלינים",
        groups="dairy=possible:רוגן ג'וש; meat=core:טלה",
        kind="other",
        protein="high",
        load="trace",
        carb="keto_core|check_sugar_or_starch",
        expect="Y6 LS0 S0 P1 M2 M2 S0 X1 X1 S0 X1 M2 S0",
        note="Some versions are cooked with yogurt and some are not: ask.",
    ),
    _row(
        "פאי תפוחים",
        "Apple pie",
        groups=_DOUGH.format("פאי")
        + "; dairy=possible:פאי; added_sugar=core:פאי תפוחים",
        kind="butter",
        protein="low",
        load="high",
        carb="carb_body",
        expect="R1 LX1 X1 P3 M2 S0 X1 S0 S0 S0 M2 X1 X1",
        notes="dairy_free=dairy_cooking_fat",
        note=(
            "Pie dough is made with butter, margarine or another fat: ask. "
            "Butter has almost no lactose."
        ),
    ),
    _row(
        "פירות חתוכים עם גרנולה",
        "Cut fruit with granola",
        text="מלון, תפוח ותותים",
        groups="gluten=possible:גרנולה; grains=removable:גרנולה"
        + "; honey=possible:גרנולה; added_sugar=removable:גרנולה",
        protein="low",
        load="moderate",
        carb="carb_body carb_base_or_topping",
        expect="R1 LM1 M1 P3 S0 S0 M2 S0 S0 S0 M2 M1 M1",
        delivery="low_carb=LX3 no_added_sugar=X2 paleo=X2 whole_food=X2",
        notes="paleo=paleo_honey",
        note=(
            "Granola is sweetened with honey or another sweetener, so a "
            "vegan asks which."
        ),
    ),
    _row(
        "שניצל עוף בציפוי שקדים",
        "Almond-coated chicken schnitzel",
        text="עם סלט ירוק",
        groups="meat=core:עוף; egg=core:שניצל; deep_fried=possible:שניצל",
        protein="high",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P1 S0 S0 S0 X1 X1 S0 X1 S0 M2",
        note=(
            "A schnitzel with no crumbs, and no word on how it was fried: "
            "whole food asks (the owner's answer c07)."
        ),
    ),
    _row(
        "ספיישל השף",
        "The chef's special",
        text="מוגש עם צ'יפס",
        groups="deep_fried=removable:צ'יפס",
        protein="unknown",
        load="unknown",
        carb="fixed_carb_side missing_info",
        expect="Y5 LM3 M3 P4 M3 M3 M3 M3 M3 M3 M3 M3 M1",
        delivery="whole_food=X2",
        notes="paleo=paleo_potato",
        potato=True,
        note=(
            "What the text does say comes first: leave the fries off, and "
            "then ask what is in the dish (the owner's answer c05)."
        ),
    ),
    _row(
        "סלט בטטה טבעוני",
        "Vegan sweet potato salad",
        text="עלים ירוקים, אגוזים, ברוטב דבש ולימון",
        groups="honey=possible:דבש",
        protein="low",
        load="moderate",
        carb="carb_body",
        expect="R1 LS0 M2 P3 S0 S0 S0 S0 S0 S0 M2 S0 S0",
        notes="paleo=paleo_honey",
        note=(
            "The menu's vegan stands, but the same dish names honey: ask "
            "(the owner's answer c09). A sweet potato is no potato."
        ),
    ),
    _row(
        "לזניה בשר ומוצרלה",
        "Meat and mozzarella lasagne",
        groups="dairy=core:מוצרלה; "
        + _DOUGH.format("לזניה")
        + "; meat=core:בשר; egg=possible:לזניה",
        kind="low_lactose",
        protein="medium",
        load="high",
        carb="carb_body",
        expect="R1 LX1 S0 P2 X1 M2 X1 X1 X1 S0 X1 X1 X1",
        notes="lactose_free=low_lactose",
        also="dairy",
        also_kind="other",
        note=(
            "Lactose-free accepts the mozzarella that is written, and asks "
            "about the white sauce that is usually under it."
        ),
    ),
    _row(
        "סלט עגבניות ומוצרלה",
        "Tomato and mozzarella salad",
        text="בזיליקום ושמן זית",
        groups="dairy=removable:מוצרלה",
        kind="low_lactose",
        protein="medium",
        load="trace",
        carb="keto_core",
        expect="G1 LS0 S0 P2 M1 S0 S0 S0 S0 S0 M1 M1 S0",
        delivery="dairy_free=X2 vegan=X2 paleo=X2",
        notes="lactose_free=low_lactose",
        note=(
            "The owner's answer c02: mozzarella suits lactose-free, with a "
            "note that says it has a little."
        ),
    ),
    _row(
        "טורטיית עוף",
        "Chicken wrap",
        text="חזה עוף, אבוקדו, חסה",
        groups=_DOUGH.format("טורטיית") + "; meat=core:חזה עוף",
        protein="high",
        load="high",
        carb="in_bread",
        expect="R4 LX1 S0 P1 S0 S0 X1 X1 X1 S0 X1 X1 X1",
        bread="is_the_dish",
        note="A filled tortilla is a sandwich (D80): nothing else is refused.",
    ),
    _row(
        "טאקו דג",
        "Fish taco",
        text="טורטיית תירס, דג לבן, סלסה",
        groups="grains=core:טורטיית תירס; fish_seafood=core:דג לבן",
        protein="high",
        load="high",
        carb="in_bread",
        expect="R4 LX1 S0 P1 S0 S0 S0 X1 S0 S0 X1 X1 S0",
        bread="is_the_dish",
        note=(
            "Corn is a grain and has no gluten: a corn taco is refused for its "
            "carbs and its grain, and judged for gluten by its own flour."
        ),
    ),
    _row(
        "ברוסקטה עגבניות",
        "Tomato bruschetta",
        text="עגבניות, שום, שמן זית",
        groups=_DOUGH.format("ברוסקטה"),
        protein="low",
        load="high",
        carb="in_bread",
        expect="R4 LX1 S0 P3 S0 S0 X1 S0 S0 S0 S0 X1 X1",
        bread="is_the_dish",
        note="The name itself is the bread, so the bread is the dish.",
    ),
    _row(
        "סלמון צלוי על מצע בריוש",
        "Roasted salmon on brioche",
        groups="dairy=possible:בריוש; "
        + _BREAD.format("בריוש")
        + "; fish_seafood=core:סלמון; egg=possible:בריוש",
        kind="other",
        protein="high",
        load="trace",
        carb="keto_core in_bread",
        expect="Y2 LM2 S0 P1 M2 M2 M1 X1 S0 S0 X1 M1 M1",
        delivery="keto=R7 low_carb=LX3 gluten_free=X2 paleo=X2 whole_food=X2",
        note=(
            "The bread is only what the salmon lies on, and the name is not a "
            "bread's: it comes off."
        ),
    ),
    _row(
        "תבשיל היום",
        "Stew of the day",
        text="טבעוני",
        protein="unknown",
        load="unknown",
        carb="missing_info",
        expect="Y5 LM3 M3 P4 S0 S0 M3 S0 S0 S0 S0 M3 M3",
        ruled_out="dairy meat fish_seafood shellfish egg honey processed_meat gelatin",
        note=(
            "What is in it is not written, and the menu's own mark says what "
            "is not: every preference that avoids only animal foods is "
            "answered (D80), and the others ask."
        ),
    ),
)

# --- What a code means, written apart from the code under test --------------


def verdict_of(code: str) -> Verdict:
    """The verdict a rule code stands for (``docs/DIET_PROFILES.md``)."""
    if code == "N1":
        return Verdict.NOT_A_DISH
    letter = code.removeprefix("L")[0]
    if code in {"P0", "P1"} or letter in "GS":
        return Verdict.SUITABLE
    if code in {"P2", "P4"} or letter in "YM":
        return Verdict.MODIFIABLE
    return Verdict.NOT_SUITABLE


ALL_CODES = frozenset(
    "N1 G1 G2 G3 Y1 Y2 Y3 Y4 Y5 Y6 R1 R2 R3 R4 R5 R6 R7 "
    "LS0 LM1 LM2 LM3 LX1 LX2 LX3 "
    "S0 M1 M2 M3 X1 X2 P0 P1 P2 P3 P4".split()
)
"""Every rule code the specification defines."""

_REFUSED = frozenset({Verdict.NOT_SUITABLE, Verdict.NOT_A_DISH})

_CASES = [
    pytest.param(row, profile, delivery, id=f"{number}-{profile}-{mode}")
    for number, row in enumerate(TABLE, start=1)
    for profile in Profile
    for delivery, mode in ((False, "restaurant"), (True, "delivery"))
]

# --- The table against the rules -------------------------------------------


def test_the_table_has_at_least_45_distinct_dishes() -> None:
    assert len(TABLE) >= 45
    assert len({row.name for row in TABLE}) == len(TABLE)


@pytest.mark.parametrize("row", TABLE, ids=lambda row: row.gloss)
def test_every_row_is_a_valid_record(row: Row) -> None:
    assert validate(row.record()) == []


@pytest.mark.parametrize("row", TABLE, ids=lambda row: row.gloss)
def test_evidence_is_copied_from_the_dish(row: Row) -> None:
    dish_text = f"{row.name}\n{row.text}"
    assert [w for w in row.evidence.values() if w not in dish_text] == []


@pytest.mark.parametrize("row", TABLE, ids=lambda row: row.gloss)
def test_the_bread_of_every_row_is_what_the_code_reads_in_its_words(row: Row) -> None:
    record = row.record()
    assert with_bread(record, MenuLine(row.name, row.text)) == record


@pytest.mark.parametrize(("row", "profile", "delivery"), _CASES)
def test_every_row_gets_its_expected_code_and_verdict(
    row: Row, profile: Profile, delivery: bool
) -> None:
    answer = verdict(parse(row.record()), profile, delivery)
    expected = row.expected(profile, delivery)
    assert (answer.rule, answer.verdict) == (expected, verdict_of(expected))


@pytest.mark.parametrize(("row", "profile", "delivery"), _CASES)
def test_every_row_gets_its_expected_notes(
    row: Row, profile: Profile, delivery: bool
) -> None:
    refused = verdict_of(row.expected(profile, delivery)) in _REFUSED
    expected = [] if refused else row.notes.get(profile, [])
    answer = verdict(parse(row.record()), profile, delivery)
    assert list(answer.notes) == expected


def test_the_notes_column_names_real_profiles_and_notes() -> None:
    for row in TABLE:
        assert set(row.notes) <= set(Profile), row.gloss
        for profile, listed in row.notes.items():
            assert set(listed) <= set(Note), row.gloss
            assert verdict_of(row.expect[Profile(profile)]) not in _REFUSED


def test_the_delivery_column_lists_only_real_differences() -> None:
    same = [
        (row.gloss, profile)
        for row in TABLE
        for profile, code in row.delivery.items()
        if code == row.expect[Profile(profile)]
    ]
    assert same == []


def test_the_table_covers_every_group_in_every_role() -> None:
    seen = {(group, role) for row in TABLE for group, role in row.groups.items()}
    wanted = {(g.value, r.value) for g in Group for r in Role if r is not Role.NONE}
    assert wanted - seen == set()


def test_the_table_covers_every_item_type_and_protein_level() -> None:
    assert {row.item_type for row in TABLE} == set(ITEM_TYPES)
    assert {row.protein for row in TABLE} == set(ProteinLevel)


def test_the_table_covers_every_value_of_the_new_facts() -> None:
    assert {row.load for row in TABLE} == set(CarbLoad)
    assert {row.dairy_kind for row in TABLE} == set(DairyKind)
    assert {row.sugar_kind for row in TABLE} == set(SugarKind)
    assert {row.bread for row in TABLE} == set(Bread)
    noted = {n for row in TABLE for listed in row.notes.values() for n in listed}
    assert noted == set(Note)


def test_the_table_reaches_every_rule_code() -> None:
    reached = {
        code for row in TABLE for code in (*row.expect.values(), *row.delivery.values())
    }
    assert reached == ALL_CODES


# --- The document's copy ----------------------------------------------------

_WORD = {
    Verdict.SUITABLE: "yes",
    Verdict.MODIFIABLE: "change",
    Verdict.NOT_SUITABLE: "no",
    Verdict.NOT_A_DISH: "not a dish",
}


def _cell(code: str) -> str:
    return f"{_WORD[verdict_of(code)]} `{code}`"


def _groups_cell(row: Row) -> str:
    parts = []
    for group in Group:
        if group not in row.groups:
            continue
        option = ", option" if group in row.option_exists else ""
        kind = {
            Group.DAIRY: f", kind {row.dairy_kind}",
            Group.ADDED_SUGAR: f", kind {row.sugar_kind}",
        }.get(group, "")
        parts.append(
            f"`{group}` {row.groups[group]}{option}{kind} ({row.evidence[group]})"
        )
    if row.also:
        kind = f", kind {row.also_kind}" if row.also_kind != "none" else ""
        names = ", ".join(f"`{group}`" for group in row.also)
        parts.append(f"may also hide: {names}{kind}")
    if row.potato:
        parts.append("a potato")
    if row.bread != "none":
        parts.append(f"bread `{row.bread}`")
    if row.ruled_out:
        parts.append("ruled out: " + ", ".join(f"`{g}`" for g in row.ruled_out))
    return "; ".join(parts) or "none"


def _names(names: list[str]) -> str:
    return ", ".join(f"`{name}`" for name in names) or "none"


def render() -> str:
    """The unit table as the Markdown ``docs/DIET_PROFILES.md`` prints."""
    lines = [
        "### Table A: the dishes and their fact records",
        "",
        "A group that is not listed is `none`. The words in brackets are the",
        'evidence. "option" means the group is in `option_exists`, and "kind"',
        'is the dish\'s `dairy_kind` or `sugar_kind`. "May also hide", "a',
        'potato", "bread" and "ruled out" are the keys the server adds. "Load"',
        "is `carb_load`.",
        "",
        "| # | Dish | Type | Groups | Protein | Load | Carb facts | Flags |",
        "|---|---|---|---|---|---|---|---|",
    ]
    for number, row in enumerate(TABLE, start=1):
        text = f"<br>{row.text}" if row.text else ""
        lines.append(
            f"| {number} | **{row.name}**<br>*{row.gloss}*{text} "
            f"| {row.item_type} | {_groups_cell(row)} | {row.protein} | {row.load} "
            f"| {_names(row.carb_facts)} | {_names(row.carb_flags)} |"
        )
    lines += [
        "",
        "### Table B: the expected verdict under every profile, restaurant mode",
        "",
        "| # | Dish | " + " | ".join(Profile) + " |",
        "|---|---|" + "---|" * len(Profile),
    ]
    for number, row in enumerate(TABLE, start=1):
        cells = " | ".join(_cell(row.expect[profile]) for profile in Profile)
        lines.append(f"| {number} | {row.gloss} | {cells} |")
    lines += [
        "",
        "### Table C: what changes in delivery mode",
        "",
        "Every row and profile not listed keeps its Table B verdict.",
        "",
        "| # | Dish | Profile | Restaurant | Delivery |",
        "|---|---|---|---|---|",
    ]
    for number, row in enumerate(TABLE, start=1):
        for profile in Profile:
            if profile in row.delivery:
                lines.append(
                    f"| {number} | {row.gloss} | {profile} "
                    f"| {_cell(row.expect[profile])} "
                    f"| {_cell(row.delivery[profile])} |"
                )
    lines += [
        "",
        "### Table D: the notes that go with a verdict",
        "",
        "A note never changes a verdict, and a dish the profile refuses has",
        "none. Every row and profile not listed has no note.",
        "",
        "| # | Dish | Profile | Verdict | Notes |",
        "|---|---|---|---|---|",
    ]
    for number, row in enumerate(TABLE, start=1):
        for profile in Profile:
            if profile in row.notes:
                lines.append(
                    f"| {number} | {row.gloss} | {profile} "
                    f"| {_cell(row.expect[profile])} "
                    f"| {_names(row.notes[profile])} |"
                )
    lines += [
        "",
        "### Table E: why, for the boundary rows",
        "",
        "| # | Dish | Why |",
        "|---|---|---|",
    ]
    lines += [
        f"| {number} | {row.gloss} | {row.note} |"
        for number, row in enumerate(TABLE, start=1)
        if row.note
    ]
    return "\n".join(lines)


def _split_document() -> tuple[str, str, str]:
    """The document as (before the table, the table, after it)."""
    text = DOCUMENT.read_text(encoding="utf-8")
    before, _, rest = text.partition(BEGIN)
    table, _, after = rest.partition(END)
    return before, table.strip("\n"), after


def test_the_document_prints_this_table() -> None:
    assert _split_document()[1] == render()


def main() -> None:
    """Rewrite the document's copy of the table."""
    before, _, after = _split_document()
    DOCUMENT.write_text(
        f"{before}{BEGIN}\n\n{render()}\n\n{END}{after}",
        encoding="utf-8",
        newline="\n",
    )
    print(f"wrote {len(TABLE)} dishes to {DOCUMENT}")


if __name__ == "__main__":
    main()
