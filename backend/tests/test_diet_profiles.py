"""Dish facts and diet profiles: every rule of ``docs/DIET_PROFILES.md``
(D64, proposed).

The unit table of sixty dishes is ``tests/test_diet_profiles_table.py``.
These tests take each rule on its own: the names against the schema file,
the validator's refusals, keto's delegation to Keton's tree, the proposed
low-carb and high-protein rules, the avoidance rule and its precedence,
combining, delivery mode and the waiter actions.
"""

import ast
import itertools
import json
from pathlib import Path
from typing import Any

import pytest

from app.facts import names, profiles, record
from app.facts.names import (
    AVOID_SETS,
    CARB_PROFILES,
    GOAL_PROFILES,
    NOT_MEDICAL_PROFILES,
    Group,
    Profile,
    ProteinLevel,
    Role,
    Verdict,
)
from app.facts.profiles import (
    WaiterAction,
    combined_verdict,
    low_carb_facts,
    verdict,
    waiter_actions,
)
from app.facts.record import DishFacts, FactsError, parse, validate
from app.model import decision
from tests.test_diet_profiles_table import TABLE, verdict_of

_FACTS_PACKAGE = Path(record.__file__).resolve().parent
_SCHEMA = json.loads(
    (_FACTS_PACKAGE / "dish_facts.schema.json").read_text(encoding="utf-8")
)
_FORBIDDEN_ROOTS = {"fastapi", "starlette", "httpx", "sqlalchemy"}


def _record(
    item_type: str = "dish",
    protein: str = "low",
    carb: str = "keto_core",
    flags: str = "",
    options: str = "",
    evidence: dict[str, str] | None = None,
    **roles: str,
) -> dict[str, Any]:
    """A fact record in the schema's JSON shape; a group not named is none."""
    return {
        "item_type": item_type,
        "groups": {g.value: roles.get(g.value, "none") for g in Group},
        "evidence": dict(evidence or {}),
        "option_exists": options.split(),
        "protein_level": protein,
        "carb_facts": carb.split(),
        "carb_flags": flags.split(),
    }


def _facts(**kwargs: Any) -> DishFacts:
    return parse(_record(**kwargs))


def _import_roots(module: Path) -> set[str]:
    """The top-level package of every import in ``module``."""
    roots: set[str] = set()
    for node in ast.walk(ast.parse(module.read_text(encoding="utf-8"))):
        if isinstance(node, ast.Import):
            roots |= {alias.name.split(".")[0] for alias in node.names}
        elif isinstance(node, ast.ImportFrom) and node.module:
            roots.add(node.module.split(".")[0])
    return roots


def _answer(
    facts: DishFacts, profile: str, delivery: bool = False
) -> tuple[str, str, tuple[str, ...]]:
    answer = verdict(facts, profile, delivery)
    return answer.verdict.value, answer.rule, tuple(g.value for g in answer.groups)


# --- The names and the schema file -------------------------------------------


def test_the_groups_are_the_schemas_in_its_order() -> None:
    groups = _SCHEMA["properties"]["groups"]
    assert [g.value for g in Group] == groups["required"]
    assert set(groups["properties"]) == set(Group)
    assert _SCHEMA["properties"]["option_exists"]["items"]["enum"] == list(Group)


def test_the_roles_and_levels_are_the_schemas() -> None:
    assert set(_SCHEMA["$defs"]["role"]["enum"]) == set(Role)
    assert _SCHEMA["properties"]["protein_level"]["enum"] == list(ProteinLevel)


def test_the_carb_tags_and_item_types_are_ketons() -> None:
    properties = _SCHEMA["properties"]
    assert properties["item_type"]["enum"] == list(decision.ITEM_TYPES)
    assert properties["carb_facts"]["items"]["enum"] == list(decision.FACTS)
    assert properties["carb_flags"]["items"]["enum"] == list(decision.FLAGS)


def test_the_required_and_optional_keys_are_the_schemas() -> None:
    assert list(record.REQUIRED_KEYS) == _SCHEMA["required"]
    assert {*record.REQUIRED_KEYS, *record.OPTIONAL_KEYS} == set(_SCHEMA["properties"])
    assert _SCHEMA["additionalProperties"] is False
    evidence = _SCHEMA["properties"]["evidence"]["additionalProperties"]
    assert evidence["maxLength"] == names.MAX_EVIDENCE_LENGTH


def test_a_role_is_stronger_the_more_surely_the_group_is_in_the_dish() -> None:
    assert list(Role) == [Role.NONE, Role.POSSIBLE, Role.REMOVABLE, Role.CORE]
    assert [names.ROLE_STRENGTH[role] for role in Role] == [0, 1, 2, 3]


def test_the_eleven_profiles_of_version_one() -> None:
    assert [p.value for p in Profile] == [
        "keto",
        "low_carb",
        "no_added_sugar",
        "high_protein",
        "dairy_free",
        "gluten_free",
        "vegetarian",
        "pescatarian",
        "vegan",
        "paleo",
        "whole_food",
    ]
    assert set(Profile) == CARB_PROFILES | GOAL_PROFILES | set(AVOID_SETS)
    assert NOT_MEDICAL_PROFILES == {Profile.GLUTEN_FREE, Profile.DAIRY_FREE}


def test_the_avoid_sets() -> None:
    assert {p.value: sorted(g.value for g in s) for p, s in AVOID_SETS.items()} == {
        "no_added_sugar": ["added_sugar", "honey"],
        "dairy_free": ["dairy"],
        "gluten_free": ["gluten"],
        "vegetarian": ["fish_seafood", "meat"],
        "pescatarian": ["meat"],
        "vegan": ["dairy", "egg", "fish_seafood", "honey", "meat"],
        "paleo": ["added_sugar", "dairy", "grains", "legumes", "processed_meat"],
        "whole_food": ["added_sugar", "deep_fried", "processed_meat", "refined_grain"],
    }


def test_the_facts_package_is_pure() -> None:
    modules = sorted(_FACTS_PACKAGE.rglob("*.py"))
    assert {"names.py", "record.py", "profiles.py"} <= {m.name for m in modules}
    roots = {root for module in modules for root in _import_roots(module)}
    assert "app" in roots
    assert roots & _FORBIDDEN_ROOTS == set()


# --- The validator ---------------------------------------------


def test_a_complete_record_is_valid_and_parses() -> None:
    facts = parse(
        _record(
            protein="high",
            carb="keto_core carb_choice",
            flags="check_binder",
            options="gluten",
            evidence={"gluten": "פיתה", "meat": "קבב"},
            gluten="removable",
            grains="removable",
            meat="core",
        )
    )
    assert facts.item_type == "dish"
    assert facts.groups[Group.GLUTEN] is Role.REMOVABLE
    assert facts.groups[Group.DAIRY] is Role.NONE
    assert facts.protein_level is ProteinLevel.HIGH
    assert facts.carb_facts == {"keto_core", "carb_choice"}
    assert facts.carb_flags == {"check_binder"}
    assert facts.evidence == {Group.GLUTEN: "פיתה", Group.MEAT: "קבב"}
    assert facts.option_exists == {Group.GLUTEN}


def test_evidence_and_option_exists_may_be_left_out() -> None:
    bare = _record()
    del bare["evidence"], bare["option_exists"]
    facts = parse(bare)
    assert facts.evidence == {}
    assert facts.option_exists == frozenset()


def _changed(**changes: Any) -> dict[str, Any]:
    return {**_record(dairy="core", meat="removable"), **changes}


def _with_group(name: str, role: Any) -> dict[str, Any]:
    changed = _record()
    changed["groups"][name] = role
    return changed


def _without(key: str) -> dict[str, Any]:
    changed = _record()
    del changed[key]
    return changed


def _without_group(name: str) -> dict[str, Any]:
    changed = _record()
    del changed["groups"][name]
    return changed


@pytest.mark.parametrize(
    ("broken", "errors"),
    [
        ("a dish", ["not an object"]),
        ([], ["not an object"]),
        (_without("groups"), ["missing key: groups"]),
        (_without("carb_flags"), ["missing key: carb_flags"]),
        (_changed(calories=450), ["unknown key: 'calories'"]),
        (_changed(item_type="snack"), ["item_type: unknown value 'snack'"]),
        (_changed(item_type=3), ["item_type: unknown value 3"]),
        (_changed(protein_level="lots"), ["protein_level: unknown value 'lots'"]),
        (_changed(groups=["dairy"]), ["groups: not an object"]),
        (_without_group("honey"), ["groups: missing group honey"]),
        (_with_group("gelatin", "core"), ["groups: unknown group 'gelatin'"]),
        (_with_group("dairy", "maybe"), ["groups.dairy: unknown role 'maybe'"]),
        (_with_group("dairy", None), ["groups.dairy: unknown role None"]),
        (_changed(evidence="גבינה"), ["evidence: not an object"]),
        (_changed(evidence={"dairy": 7}), ["evidence.dairy: not a string"]),
        (
            _changed(evidence={"dairy": "ג" * 61}),
            ["evidence.dairy: longer than 60 characters"],
        ),
        (_changed(carb_facts="keto_core"), ["carb_facts: not a list"]),
        (_changed(carb_facts=["sugary"]), ["carb_facts: unknown name 'sugary'"]),
        (
            _changed(carb_facts=["keto_core", "keto_core"]),
            ["carb_facts: keto_core is repeated"],
        ),
        (_changed(carb_flags=["check_oil"]), ["carb_flags: unknown name 'check_oil'"]),
        (_changed(carb_flags=[4]), ["carb_flags: unknown name 4"]),
        (
            _changed(option_exists=["gelatin"]),
            ["option_exists: unknown name 'gelatin'"],
        ),
        (
            _changed(option_exists=["meat", "meat"]),
            ["option_exists: meat is repeated"],
        ),
    ],
)
def test_what_the_schema_refuses(broken: object, errors: list[str]) -> None:
    assert validate(broken) == errors


@pytest.mark.parametrize(
    ("broken", "errors"),
    [
        (
            _changed(evidence={"gelatin": "ג'לטין"}),
            ["evidence: unknown group 'gelatin'"],
        ),
        (
            _changed(evidence={"egg": "ביצה"}),
            ["evidence.egg: the group's role is none"],
        ),
        (_changed(evidence={"dairy": "  "}), ["evidence.dairy: blank"]),
        (
            _changed(option_exists=["dairy"]),
            ["option_exists.dairy: the group's role is not removable"],
        ),
        (
            _changed(option_exists=["egg"]),
            ["option_exists.egg: the group's role is not removable"],
        ),
        (
            _record(item_type="not_a_dish", protein="unknown", carb="", dairy="core"),
            ["not_a_dish with a group, evidence or a protein level"],
        ),
        (
            _record(item_type="not_a_dish", protein="low", carb=""),
            ["not_a_dish with a group, evidence or a protein level"],
        ),
        (
            _record(refined_grain="core", grains="removable"),
            ["refined_grain is stronger than grains"],
        ),
        (
            _record(refined_grain="possible"),
            ["refined_grain is stronger than grains"],
        ),
        (
            _record(processed_meat="removable", meat="possible"),
            ["processed_meat is stronger than meat"],
        ),
        (
            _record(carb="keto_core carb_body"),
            ["carb tags: carb_body with keto_core"],
        ),
        (
            _record(item_type="dip", carb="adjustable_drink in_bread"),
            [
                "carb tags: adjustable_drink on a non-drink",
                "carb tags: in_bread on a non-dish",
            ],
        ),
        (
            _record(item_type="not_a_dish", protein="unknown", carb="keto_core"),
            ["carb tags: not_a_dish with facts or flags"],
        ),
    ],
)
def test_the_rules_beyond_the_schema(broken: object, errors: list[str]) -> None:
    assert validate(broken) == errors


def test_every_broken_rule_is_reported_at_once() -> None:
    broken = _changed(item_type="snack", protein_level="lots")
    del broken["carb_facts"]
    assert validate(broken) == [
        "missing key: carb_facts",
        "item_type: unknown value 'snack'",
        "protein_level: unknown value 'lots'",
    ]


def test_parse_raises_with_every_broken_rule() -> None:
    with pytest.raises(FactsError) as raised:
        parse(_record(refined_grain="core", processed_meat="core"))
    assert raised.value.errors == (
        "refined_grain is stronger than grains",
        "processed_meat is stronger than meat",
    )
    assert "refined_grain is stronger than grains; processed_meat" in str(raised.value)


def test_a_narrower_group_may_be_as_strong_as_its_wider_one() -> None:
    assert validate(_record(refined_grain="core", grains="core")) == []
    assert validate(_record(refined_grain="possible", grains="removable")) == []
    assert validate(_record(processed_meat="removable", meat="core")) == []


# --- Keto: Keton's tree, called and never copied ---------------------------------

_KETON_VERDICT = {
    "orderAsIs": "suitable",
    "modifiable": "modifiable",
    "nonKeto": "notSuitable",
    "notADish": "notADish",
}
_FACT_SETS = [
    frozenset(combo)
    for size in range(len(decision.FACTS) + 1)
    for combo in itertools.combinations(decision.FACTS, size)
]
_FLAG_SETS = [frozenset(), frozenset({"check_binder"}), frozenset({"gray_keto"})]


def _loose(
    item_type: str, carb_facts: frozenset[str], flags: frozenset[str]
) -> DishFacts:
    """Facts built without the validator: the trees answer every combination."""
    return DishFacts(
        item_type=item_type,
        groups={group: Role.NONE for group in Group},
        protein_level=ProteinLevel.UNKNOWN,
        carb_facts=carb_facts,
        carb_flags=flags,
    )


@pytest.mark.parametrize("delivery", [False, True])
def test_keto_is_ketons_tree_on_every_combination(delivery: bool) -> None:
    for item_type in decision.ITEM_TYPES:
        for carb_facts in _FACT_SETS:
            for flags in _FLAG_SETS:
                label, rule = decision.derive(item_type, carb_facts, flags, delivery)
                answer = verdict(_loose(item_type, carb_facts, flags), "keto", delivery)
                assert (answer.verdict, answer.rule) == (_KETON_VERDICT[label], rule)
                assert answer.groups == ()


def test_keto_calls_derive_and_holds_no_tree_of_its_own(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    calls: list[tuple[Any, ...]] = []

    def fake(*args: Any) -> tuple[str, str]:
        calls.append(args)
        return "nonKeto", "R9"

    monkeypatch.setattr(profiles, "derive", fake)
    facts = _facts(carb="keto_core", flags="small_portion")
    assert _answer(facts, "keto", delivery=True) == ("notSuitable", "R9", ())
    assert calls == [("dish", {"keto_core"}, {"small_portion"}, True)]


# --- Low carb (proposed) -----------------------------------------------------------


@pytest.mark.parametrize(
    ("carb", "kept"),
    [
        ("keto_core", "keto_core"),
        ("keto_core sweet_sauce_separable", "keto_core"),
        ("adjustable_drink", ""),
        ("keto_core coated", "keto_core"),
        ("keto_core sweet_or_starch_cooked_in", "keto_core"),
        (
            "keto_core coated sweet_or_starch_cooked_in",
            "keto_core coated sweet_or_starch_cooked_in",
        ),
        ("keto_core coated fixed_carb_side", "keto_core fixed_carb_side"),
        ("carb_body in_bread", "carb_body in_bread"),
        ("missing_info keto_option_exists", "missing_info keto_option_exists"),
    ],
)
def test_the_carb_facts_low_carb_judges(carb: str, kept: str) -> None:
    assert low_carb_facts(frozenset(carb.split())) == frozenset(kept.split())


@pytest.mark.parametrize(
    ("item_type", "carb", "flags", "restaurant", "delivery"),
    [
        ("dish", "keto_core", "", "LG1", "LG1"),
        ("dip", "keto_core", "", "LG2", "LG2"),
        ("drink", "adjustable_drink", "", "LG3", "LG3"),
        ("dish", "keto_core coated", "", "LG1", "LG1"),
        ("dish", "keto_core sweet_or_starch_cooked_in", "", "LG1", "LG1"),
        ("dish", "keto_core sweet_sauce_separable", "", "LG1", "LG1"),
        ("dish", "keto_core", "check_binder check_coating", "LG1", "LG1"),
        ("dish", "keto_core coated sweet_or_starch_cooked_in", "", "LR2", "LR2"),
        ("dish", "keto_core fixed_carb_side", "", "LY1", "LR7"),
        ("dish", "keto_core carb_choice keto_option_exists", "", "LY1", "LY1"),
        ("dish", "keto_core in_bread", "", "LY2", "LR7"),
        ("dish", "keto_core carb_base_or_topping", "", "LY3", "LR7"),
        ("dish", "missing_info", "", "LY5", "LY5"),
        ("dish", "carb_body", "", "LR1", "LR1"),
        ("dip", "carb_body", "", "LR5", "LR5"),
        ("dish", "in_bread", "", "LR4", "LR4"),
        ("deal", "carb_choice", "", "LR6", "LR6"),
    ],
)
def test_low_carb_rules(
    item_type: str, carb: str, flags: str, restaurant: str, delivery: str
) -> None:
    facts = _facts(item_type=item_type, carb=carb, flags=flags)
    for mode, code in ((False, restaurant), (True, delivery)):
        assert _answer(facts, "low_carb", mode) == (verdict_of(code).value, code, ())


@pytest.mark.parametrize("delivery", [False, True])
def test_low_carb_is_never_stricter_than_keto(delivery: bool) -> None:
    stricter = [
        (item_type, sorted(carb_facts), sorted(flags))
        for item_type in decision.ITEM_TYPES
        for carb_facts in _FACT_SETS
        for flags in _FLAG_SETS
        if names.SEVERITY[
            verdict(_loose(item_type, carb_facts, flags), "low_carb", delivery).verdict
        ]
        > names.SEVERITY[
            verdict(_loose(item_type, carb_facts, flags), "keto", delivery).verdict
        ]
    ]
    assert stricter == []


def test_low_carb_is_looser_than_keto_somewhere() -> None:
    schnitzel = _facts(carb="keto_core coated")
    assert _answer(schnitzel, "keto")[0] == "notSuitable"
    assert _answer(schnitzel, "low_carb")[0] == "suitable"


# --- High protein (proposed) ---------------------------------------------------------


@pytest.mark.parametrize(
    ("item_type", "protein", "code"),
    [
        ("dish", "high", "P1"),
        ("dish", "medium", "P2"),
        ("dish", "low", "P3"),
        ("dish", "unknown", "P4"),
        ("deal", "low", "P3"),
        ("deal", "unknown", "P4"),
        ("drink", "high", "P1"),
        ("drink", "medium", "P0"),
        ("drink", "low", "P0"),
        ("dip", "low", "P0"),
        ("dip", "unknown", "P0"),
    ],
)
def test_high_protein_rules(item_type: str, protein: str, code: str) -> None:
    carb = "keto_core" if item_type != "drink" else ""
    facts = _facts(item_type=item_type, protein=protein, carb=carb, meat="core")
    for delivery in (False, True):
        assert _answer(facts, "high_protein", delivery) == (
            verdict_of(code).value,
            code,
            (),
        )


# --- The avoidance rule ---------------------------------------------


@pytest.mark.parametrize(
    ("roles", "code", "groups"),
    [
        ({}, "S0", ()),
        ({"gluten": "core", "grains": "core", "deep_fried": "core"}, "S0", ()),
        ({"dairy": "possible"}, "M2", ("dairy",)),
        ({"dairy": "removable"}, "M1", ("dairy",)),
        ({"dairy": "core"}, "X1", ("dairy",)),
        ({"dairy": "removable", "meat": "possible"}, "M1", ("dairy", "meat")),
        (
            {"honey": "possible", "fish_seafood": "possible"},
            "M2",
            ("fish_seafood", "honey"),
        ),
        ({"dairy": "core", "meat": "removable"}, "X1", ("dairy",)),
        ({"dairy": "core", "meat": "core"}, "X1", ("dairy", "meat")),
    ],
)
def test_the_worst_role_over_the_avoid_set_decides(
    roles: dict[str, str], code: str, groups: tuple[str, ...]
) -> None:
    # Vegan avoids meat, fish_seafood, egg, dairy and honey, and nothing else.
    assert _answer(_facts(**roles), "vegan") == (verdict_of(code).value, code, groups)


@pytest.mark.parametrize(("profile", "avoided"), list(AVOID_SETS.items()))
def test_each_avoidance_profile_reads_only_its_avoid_set(
    profile: Profile, avoided: frozenset[Group]
) -> None:
    for group in Group:
        roles = {group.value: "core"}
        roles |= {
            wide.value: "core" for narrow, wide in names.SUBSETS if narrow is group
        }
        answer = verdict(_facts(**roles), profile)
        refused = answer.verdict is Verdict.NOT_SUITABLE
        widened = {Group(name) for name in roles}
        assert refused == bool(widened & avoided), (profile, group)


def test_missing_info_makes_an_avoidance_profile_ask() -> None:
    unknown = _facts(carb="missing_info", protein="unknown")
    assert _answer(unknown, "vegan") == ("modifiable", "M3", ())
    assert _answer(unknown, "vegan", delivery=True) == ("modifiable", "M3", ())
    fish_of_the_day = _facts(carb="missing_info keto_core", fish_seafood="core")
    assert _answer(fish_of_the_day, "vegetarian") == (
        "notSuitable",
        "X1",
        ("fish_seafood",),
    )
    assert _answer(fish_of_the_day, "dairy_free") == ("modifiable", "M3", ())
    assert _answer(_facts(carb="missing_info", dairy="possible"), "dairy_free") == (
        "modifiable",
        "M2",
        ("dairy",),
    )


def test_honey_is_refused_by_no_added_sugar_and_vegan_only() -> None:
    glazed = _facts(honey="core")
    refusing = {
        p for p in AVOID_SETS if verdict(glazed, p).verdict is Verdict.NOT_SUITABLE
    }
    assert refusing == {Profile.NO_ADDED_SUGAR, Profile.VEGAN}


def test_not_a_dish_is_not_a_dish_under_every_profile() -> None:
    cutlery = _facts(item_type="not_a_dish", protein="unknown", carb="")
    for profile in Profile:
        for delivery in (False, True):
            assert _answer(cutlery, profile, delivery) == ("notADish", "N1", ())


def test_an_unknown_profile_is_refused() -> None:
    with pytest.raises(ValueError, match="kosher"):
        verdict(_facts(), "kosher")
    with pytest.raises(ValueError, match="kosher"):
        combined_verdict(_facts(), ["vegan", "kosher"])


# --- Delivery mode ---------------------------------------------


def test_delivery_refuses_a_removable_group_the_menu_offers_no_way_round() -> None:
    salad = _facts(dairy="removable")
    assert _answer(salad, "dairy_free") == ("modifiable", "M1", ("dairy",))
    assert _answer(salad, "dairy_free", delivery=True) == (
        "notSuitable",
        "X2",
        ("dairy",),
    )


def test_delivery_keeps_a_removable_group_the_menu_offers_a_way_round() -> None:
    coffee = _facts(item_type="drink", carb="", options="dairy", dairy="removable")
    for delivery in (False, True):
        assert _answer(coffee, "dairy_free", delivery) == (
            "modifiable",
            "M1",
            ("dairy",),
        )


def test_delivery_names_only_the_groups_with_no_way_round() -> None:
    burger = _facts(
        options="deep_fried",
        deep_fried="removable",
        refined_grain="removable",
        grains="removable",
        added_sugar="possible",
    )
    assert _answer(burger, "whole_food") == (
        "modifiable",
        "M1",
        ("refined_grain", "added_sugar", "deep_fried"),
    )
    assert _answer(burger, "whole_food", delivery=True) == (
        "notSuitable",
        "X2",
        ("refined_grain",),
    )


def test_delivery_keeps_a_possible_group_as_a_question() -> None:
    kebab = _facts(gluten="possible", grains="possible")
    for delivery in (False, True):
        assert _answer(kebab, "gluten_free", delivery) == (
            "modifiable",
            "M2",
            ("gluten",),
        )


def test_delivery_changes_keto_and_low_carb_as_keton_does() -> None:
    plate = _facts(carb="keto_core fixed_carb_side")
    assert _answer(plate, "keto", delivery=True) == ("notSuitable", "R7", ())
    assert _answer(plate, "low_carb", delivery=True) == ("notSuitable", "LR7", ())


def test_delivery_is_never_kinder_than_the_restaurant() -> None:
    kinder = [
        (row.gloss, profile.value)
        for row in TABLE
        for profile in Profile
        if names.SEVERITY[verdict(parse(row.record()), profile, True).verdict]
        < names.SEVERITY[verdict(parse(row.record()), profile, False).verdict]
    ]
    assert kinder == []


# --- Combining ---------------------------------------------


def test_the_combined_verdict_is_the_worst_one() -> None:
    cheeseburger = _facts(
        protein="high",
        carb="keto_core in_bread",
        dairy="removable",
        meat="core",
        gluten="removable",
        grains="removable",
    )
    answer = combined_verdict(cheeseburger, ["dairy_free", "keto", "pescatarian"])
    assert (answer.verdict, answer.rule, answer.profile) == (
        Verdict.NOT_SUITABLE,
        "X1",
        Profile.PESCATARIAN,
    )
    assert answer.groups == (Group.MEAT,)
    assert [(a.profile.value, a.rule) for a in answer.by_profile] == [
        ("keto", "Y2"),
        ("dairy_free", "M1"),
        ("pescatarian", "X1"),
    ]
    assert answer.goals == ()


def test_a_tie_goes_to_the_first_profile_and_gathers_every_group() -> None:
    salad = _facts(dairy="removable", egg="possible", gluten="removable", grains="core")
    answer = combined_verdict(salad, ["vegan", "gluten_free", "dairy_free"])
    assert (answer.verdict, answer.rule, answer.profile) == (
        Verdict.MODIFIABLE,
        "M1",
        Profile.DAIRY_FREE,
    )
    assert answer.groups == (Group.DAIRY, Group.GLUTEN, Group.EGG)


def test_only_the_profiles_with_the_worst_verdict_name_groups() -> None:
    dish = _facts(dairy="core", gluten="removable", grains="removable")
    answer = combined_verdict(dish, ["dairy_free", "gluten_free"])
    assert (answer.verdict, answer.groups) == (Verdict.NOT_SUITABLE, (Group.DAIRY,))


def test_one_profile_combined_is_that_profile() -> None:
    for row in TABLE:
        facts = parse(row.record())
        for profile in Profile:
            single = verdict(facts, profile)
            answer = combined_verdict(facts, [profile])
            assert (answer.verdict, answer.rule, answer.profile, answer.groups) == (
                single.verdict,
                single.rule,
                profile,
                single.groups,
            )


def test_a_profile_chosen_twice_counts_once() -> None:
    answer = combined_verdict(_facts(dairy="core"), ["dairy_free", "dairy_free"])
    assert [a.profile for a in answer.by_profile] == [Profile.DAIRY_FREE]


def test_no_profile_is_refused() -> None:
    with pytest.raises(ValueError, match="no profile"):
        combined_verdict(_facts(), [])


def test_a_goal_never_makes_a_combined_verdict_worse() -> None:
    salad = _facts(protein="low")
    assert _answer(salad, "high_protein")[0] == "notSuitable"
    answer = combined_verdict(salad, ["vegan", "high_protein"])
    assert (answer.verdict, answer.rule, answer.profile) == (
        Verdict.SUITABLE,
        "S0",
        Profile.VEGAN,
    )
    assert [(a.profile.value, a.rule) for a in answer.goals] == [("high_protein", "P3")]
    assert len(answer.by_profile) == 2


def test_a_goal_chosen_alone_gives_its_own_verdict() -> None:
    answer = combined_verdict(_facts(protein="medium"), ["high_protein"])
    assert (answer.verdict, answer.rule, answer.profile) == (
        Verdict.MODIFIABLE,
        "P2",
        Profile.HIGH_PROTEIN,
    )
    assert answer.goals == answer.by_profile


def test_combining_passes_delivery_mode_on() -> None:
    salad = _facts(dairy="removable")
    assert combined_verdict(salad, ["keto", "vegan"]).rule == "M1"
    assert combined_verdict(salad, ["keto", "vegan"], delivery=True).rule == "X2"


def test_the_wider_diet_decides_when_diets_nest() -> None:
    for row in TABLE:
        facts = parse(row.record())
        ranks = [
            names.SEVERITY[verdict(facts, profile).verdict]
            for profile in ("pescatarian", "vegetarian", "vegan")
        ]
        assert ranks == sorted(ranks), row.gloss


# --- The waiter actions ---------------------------------------------


def test_one_action_per_responsible_group() -> None:
    facts = _facts(
        options="dairy",
        evidence={"dairy": "חלב", "meat": "חזה עוף"},
        dairy="removable",
        meat="removable",
        egg="possible",
    )
    assert waiter_actions(facts, verdict(facts, "vegan")) == (
        WaiterAction("choose", Group.DAIRY, "חלב"),
        WaiterAction("without", Group.MEAT, "חזה עוף"),
        WaiterAction("ask", Group.EGG, ""),
    )


def test_missing_info_asks_what_the_dish_contains() -> None:
    facts = _facts(carb="missing_info")
    assert waiter_actions(facts, verdict(facts, "paleo")) == (
        WaiterAction("ask_contents", None, ""),
    )


@pytest.mark.parametrize(
    ("profile", "roles"),
    [
        ("vegan", {}),
        ("vegan", {"meat": "core"}),
        ("keto", {"gluten": "removable", "grains": "removable"}),
        ("low_carb", {"gluten": "removable", "grains": "removable"}),
        ("high_protein", {}),
    ],
)
def test_no_action_for_any_other_answer(profile: str, roles: dict[str, str]) -> None:
    facts = _facts(protein="medium", carb="keto_core in_bread", **roles)
    assert waiter_actions(facts, verdict(facts, profile)) == ()


def test_delivery_has_no_action_for_a_refused_dish() -> None:
    facts = _facts(dairy="removable")
    assert waiter_actions(facts, verdict(facts, "dairy_free", delivery=True)) == ()
