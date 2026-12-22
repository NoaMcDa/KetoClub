"""The unit table of dish facts and diet profiles (D64, proposed).

Sixty **invented** dishes of the kind Israeli restaurants serve, each with
its full fact record and the rule code every profile must give it, in
restaurant mode and, where it differs, in delivery mode. No dish, price or
wording here comes from a real menu.

This file is the one source of the table. ``docs/DIET_PROFILES.md`` prints
it between two markers, and :func:`test_the_document_prints_this_table`
fails when the two differ. From ``backend/``, this rewrites the document's
copy::

    uv run python -m tests.test_diet_profiles_table

The expected codes were written by hand from the specification, not copied
from the code's output: a difference between the two is a finding.
"""

from dataclasses import dataclass
from pathlib import Path
from typing import Any

import pytest

from app.facts.names import Group, Profile, ProteinLevel, Role, Verdict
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
    protein: str
    """The protein level."""
    carb_facts: list[str]
    """Keton's carb facts."""
    carb_flags: list[str]
    """Keton's flags."""
    expect: dict[str, str]
    """The expected rule code per profile, in restaurant mode."""
    delivery: dict[str, str]
    """The expected rule code per profile where delivery mode differs."""
    note: str
    """Why a boundary case is decided the way it is; may be empty."""

    def record(self) -> dict[str, Any]:
        """The dish's fact record, as the JSON the schema describes."""
        return {
            "item_type": self.item_type,
            "groups": {g.value: self.groups.get(g, "none") for g in Group},
            "evidence": dict(self.evidence),
            "option_exists": list(self.option_exists),
            "protein_level": self.protein,
            "carb_facts": list(self.carb_facts),
            "carb_flags": list(self.carb_flags),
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
    carb: str = "",
    expect: str,
    text: str = "",
    item_type: str = "dish",
    delivery: str = "",
    note: str = "",
) -> Row:
    """A :class:`Row` from the compact notation the table is written in.

    ``groups`` is ``group=role:evidence`` items joined by ``"; "``, with
    ``+opt`` after the role of a group the menu offers a way round.
    ``carb`` is the facts, then ``|``, then the flags. ``expect`` is eleven
    codes in :class:`Profile`'s order; ``delivery`` is ``profile=code``
    items for the profiles whose code differs in delivery mode.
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
        protein=protein,
        carb_facts=facts.split(),
        carb_flags=flags.split(),
        expect=dict(zip(Profile, codes, strict=True)),
        delivery=dict(item.split("=") for item in delivery.split()),
        note=note,
    )


_BREAD = "gluten=removable:{0}; grains=removable:{0}; refined_grain=removable:{0}"
_DOUGH = "gluten=core:{0}; grains=core:{0}; refined_grain=core:{0}"
_MAYBE_FLOUR = "gluten=possible:{0}; grains=possible:{0}; refined_grain=possible:{0}"

#                 keto low  sugar prot dairy glut veg pesc vegan paleo whole
TABLE: tuple[Row, ...] = (
    _row(
        "סטייק אנטריקוט על הגריל",
        "Grilled entrecôte steak",
        groups="meat=core:אנטריקוט",
        protein="high",
        carb="keto_core",
        expect="G1 LG1 S0 P1 S0 S0 X1 X1 X1 S0 S0",
    ),
    _row(
        "שניצל עוף עם צ'יפס",
        "Chicken schnitzel with fries",
        groups=_DOUGH.format("שניצל")
        + "; meat=core:עוף; egg=possible:שניצל; deep_fried=core:שניצל",
        protein="high",
        carb="keto_core coated fixed_carb_side",
        expect="R2 LY1 S0 P1 S0 X1 X1 X1 X1 X1 X1",
        delivery="low_carb=LR7",
        note=(
            "A fried schnitzel is deep_fried whether the kitchen uses a pan "
            "or a fryer. Its crumb coating is core gluten; the egg wash is "
            "not written, so egg is possible."
        ),
    ),
    _row(
        "שניצל עוף אפוי בתנור",
        "Oven-baked chicken schnitzel",
        groups=_DOUGH.format("שניצל") + "; meat=core:עוף; egg=possible:שניצל",
        protein="high",
        carb="keto_core coated",
        expect="R2 LG1 S0 P1 S0 X1 X1 X1 X1 X1 X1",
        note=(
            "The menu says baked, so deep_fried is none. Low carb tolerates "
            "a coating on its own."
        ),
    ),
    _row(
        "חומוס פטריות",
        "Hummus with mushrooms",
        text="חומוס, פטריות מוקפצות, טחינה",
        groups="legumes=core:חומוס",
        protein="medium",
        carb="carb_body",
        expect="R1 LR1 S0 P2 S0 S0 S0 S0 S0 X1 S0",
        note=(
            "Tahini is in no group. Stir-fried is not deep_fried. The pita "
            "that comes to the table is not written, so it is not a fact."
        ),
    ),
    _row(
        "פלאפל בפיתה",
        "Falafel in a pita",
        groups=_BREAD.format("פיתה") + "; legumes=core:פלאפל; deep_fried=core:פלאפל",
        protein="medium",
        carb="carb_body in_bread",
        expect="R1 LR1 S0 P2 S0 M1 S0 S0 S0 X1 X1",
        delivery="gluten_free=X2",
        note=(
            "The pita is removable: falafel on a plate is still a dish. "
            "Flour in the falafel mix is a guess, and the written pita "
            "outranks it."
        ),
    ),
    _row(
        "שווארמה הודו",
        "Turkey shawarma",
        text="הגשה לבחירה: בפיתה / בלאפה / בצלחת [בחירת חובה]",
        groups=_BREAD.replace("removable", "removable+opt").format("פיתה")
        + "; meat=core:שווארמה הודו",
        protein="high",
        carb="keto_core carb_choice keto_option_exists",
        expect="Y1 LY1 S0 P1 S0 M1 X1 X1 X1 M1 M1",
        note=(
            "A mandatory choice with one option without bread: removable, "
            "and the menu itself offers the way round, so delivery mode "
            "keeps it modifiable."
        ),
    ),
    _row(
        "קבב טלה על האש",
        "Grilled lamb kebab",
        text="מוגש עם טחינה ועגבנייה צלויה",
        groups=_MAYBE_FLOUR.format("קבב") + "; meat=core:קבב טלה",
        protein="high",
        carb="keto_core | check_binder",
        expect="Y6 LG1 S0 P1 S0 M2 X1 X1 X1 M2 M2",
        note="Minced meat is often bound with breadcrumbs: ask.",
    ),
    _row(
        "סלט יווני",
        "Greek salad",
        text="עגבנייה, מלפפון, זיתים, בצל סגול, גבינת פטה",
        groups="dairy=removable:גבינת פטה",
        protein="medium",
        carb="keto_core",
        expect="G1 LG1 S0 P2 M1 S0 S0 S0 M1 M1 S0",
        delivery="dairy_free=X2 vegan=X2 paleo=X2",
    ),
    _row(
        "סלט קיסר עם חזה עוף",
        "Caesar salad with chicken breast",
        text="חסה רומית, קרוטונים, פרמזן, רוטב קיסר",
        groups="dairy=removable:פרמזן; "
        + _BREAD.format("קרוטונים")
        + "; meat=removable:חזה עוף; fish_seafood=possible:רוטב קיסר"
        + "; egg=possible:רוטב קיסר",
        protein="high",
        carb="keto_core carb_base_or_topping",
        expect="Y3 LY3 S0 P1 M1 M1 M1 M1 M1 M1 M1",
        delivery=(
            "keto=R7 low_carb=LR7 dairy_free=X2 gluten_free=X2 "
            "vegetarian=X2 pescatarian=X2 vegan=X2 paleo=X2 whole_food=X2"
        ),
        note=(
            "The chicken is laid on top, so it is removable. Caesar "
            "dressing usually holds anchovy and egg, and neither is "
            "written: possible."
        ),
    ),
    _row(
        "שקשוקה",
        "Shakshuka",
        text="שתי ביצים ברוטב עגבניות ופלפלים, מוגשת עם לחם",
        groups=_BREAD.format("לחם") + "; egg=core:ביצים",
        protein="medium",
        carb="keto_core fixed_carb_side",
        expect="Y1 LY1 S0 P2 S0 M1 S0 S0 X1 M1 M1",
        delivery="keto=R7 low_carb=LR7 gluten_free=X2 paleo=X2 whole_food=X2",
    ),
    _row(
        "פיצה מרגריטה",
        "Pizza Margherita",
        text="רוטב עגבניות, מוצרלה, בזיליקום",
        groups="dairy=removable:מוצרלה; " + _DOUGH.format("פיצה"),
        protein="medium",
        carb="carb_body",
        expect="R1 LR1 S0 P2 M1 X1 S0 S0 M1 X1 X1",
        delivery="dairy_free=X2 vegan=X2",
        note=(
            "A pizza is put together to order, so its cheese is a topping: "
            "removable. The dough is core."
        ),
    ),
    _row(
        "פסטה טרייה ברוטב שמנת ופטריות",
        "Fresh pasta in a mushroom cream sauce",
        groups="dairy=core:שמנת; "
        + _DOUGH.format("פסטה")
        + "; egg=possible:פסטה טרייה",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 S0 P3 X1 X1 S0 S0 X1 X1 X1",
        note=(
            "A sauce the dish is cooked in is core. Fresh pasta is usually "
            "an egg dough: egg is possible."
        ),
    ),
    _row(
        "פנה ארביאטה",
        "Penne arrabbiata",
        text="רוטב עגבניות חריף, שום, פטרוזיליה",
        groups=_DOUGH.format("פנה"),
        protein="low",
        carb="carb_body",
        expect="R1 LR1 S0 P3 S0 X1 S0 S0 S0 X1 X1",
        note="A dry pasta shape has no egg: egg is none.",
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
        carb="keto_core in_bread carb_choice",
        expect="Y2 LY2 S0 P1 S0 M1 X1 X1 X1 M1 M1",
        delivery="keto=R7 low_carb=LR7 gluten_free=X2 paleo=X2 whole_food=X2",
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
        protein="high",
        carb="keto_core in_bread",
        expect="Y2 LY2 S0 P1 M1 M1 X1 X1 X1 M1 M1",
        delivery=(
            "keto=R7 low_carb=LR7 dairy_free=X2 gluten_free=X2 paleo=X2 whole_food=X2"
        ),
        note="A slice laid on a burger is removable, cheese or bacon.",
    ),
    _row(
        "טוסט גבינה צהובה",
        "Yellow-cheese toastie",
        groups="dairy=core:גבינה צהובה; " + _DOUGH.format("טוסט"),
        protein="medium",
        carb="in_bread",
        expect="R4 LR4 S0 P2 X1 X1 S0 S0 X1 X1 X1",
        note=(
            "Nothing a kitchen would plate is left without the bread, so "
            "here the bread is core."
        ),
    ),
    _row(
        "סביח בפיתה",
        "Sabich in a pita",
        text="חציל מטוגן, ביצה קשה, טחינה, סלט קצוץ",
        groups=_BREAD.format("פיתה")
        + "; egg=removable:ביצה קשה; deep_fried=core:חציל מטוגן",
        protein="medium",
        carb="keto_core in_bread | check_coating",
        expect="Y2 LY2 S0 P2 S0 M1 S0 S0 M1 M1 X1",
        delivery="keto=R7 low_carb=LR7 gluten_free=X2 vegan=X2 paleo=X2",
    ),
    _row(
        "פילה סלמון בתנור",
        "Oven-baked salmon fillet",
        text="עם ירקות ירוקים ולימון",
        groups="fish_seafood=core:סלמון",
        protein="high",
        carb="keto_core",
        expect="G1 LG1 S0 P1 S0 S0 X1 S0 X1 S0 S0",
    ),
    _row(
        "מולים בחמאה ושום",
        "Mussels in butter and garlic",
        groups="dairy=core:חמאה; fish_seafood=core:מולים",
        protein="high",
        carb="keto_core | small_portion",
        expect="G1 LG1 S0 P1 X1 S0 X1 S0 X1 X1 S0",
        note="Butter is dairy, and here the dish is cooked in it: core.",
    ),
    _row(
        "דאל עדשים כתומות",
        "Red lentil dal",
        text="מבושל בגהי עם כורכום וכמון",
        groups="dairy=core:גהי; legumes=core:עדשים",
        protein="medium",
        carb="carb_body",
        expect="R1 LR1 S0 P2 X1 S0 S0 S0 X1 X1 S0",
        note="Ghee is made from butter: dairy, for every profile.",
    ),
    _row(
        "פיש אנד צ'יפס",
        "Fish and chips",
        text="פילה בקלה מטוגן בבלילת בירה, צ'יפס",
        groups=_DOUGH.format("בלילת בירה")
        + "; fish_seafood=core:בקלה; deep_fried=core:מטוגן",
        protein="high",
        carb="keto_core coated fixed_carb_side",
        expect="R2 LY1 S0 P1 S0 X1 X1 S0 X1 X1 X1",
        delivery="low_carb=LR7",
    ),
    _row(
        "פאד תאי טופו",
        "Tofu pad thai",
        text="אטריות אורז, טופו, ביצה, נבטים, בוטנים",
        groups="gluten=possible:פאד תאי; grains=core:אטריות אורז"
        + "; refined_grain=core:אטריות אורז; legumes=removable:טופו"
        + "; fish_seafood=possible:פאד תאי; egg=removable:ביצה"
        + "; added_sugar=possible:פאד תאי",
        protein="medium",
        carb="carb_body",
        expect="R1 LR1 M2 P2 S0 M2 M2 S0 M1 X1 X1",
        delivery="vegan=X2",
        note=(
            "Fish sauce, soy sauce and sugar are usual in pad thai and not "
            "written: fish_seafood, gluten and added_sugar are possible. "
            "Tofu and peanuts are legumes."
        ),
    ),
    _row(
        "עוף בטריאקי עם אורז לבן",
        "Teriyaki chicken with white rice",
        groups="gluten=core:טריאקי; grains=removable:אורז לבן"
        + "; refined_grain=removable:אורז לבן; legumes=core:טריאקי"
        + "; meat=core:עוף; added_sugar=core:טריאקי",
        protein="high",
        carb="keto_core sweet_or_starch_cooked_in fixed_carb_side",
        expect="R3 LY1 X1 P1 S0 X1 X1 X1 X1 X1 X1",
        delivery="low_carb=LR7",
        note=(
            "Teriyaki is soy sauce and sugar: gluten (wheat), legumes "
            "(soy) and added_sugar, all cooked in."
        ),
    ),
    _row(
        "עוף פריך ברוטב חמוץ מתוק",
        "Crispy chicken in sweet-and-sour sauce",
        text="נתחי עוף בציפוי פריך",
        groups=_MAYBE_FLOUR.format("ציפוי פריך")
        + "; meat=core:עוף; added_sugar=core:חמוץ מתוק"
        + "; deep_fried=core:ציפוי פריך",
        protein="high",
        carb="keto_core coated sweet_or_starch_cooked_in",
        expect="R2 LR2 X1 P1 S0 M2 X1 X1 X1 X1 X1",
        note=(
            "Low carb tolerates a coating or a sweet glaze, not the two "
            "together. The coating may be wheat flour or starch: possible."
        ),
    ),
    _row(
        "כנפיים על הגריל",
        "Grilled chicken wings",
        text="רוטב צ'ילי מתוק בצד",
        groups="meat=core:כנפיים; added_sugar=removable:צ'ילי מתוק",
        protein="high",
        carb="keto_core sweet_sauce_separable",
        expect="Y3 LG1 M1 P1 S0 S0 X1 X1 X1 M1 M1",
        delivery="keto=R7 no_added_sugar=X2 paleo=X2 whole_food=X2",
    ),
    _row(
        "כנפיים חריפות",
        "Hot wings",
        groups=_MAYBE_FLOUR.format("כנפיים חריפות")
        + "; meat=core:כנפיים; deep_fried=possible:כנפיים חריפות",
        protein="high",
        carb="keto_core | check_coating",
        expect="Y6 LG1 S0 P1 S0 M2 X1 X1 X1 M2 M2",
        note="Hot wings are fried in some kitchens and baked in others.",
    ),
    _row(
        "נקניקיות מרגז עם פירה",
        "Merguez sausages with mashed potato",
        groups="dairy=possible:פירה; meat=core:נקניקיות מרגז"
        + "; processed_meat=core:נקניקיות",
        protein="high",
        carb="keto_core fixed_carb_side",
        expect="Y1 LY1 S0 P1 M2 S0 X1 X1 X1 X1 X1",
        delivery="keto=R7 low_carb=LR7",
        note=(
            "Every sausage counts as processed meat. Mashed potato "
            "usually holds butter or milk: dairy is possible."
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
        carb="carb_body",
        expect="R1 LR1 S0 P1 S0 X1 X1 X1 X1 X1 M2",
        note=(
            "Wheat berries are a whole grain: grains and gluten, not "
            "refined_grain. A cholent often holds a sausage that is not "
            "written."
        ),
    ),
    _row(
        "מג'דרה",
        "Mujadara",
        text="אורז ועדשים עם בצל מטוגן",
        groups="gluten=possible:בצל מטוגן; grains=core:אורז"
        + "; refined_grain=core:אורז; legumes=core:עדשים"
        + "; deep_fried=removable:בצל מטוגן",
        protein="medium",
        carb="carb_body",
        expect="R1 LR1 S0 P2 S0 M2 S0 S0 S0 X1 X1",
        note="Plain rice is white rice: refined_grain.",
    ),
    _row(
        "קערת אורז מלא וירקות",
        "Brown rice and vegetable bowl",
        text="ירקות צלויים, טחינה",
        groups="grains=core:אורז מלא",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 S0 P3 S0 S0 S0 S0 S0 X1 S0",
        note="Brown rice is a grain and not a refined one.",
    ),
    _row(
        "סלט קינואה",
        "Quinoa salad",
        text="עשבי תיבול, שקדים, לימון ושמן זית",
        groups="grains=core:קינואה",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 S0 P3 S0 S0 S0 S0 S0 X1 S0",
        note="Quinoa counts as a grain, with no gluten.",
    ),
    _row(
        "חזה עוף בחרדל ודבש",
        "Chicken breast in honey and mustard",
        groups="meat=core:חזה עוף; honey=core:דבש",
        protein="high",
        carb="keto_core sweet_or_starch_cooked_in",
        expect="R3 LG1 X1 P1 S0 S0 X1 X1 X1 S0 S0",
        note=(
            "Honey is its own group and is never repeated as added_sugar: "
            "no added sugar and vegan refuse it, paleo and whole food "
            "accept it."
        ),
    ),
    _row(
        "יוגורט עם גרנולה ודבש",
        "Yogurt with granola and honey",
        groups="dairy=core:יוגורט; grains=removable:גרנולה"
        + "; honey=removable:דבש; added_sugar=possible:גרנולה",
        protein="medium",
        carb="keto_core carb_base_or_topping",
        expect="Y3 LY3 M1 P2 X1 S0 S0 S0 X1 X1 M2",
        delivery="keto=R7 low_carb=LR7 no_added_sugar=X2",
        note="Oats are not counted as gluten. Granola is usually sweetened.",
    ),
    _row(
        "בקלאווה",
        "Baklava",
        groups="dairy=possible:בקלאווה; "
        + _DOUGH.format("בקלאווה")
        + "; honey=possible:בקלאווה; added_sugar=core:בקלאווה",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 X1 P3 M2 X1 S0 S0 M2 X1 X1",
    ),
    _row(
        "עוגת גבינה אפויה",
        "Baked cheesecake",
        groups="dairy=core:גבינה; "
        + _MAYBE_FLOUR.format("עוגת")
        + "; egg=possible:עוגת גבינה אפויה; added_sugar=core:עוגת",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 X1 P3 X1 M2 S0 S0 X1 X1 X1",
    ),
    _row(
        "פנה קוטה",
        "Panna cotta",
        text="שמנת מתוקה, רוטב פירות יער",
        groups="dairy=core:שמנת; added_sugar=core:שמנת מתוקה",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 X1 P3 X1 S0 S0 S0 X1 X1 X1",
        note=(
            "A known gap: panna cotta is set with gelatin, which no group "
            "tracks, so vegetarian reads suitable."
        ),
    ),
    _row(
        "חביתת ירק",
        "Herb omelette",
        groups="egg=core:חביתת",
        protein="medium",
        carb="keto_core",
        expect="G1 LG1 S0 P2 S0 S0 S0 S0 X1 S0 S0",
        note="An omelette fried in a pan is not deep_fried.",
    ),
    _row(
        "סלט טונה",
        "Tuna salad",
        text="טונה, מיונז, בצל ירוק, סלרי",
        groups="fish_seafood=core:טונה; egg=core:מיונז",
        protein="high",
        carb="keto_core",
        expect="G1 LG1 S0 P1 S0 S0 X1 S0 X1 S0 S0",
        note=(
            "Mayonnaise is egg, not dairy. Mixed into the salad it is "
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
        carb="carb_body",
        expect="R1 LR1 M2 P2 S0 S0 X1 S0 X1 X1 X1",
        note=(
            "The soy sauce on the table is not part of the dish: gluten is "
            "none. Sushi rice is usually seasoned with sugar."
        ),
    ),
    _row(
        "מרק בצל",
        "Onion soup",
        text="עם קרוטון וגבינה מוקרמת",
        groups="dairy=removable:גבינה מוקרמת; "
        + _BREAD.format("קרוטון")
        + "; meat=possible:מרק בצל",
        protein="low",
        carb="carb_base_or_topping | check_sugar_or_starch",
        expect="Y3 LY3 S0 P3 M1 M1 M2 M2 M1 M1 M1",
        delivery=(
            "keto=R7 low_carb=LR7 dairy_free=X2 gluten_free=X2 vegan=X2 "
            "paleo=X2 whole_food=X2"
        ),
        note="Onion soup is usually made on a meat stock: meat is possible.",
    ),
    _row(
        "מרק היום",
        "Soup of the day",
        protein="unknown",
        carb="missing_info",
        expect="Y5 LY5 M3 P4 M3 M3 M3 M3 M3 M3 M3",
        note=(
            "Nothing is known, so no group can be set. Keton's "
            "missing_info makes every avoidance profile ask."
        ),
    ),
    _row(
        "קפה הפוך",
        "Cappuccino",
        text="חלב לבחירה: רגיל / סויה / שיבולת שועל [בחירת חובה]",
        item_type="drink",
        groups="dairy=removable+opt:חלב; grains=removable+opt:שיבולת שועל"
        + "; legumes=removable+opt:סויה",
        protein="low",
        carb="adjustable_drink",
        expect="Y4 LG3 S0 P0 M1 S0 S0 S0 M1 M1 S0",
        delivery="keto=R7",
        note=(
            "Each milk is one option of a mandatory choice. A known gap: "
            "every group has an option without it, yet no single milk here "
            "suits paleo."
        ),
    ),
    _row(
        "לימונדה",
        "Lemonade",
        item_type="drink",
        groups="added_sugar=core:לימונדה",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 X1 P0 S0 S0 S0 S0 S0 X1 X1",
    ),
    _row(
        "קולה זירו",
        "Cola zero",
        item_type="drink",
        protein="low",
        carb="| gray_keto",
        expect="G3 LG3 S0 P0 S0 S0 S0 S0 S0 S0 S0",
        note="Sweeteners are not tracked, so whole food reads suitable.",
    ),
    _row(
        "בירה מהחבית",
        "Draught beer",
        item_type="drink",
        groups="gluten=core:בירה; grains=core:בירה",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 S0 P0 S0 X1 S0 S0 S0 X1 S0",
    ),
    _row(
        "טחינה",
        "Tahini",
        item_type="dip",
        protein="low",
        carb="keto_core",
        expect="G2 LG2 S0 P0 S0 S0 S0 S0 S0 S0 S0",
        note="Sesame is a seed: tahini is in none of the twelve groups.",
    ),
    _row(
        "לבנה עם זעתר",
        "Labneh with za'atar",
        item_type="dip",
        groups="dairy=core:לבנה",
        protein="low",
        carb="keto_core",
        expect="G2 LG2 S0 P0 X1 S0 S0 S0 X1 X1 S0",
    ),
    _row(
        "עמבה",
        "Amba (pickled mango sauce)",
        item_type="dip",
        protein="low",
        carb="carb_body",
        expect="R5 LR5 S0 P0 S0 S0 S0 S0 S0 S0 S0",
    ),
    _row(
        "דיל פיצה ושתייה",
        "Pizza and drink deal",
        text="פיצה משפחתית ובקבוק שתייה לבחירה",
        item_type="deal",
        groups="dairy=removable:פיצה; "
        + _DOUGH.format("פיצה")
        + "; added_sugar=removable+opt:שתייה",
        protein="medium",
        carb="carb_choice",
        expect="R6 LR6 M1 P2 M1 X1 S0 S0 M1 X1 X1",
        delivery="dairy_free=X2 vegan=X2",
        note=(
            "A pizza has cheese unless the menu says otherwise. The drink "
            "is a choice, and one option has no sugar."
        ),
    ),
    _row(
        'סכו"ם חד פעמי',
        "Disposable cutlery",
        item_type="not_a_dish",
        protein="unknown",
        expect="N1 N1 N1 N1 N1 N1 N1 N1 N1 N1 N1",
    ),
    _row(
        "כרובית מטוגנת",
        "Fried cauliflower",
        text="עם טחינה ולימון",
        groups=_MAYBE_FLOUR.format("כרובית מטוגנת") + "; deep_fried=core:מטוגנת",
        protein="low",
        carb="keto_core | check_coating",
        expect="Y6 LG1 S0 P3 S0 M2 S0 S0 S0 M2 X1",
    ),
    _row(
        "חציל שרוף על האש",
        "Fire-roasted aubergine",
        text="טחינה גולמית, שמן זית, פטרוזיליה",
        protein="low",
        carb="keto_core",
        expect="G1 LG1 S0 P3 S0 S0 S0 S0 S0 S0 S0",
    ),
    _row(
        "המבורגר טבעוני",
        "Vegan burger",
        text="קציצה מן הצומח בלחמנייה, חסה, עגבנייה, חמוצים",
        groups=_BREAD.format("לחמנייה") + "; legumes=possible:קציצה מן הצומח",
        protein="medium",
        carb="in_bread",
        expect="R4 LR4 S0 P2 S0 M1 S0 S0 S0 M1 M1",
        delivery="gluten_free=X2 paleo=X2 whole_food=X2",
        note=(
            "The menu's own word wins: vegan sets meat, fish_seafood, egg, "
            "dairy and honey to none. A plant patty is usually soy or peas."
        ),
    ),
    _row(
        "פיצה ללא גלוטן",
        "Gluten-free pizza",
        text="בצק ללא גלוטן, רוטב עגבניות, מוצרלה",
        groups="dairy=removable:מוצרלה; grains=core:בצק; refined_grain=core:בצק",
        protein="medium",
        carb="carb_body",
        expect="R1 LR1 S0 P2 M1 S0 S0 S0 M1 X1 X1",
        delivery="dairy_free=X2 vegan=X2",
        note=(
            "The menu's own word wins: gluten is none. It is still a "
            "preference, never a promise for coeliac disease."
        ),
    ),
    _row(
        "סלט ניסואז",
        "Niçoise salad",
        text="טונה, ביצה קשה, שעועית ירוקה, תפוחי אדמה, זיתים",
        groups="fish_seafood=removable:טונה; egg=removable:ביצה קשה",
        protein="medium",
        carb="keto_core carb_base_or_topping",
        expect="Y3 LY3 S0 P2 S0 S0 M1 S0 M1 S0 S0",
        delivery="keto=R7 low_carb=LR7 vegetarian=X2 vegan=X2",
        note=("Green beans are a vegetable, not legumes. A potato is not a grain."),
    ),
    _row(
        "טופו מוקפץ עם ירקות",
        "Stir-fried tofu with vegetables",
        text="ברוטב סויה וג'ינג'ר",
        groups="gluten=core:רוטב סויה; legumes=core:טופו",
        protein="high",
        carb="keto_core | check_sugar_or_starch",
        expect="Y6 LG1 S0 P1 S0 X1 S0 S0 S0 X1 S0",
        note=(
            "Soy sauce is brewed with wheat: gluten. Cooked into the dish "
            "it is core. Stir-fried is not deep_fried."
        ),
    ),
    _row(
        "תפוח אדמה אפוי",
        "Baked potato",
        text="עם שמנת חמוצה ועירית",
        groups="dairy=removable:שמנת חמוצה",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 S0 P3 M1 S0 S0 S0 M1 M1 S0",
        delivery="dairy_free=X2 vegan=X2 paleo=X2",
    ),
    _row(
        "צ'יפס",
        "French fries",
        groups="deep_fried=core:צ'יפס",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 S0 P3 S0 S0 S0 S0 S0 S0 X1",
        note="Whether the fryer is shared with breaded food is not known.",
    ),
    _row(
        "בייגל סלמון מעושן",
        "Smoked salmon bagel",
        text="גבינת שמנת, בצל סגול, צלפים",
        groups="dairy=removable:גבינת שמנת; "
        + _BREAD.format("בייגל")
        + "; fish_seafood=core:סלמון מעושן",
        protein="medium",
        carb="keto_core in_bread",
        expect="Y2 LY2 S0 P2 M1 M1 X1 S0 X1 M1 M1",
        delivery=(
            "keto=R7 low_carb=LR7 dairy_free=X2 gluten_free=X2 paleo=X2 whole_food=X2"
        ),
        note="Smoked fish is fish_seafood, never processed_meat.",
    ),
    _row(
        "קערת אסאי",
        "Açaí bowl",
        text=(
            "תוספות: גרנולה, דבש (מסומנות מראש, אפשר להסיר). "
            "חמאת בוטנים 5 ₪ [תוספת אופציונלית בתשלום]"
        ),
        groups="grains=removable+opt:גרנולה; honey=removable+opt:דבש"
        + "; added_sugar=possible:אסאי",
        protein="low",
        carb="carb_body",
        expect="R1 LR1 M1 P3 S0 S0 S0 S0 M1 M1 M2",
        note=(
            "Toppings ticked by default are in the dish, and the diner can "
            "untick them: removable with an option. The paid peanut butter "
            "is not ticked, so legumes is none."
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
    "LG1 LG2 LG3 LY1 LY2 LY3 LY5 LR1 LR2 LR4 LR5 LR6 LR7 "
    "S0 M1 M2 M3 X1 X2 P0 P1 P2 P3 P4".split()
)
"""Every rule code the specification defines."""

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


@pytest.mark.parametrize(("row", "profile", "delivery"), _CASES)
def test_every_row_gets_its_expected_code_and_verdict(
    row: Row, profile: Profile, delivery: bool
) -> None:
    answer = verdict(parse(row.record()), profile, delivery)
    expected = row.expected(profile, delivery)
    assert (answer.rule, answer.verdict) == (expected, verdict_of(expected))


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
        parts.append(f"`{group}` {row.groups[group]}{option} ({row.evidence[group]})")
    return "; ".join(parts) or "none"


def _names(names: list[str]) -> str:
    return ", ".join(f"`{name}`" for name in names) or "none"


def render() -> str:
    """The unit table as the Markdown ``docs/DIET_PROFILES.md`` prints."""
    lines = [
        "### Table A: the dishes and their fact records",
        "",
        "A group that is not listed is `none`. The words in brackets are the",
        'evidence. "option" means the group is in `option_exists`.',
        "",
        "| # | Dish | Type | Groups | Protein | Carb facts | Flags |",
        "|---|---|---|---|---|---|---|",
    ]
    for number, row in enumerate(TABLE, start=1):
        text = f"<br>{row.text}" if row.text else ""
        lines.append(
            f"| {number} | **{row.name}**<br>*{row.gloss}*{text} "
            f"| {row.item_type} | {_groups_cell(row)} | {row.protein} "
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
        "### Table D: why, for the boundary rows",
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
