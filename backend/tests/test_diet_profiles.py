"""Dish facts and diet profiles: every rule of ``docs/DIET_PROFILES.md``
(D64; version 3).

The unit table of seventy-five dishes is
``tests/test_diet_profiles_table.py``. These tests take each rule on its
own: the names against the schema file, the validator's refusals, keto's
delegation to Keton's tree, the low-carb rule and the proof that it is never
stricter than keto, the high-protein rule, the avoidance rule and its
precedence, the kinds of
dairy and of added sugar, the notes, combining, delivery mode and the
waiter actions.
"""

import ast
import itertools
import json
from dataclasses import replace
from pathlib import Path
from typing import Any

import pytest

from app.facts import names, profiles, record
from app.facts.names import (
    AVOID_SETS,
    CARB_PROFILES,
    GOAL_PROFILES,
    NOT_MEDICAL_PROFILES,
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
from app.facts.profiles import (
    WaiterAction,
    avoid_set,
    combined_verdict,
    verdict,
    waiter_actions,
)
from app.facts.record import SERVER_KEYS, DishFacts, FactsError, parse, validate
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
    load: str | None = None,
    kind: str | None = None,
    sugar: str | None = None,
    **roles: str,
) -> dict[str, Any]:
    """A fact record in the schema's JSON shape; a group not named is none.

    A carb load that is not given is the least the record's own rules
    allow: ``unknown`` for an item that is not a dish, ``moderate`` under
    ``carb_body`` or ``coated``, else ``trace``. A dairy kind that is not
    given is ``other`` on a dish with dairy, and so is a sugar kind on a
    dish with added sugar.
    """
    if load is None:
        solid = {"carb_body", "coated"} & set(carb.split())
        load = "moderate" if solid else "trace"
        load = "unknown" if item_type == "not_a_dish" else load
    if kind is None:
        kind = "none" if roles.get("dairy", "none") == "none" else "other"
    if sugar is None:
        sugar = "none" if roles.get("added_sugar", "none") == "none" else "other"
    return {
        "item_type": item_type,
        "groups": {g.value: roles.get(g.value, "none") for g in Group},
        "evidence": dict(evidence or {}),
        "option_exists": options.split(),
        "dairy_kind": kind,
        "sugar_kind": sugar,
        "protein_level": protein,
        "carb_load": load,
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


def test_the_kinds_and_the_carb_load_are_the_schemas() -> None:
    properties = _SCHEMA["properties"]
    assert properties["carb_load"]["enum"] == list(CarbLoad)
    assert properties["dairy_kind"]["enum"] == list(DairyKind)
    assert properties["sugar_kind"]["enum"] == list(SugarKind)
    assert "ingredient_flags" not in properties
    assert len(Group) == 14
    assert Group.GELATIN == "gelatin"


def test_the_schema_uses_only_the_keywords_the_bakeoff_validator_reads() -> None:
    allowed = {
        "type",
        "enum",
        "required",
        "properties",
        "additionalProperties",
        "items",
        "uniqueItems",
        "maxLength",
        "$ref",
        "$defs",
        "$schema",
        "$id",
        "title",
        "description",
    }

    def keywords(node: object, inside_properties: bool = False) -> set[str]:
        if isinstance(node, list):
            return {word for item in node for word in keywords(item)}
        if not isinstance(node, dict):
            return set()
        found: set[str] = set()
        for key, value in node.items():
            if not inside_properties:
                found.add(key)
            named = key in {"properties", "$defs"} and not inside_properties
            found |= keywords(value, inside_properties=named)
        return found

    assert keywords(_SCHEMA) - allowed == set()


def test_the_carb_tags_and_item_types_are_ketons() -> None:
    properties = _SCHEMA["properties"]
    assert properties["item_type"]["enum"] == list(decision.ITEM_TYPES)
    assert properties["carb_facts"]["items"]["enum"] == list(decision.FACTS)
    assert properties["carb_flags"]["items"]["enum"] == list(decision.FLAGS)


def test_the_required_and_optional_keys_are_the_schemas() -> None:
    assert list(record.REQUIRED_KEYS) == _SCHEMA["required"]
    assert {*record.REQUIRED_KEYS, *record.OPTIONAL_KEYS} == set(_SCHEMA["properties"])
    assert _SCHEMA["additionalProperties"] is False
    # The server's own keys are not asked of the model, so it may not write one.
    assert not set(SERVER_KEYS) & set(_SCHEMA["properties"])
    # No model is asked for what the server adds, and none may write it.
    assert set(record.SERVER_KEYS).isdisjoint(_SCHEMA["properties"])
    evidence = _SCHEMA["properties"]["evidence"]["additionalProperties"]
    assert evidence["maxLength"] == names.MAX_EVIDENCE_LENGTH


def test_a_role_is_stronger_the_more_surely_the_group_is_in_the_dish() -> None:
    assert list(Role) == [Role.NONE, Role.POSSIBLE, Role.REMOVABLE, Role.CORE]
    assert [names.ROLE_STRENGTH[role] for role in Role] == [0, 1, 2, 3]


def test_the_thirteen_profiles_of_version_one() -> None:
    assert [p.value for p in Profile] == [
        "keto",
        "low_carb",
        "no_added_sugar",
        "high_protein",
        "dairy_free",
        "lactose_free",
        "gluten_free",
        "vegetarian",
        "pescatarian",
        "no_shellfish",
        "vegan",
        "paleo",
        "whole_food",
    ]
    assert set(Profile) == CARB_PROFILES | GOAL_PROFILES | set(AVOID_SETS)
    assert NOT_MEDICAL_PROFILES == {
        Profile.GLUTEN_FREE,
        Profile.DAIRY_FREE,
        Profile.LACTOSE_FREE,
        Profile.NO_SHELLFISH,
    }


def test_the_avoid_sets() -> None:
    assert {p.value: sorted(g.value for g in s) for p, s in AVOID_SETS.items()} == {
        "no_added_sugar": ["added_sugar", "honey"],
        "dairy_free": ["dairy"],
        "lactose_free": ["dairy"],
        "gluten_free": ["gluten"],
        "vegetarian": ["fish_seafood", "gelatin", "meat"],
        "pescatarian": ["meat"],
        "no_shellfish": ["shellfish"],
        "vegan": ["dairy", "egg", "fish_seafood", "gelatin", "honey", "meat"],
        "paleo": ["added_sugar", "dairy", "grains", "legumes"],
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
    assert facts.carb_load is CarbLoad.TRACE
    assert facts.dairy_kind is DairyKind.NONE
    assert facts.sugar_kind is SugarKind.NONE


def test_the_new_facts_parse() -> None:
    facts = _facts(
        carb="keto_core sweet_sauce_separable",
        dairy="removable",
        kind="low_lactose",
        added_sugar="removable",
        sugar="syrup",
    )
    assert facts.dairy_kind is DairyKind.LOW_LACTOSE
    assert facts.sugar_kind is SugarKind.SYRUP
    assert parse(_record(carb="carb_body", load="high")).carb_load is CarbLoad.HIGH


def test_the_optional_keys_may_be_left_out() -> None:
    bare = _record()
    for key in record.OPTIONAL_KEYS:
        del bare[key]
    facts = parse(bare)
    assert facts.evidence == {}
    assert facts.option_exists == frozenset()
    assert facts.dairy_kind is DairyKind.NONE
    assert facts.sugar_kind is SugarKind.NONE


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
        (_without("carb_load"), ["missing key: carb_load"]),
        (_changed(carb_load="lots"), ["carb_load: unknown value 'lots'"]),
        (_changed(carb_load=12), ["carb_load: unknown value 12"]),
        (_changed(dairy_kind="ghee"), ["dairy_kind: unknown value 'ghee'"]),
        (_changed(sugar_kind="honey"), ["sugar_kind: unknown value 'honey'"]),
        (_changed(ingredient_flags=[]), ["unknown key: 'ingredient_flags'"]),
        (_changed(calories=450), ["unknown key: 'calories'"]),
        (_changed(item_type="snack"), ["item_type: unknown value 'snack'"]),
        (_changed(item_type=3), ["item_type: unknown value 3"]),
        (_changed(protein_level="lots"), ["protein_level: unknown value 'lots'"]),
        (_changed(groups=["dairy"]), ["groups: not an object"]),
        (_without_group("honey"), ["groups: missing group honey"]),
        (_with_group("alcohol", "core"), ["groups: unknown group 'alcohol'"]),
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
            _changed(option_exists=["alcohol"]),
            ["option_exists: unknown name 'alcohol'"],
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
            _changed(evidence={"alcohol": "יין"}),
            ["evidence: unknown group 'alcohol'"],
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
            _record(item_type="not_a_dish", protein="unknown", carb="", meat="core"),
            ["not_a_dish with a group, evidence or a protein level"],
        ),
        (
            _record(item_type="not_a_dish", protein="unknown", carb="", load="trace"),
            ["not_a_dish with a carb load, a dairy kind or a sugar kind"],
        ),
        (
            _record(dairy="possible", kind="none"),
            ["dairy_kind: missing on a dish with dairy"],
        ),
        (_record(kind="butter"), ["dairy_kind: given on a dish with no dairy"]),
        (
            _record(added_sugar="possible", sugar="none"),
            ["sugar_kind: missing on a dish with added_sugar"],
        ),
        (
            _record(sugar="syrup"),
            ["sugar_kind: given on a dish with no added_sugar"],
        ),
        (
            _record(shellfish="core", fish_seafood="possible"),
            ["shellfish is stronger than fish_seafood"],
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


@pytest.mark.parametrize(
    ("broken", "errors"),
    [
        (
            _record(carb="carb_body", load="trace"),
            ["carb_load: carb_body needs moderate or high"],
        ),
        (
            _record(carb="keto_core coated", load="unknown"),
            ["carb_load: coated needs moderate or high"],
        ),
        (
            _record(carb="keto_core fixed_carb_side", load="high"),
            ["carb_load: high on a dish Keton's tree does not refuse"],
        ),
        (
            _record(carb="keto_core", flags="small_portion", load="unknown"),
            ["carb_load: unknown on a dish Keton's tree orders as is"],
        ),
        (
            _record(carb="keto_core fixed_carb_side", added_sugar="core"),
            ["sweetener: core on a dish Keton's tree does not refuse"],
        ),
        (
            _record(carb="keto_core", honey="core"),
            ["sweetener: core on a dish Keton's tree does not refuse"],
        ),
        (
            _record(carb="keto_core", added_sugar="removable"),
            ["sweetener: removable on a dish Keton's tree changes nothing in"],
        ),
        (
            _record(carb="keto_core", flags="check_binder", honey="removable"),
            ["sweetener: removable on a dish Keton's tree changes nothing in"],
        ),
        (
            _record(carb="keto_core sweet_sauce_separable"),
            ["sweet_sauce_separable with no added_sugar or honey"],
        ),
        (
            _record(carb="keto_core carb_body", load="trace"),
            ["carb tags: carb_body with keto_core"],
        ),
    ],
)
def test_the_carb_load_and_the_sweeteners_agree_with_ketons_tree(
    broken: object, errors: list[str]
) -> None:
    assert validate(broken) == errors


@pytest.mark.parametrize(
    "valid",
    [
        _record(carb="carb_body", load="moderate"),
        _record(carb="carb_body", load="high", added_sugar="core"),
        _record(carb="keto_core coated", load="moderate"),
        _record(carb="keto_core sweet_or_starch_cooked_in", honey="core"),
        _record(carb="keto_core sweet_sauce_separable", added_sugar="removable"),
        _record(carb="keto_core sweet_sauce_separable", honey="possible"),
        _record(carb="keto_core fixed_carb_side", added_sugar="removable"),
        _record(item_type="drink", carb="adjustable_drink", added_sugar="removable"),
        _record(carb="keto_core", added_sugar="possible"),
        _record(carb="in_bread", load="unknown"),
        _record(carb="missing_info", load="unknown", protein="unknown"),
        _record(carb="keto_core", flags="check_binder", load="unknown"),
    ],
)
def test_what_the_carb_rules_allow(valid: object) -> None:
    assert validate(valid) == []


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
        parse(_record(kind="butter", refined_grain="core", processed_meat="core"))
    assert raised.value.errors == (
        "dairy_kind: given on a dish with no dairy",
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


_NO_GROUPS = {group: Role.NONE for group in Group}


def _loose(
    item_type: str,
    carb_facts: frozenset[str],
    flags: frozenset[str],
    load: CarbLoad = CarbLoad.UNKNOWN,
    roles: dict[Group, Role] | None = None,
    options: frozenset[Group] = frozenset(),
) -> DishFacts:
    """Facts built without the validator: the trees answer every combination."""
    return DishFacts(
        item_type=item_type,
        groups={**_NO_GROUPS, **(roles or {})},
        protein_level=ProteinLevel.UNKNOWN,
        carb_load=load,
        carb_facts=carb_facts,
        carb_flags=flags,
        option_exists=options,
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


# --- Low carb ----------------------------------------------------------------------

_SUGAR = {"added_sugar": "removable"}


@pytest.mark.parametrize(
    ("item_type", "carb", "extra", "restaurant", "delivery"),
    [
        ("dish", "keto_core", {}, "LS0", "LS0"),
        ("dip", "keto_core", {}, "LS0", "LS0"),
        ("drink", "adjustable_drink", {}, "LS0", "LS0"),
        ("dish", "keto_core coated", {}, "LS0", "LS0"),
        ("dish", "carb_body", {}, "LS0", "LS0"),
        ("dip", "carb_body", {}, "LS0", "LS0"),
        ("dish", "keto_core sweet_or_starch_cooked_in", {}, "LS0", "LS0"),
        ("dish", "keto_core", {"flags": "check_binder check_coating"}, "LS0", "LS0"),
        ("dish", "keto_core", {"added_sugar": "possible"}, "LS0", "LS0"),
        ("dish", "carb_body", {"load": "high"}, "LX1", "LX1"),
        ("dish", "keto_core coated", {"load": "high"}, "LX1", "LX1"),
        ("dish", "in_bread", {"load": "high"}, "LX1", "LX1"),
        ("deal", "carb_choice", {"load": "high"}, "LX1", "LX1"),
        ("dish", "keto_core fixed_carb_side", {}, "LM2", "LX3"),
        ("dish", "keto_core carb_choice keto_option_exists", {}, "LM2", "LM2"),
        ("dish", "keto_core in_bread", {}, "LM2", "LX3"),
        ("dish", "keto_core carb_base_or_topping", {}, "LM2", "LX3"),
        ("dish", "keto_core coated fixed_carb_side", {}, "LM2", "LX3"),
        ("dish", "carb_body in_bread", {}, "LM2", "LX3"),
        ("dish", "in_bread", {"load": "unknown"}, "LM2", "LX3"),
        ("dish", "missing_info", {"load": "unknown"}, "LM3", "LM3"),
        ("dish", "missing_info", {}, "LM3", "LM3"),
        ("dish", "missing_info keto_core in_bread", {}, "LM3", "LM3"),
        (
            "dish",
            "keto_core",
            {"flags": "check_binder", "load": "unknown"},
            "LM3",
            "LM3",
        ),
        ("dish", "carb_body", {"load": "unknown"}, "LM3", "LM3"),
    ],
)
def test_low_carb_rules_that_name_no_group(
    item_type: str, carb: str, extra: dict[str, str], restaurant: str, delivery: str
) -> None:
    if extra.get("load") == "unknown" and "carb_body" in carb:
        # Not a valid record (carb_body needs a load), but the rule still reads.
        facts = _loose(item_type, frozenset(carb.split()), frozenset())
    else:
        facts = _facts(item_type=item_type, carb=carb, **extra)
    for mode, code in ((False, restaurant), (True, delivery)):
        assert _answer(facts, "low_carb", mode) == (verdict_of(code).value, code, ())


@pytest.mark.parametrize(
    ("carb", "extra", "restaurant", "delivery"),
    [
        (
            "keto_core sweet_or_starch_cooked_in",
            {"added_sugar": "core"},
            ("LX2", ("added_sugar",)),
            ("LX2", ("added_sugar",)),
        ),
        (
            "keto_core sweet_or_starch_cooked_in",
            {"honey": "core", "added_sugar": "removable"},
            ("LX2", ("honey",)),
            ("LX2", ("honey",)),
        ),
        (
            "keto_core sweet_sauce_separable",
            _SUGAR,
            ("LM1", ("added_sugar",)),
            ("LX3", ("added_sugar",)),
        ),
        (
            "keto_core sweet_sauce_separable",
            {**_SUGAR, "options": "added_sugar"},
            ("LM1", ("added_sugar",)),
            ("LM1", ("added_sugar",)),
        ),
        (
            "keto_core sweet_sauce_separable keto_option_exists",
            _SUGAR,
            ("LM1", ("added_sugar",)),
            ("LM1", ("added_sugar",)),
        ),
        (
            "keto_core fixed_carb_side",
            {"honey": "removable", "added_sugar": "removable"},
            ("LM1", ("honey", "added_sugar")),
            ("LX3", ("honey", "added_sugar")),
        ),
        (
            "keto_core fixed_carb_side",
            {**_SUGAR, "options": "added_sugar"},
            ("LM1", ("added_sugar",)),
            ("LX3", ()),
        ),
    ],
)
def test_low_carb_rules_that_name_the_sugar(
    carb: str,
    extra: dict[str, str],
    restaurant: tuple[str, tuple[str, ...]],
    delivery: tuple[str, tuple[str, ...]],
) -> None:
    facts = _facts(carb=carb, **extra)
    for mode, (code, groups) in ((False, restaurant), (True, delivery)):
        assert _answer(facts, "low_carb", mode) == (
            verdict_of(code).value,
            code,
            groups,
        )


def test_a_possible_sugar_never_changes_a_low_carb_verdict() -> None:
    for row in TABLE:
        if row.item_type == "not_a_dish":
            continue
        if "sweet_sauce_separable" in row.carb_facts:
            continue  # the validator wants a sweetener beside this fact
        with_sugar = row.record()
        without = row.record()
        for group in ("added_sugar", "honey"):
            if with_sugar["groups"][group] == "none":
                with_sugar["groups"][group] = "possible"
                # A group the menu rules out is not asked about (D80).
                with_sugar["ruled_out"] = [
                    out for out in with_sugar.get("ruled_out", []) if out != group
                ]
                if group == "added_sugar":
                    with_sugar["sugar_kind"] = "other"
            if without["groups"][group] == "possible":
                without["groups"][group] = "none"
                without["evidence"].pop(group, None)
                if group == "added_sugar":
                    without["sugar_kind"] = "none"
        for delivery in (False, True):
            assert (
                verdict(parse(with_sugar), "low_carb", delivery).rule
                == verdict(parse(without), "low_carb", delivery).rule
            ), row.gloss


_PROOF_FLAGS = [frozenset(), frozenset({"check_binder"})]
_SWEET_STATES: list[tuple[dict[Group, Role], frozenset[Group]]] = [
    ({}, frozenset()),
    ({Group.ADDED_SUGAR: Role.POSSIBLE}, frozenset()),
    ({Group.ADDED_SUGAR: Role.REMOVABLE}, frozenset()),
    ({Group.ADDED_SUGAR: Role.REMOVABLE}, frozenset({Group.ADDED_SUGAR})),
    ({Group.HONEY: Role.CORE}, frozenset()),
]


def _valid_carb_records() -> list[DishFacts]:
    """Every record the validator's carb rules allow, over every item type,
    every combination of Keton's facts, a dish with and without a check
    flag, every carb load and every state of the sweetener groups."""
    found = []
    for item_type in decision.ITEM_TYPES:
        for carb_facts in _FACT_SETS:
            for flags in _PROOF_FLAGS:
                if decision.consistency(item_type, carb_facts, flags):
                    continue
                for load in CarbLoad:
                    for roles, options in _SWEET_STATES:
                        facts = _loose(
                            item_type, carb_facts, flags, load, roles, options
                        )
                        if not record.carb_consistency(facts):
                            found.append(facts)
    return found


def test_low_carb_is_never_stricter_than_keto() -> None:
    valid = _valid_carb_records()
    assert len(valid) > 10_000
    stricter = [
        (facts.item_type, sorted(facts.carb_facts), facts.carb_load, delivery)
        for facts in valid
        for delivery in (False, True)
        if names.SEVERITY[verdict(facts, "low_carb", delivery).verdict]
        > names.SEVERITY[verdict(facts, "keto", delivery).verdict]
    ]
    assert stricter == []


def test_low_carb_is_never_stricter_than_keto_on_the_table() -> None:
    for row in TABLE:
        facts = parse(row.record())
        for delivery in (False, True):
            low = verdict(facts, "low_carb", delivery).verdict
            keto = verdict(facts, "keto", delivery).verdict
            assert names.SEVERITY[low] <= names.SEVERITY[keto], row.gloss


def test_without_the_carb_rules_low_carb_could_be_stricter() -> None:
    # The proof above leans on the validator: a record it refuses breaks it.
    steak = _loose("dish", frozenset({"keto_core"}), frozenset(), CarbLoad.HIGH)
    assert record.carb_consistency(steak) != []
    assert _answer(steak, "keto")[0] == "suitable"
    assert _answer(steak, "low_carb")[0] == "notSuitable"


def test_low_carb_is_looser_than_keto_where_the_research_says_so() -> None:
    schnitzel = _facts(carb="keto_core coated")
    hummus = _facts(carb="carb_body", legumes="core")
    for dish in (schnitzel, hummus):
        assert _answer(dish, "keto")[0] == "notSuitable"
        assert _answer(dish, "low_carb")[0] == "suitable"
    teriyaki = _facts(carb="keto_core sweet_or_starch_cooked_in", added_sugar="core")
    assert _answer(teriyaki, "keto")[0] == "notSuitable"
    assert _answer(teriyaki, "low_carb")[0] == "notSuitable"


# --- High protein ------------------------------------------------------------------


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
    # Vegan avoids meat, fish_seafood, egg, dairy, honey and gelatin only.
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
        # Keton's tree refuses a carb body, so a core sweetener is valid here.
        answer = verdict(_facts(carb="carb_body", **roles), profile)
        refused = answer.verdict is Verdict.NOT_SUITABLE
        widened = {Group(name) for name in roles}
        assert refused == bool(widened & avoided), (profile, group)


@pytest.mark.parametrize("role", ["core", "removable", "possible"])
def test_gelatin_is_avoided_by_vegetarian_and_vegan_only(role: str) -> None:
    dessert = _facts(gelatin=role)
    avoiding = {
        p for p in AVOID_SETS if verdict(dessert, p).verdict is not Verdict.SUITABLE
    }
    assert avoiding == {Profile.VEGETARIAN, Profile.VEGAN}


def test_a_pescatarian_avoids_gelatin_the_menu_says_is_from_beef() -> None:
    # The record sets meat beside gelatin when the words name the animal.
    dessert = _facts(gelatin="core", meat="core")
    assert _answer(dessert, "pescatarian") == ("notSuitable", "X1", ("meat",))


def test_shellfish_is_its_own_preference_and_a_pescatarian_eats_it() -> None:
    mussels = _facts(fish_seafood="core", shellfish="core")
    salmon = _facts(fish_seafood="core")
    assert _answer(mussels, "no_shellfish") == ("notSuitable", "X1", ("shellfish",))
    assert _answer(salmon, "no_shellfish")[0] == "suitable"
    assert _answer(mussels, "pescatarian")[0] == "suitable"
    both = combined_verdict(mussels, ["pescatarian", "no_shellfish"])
    assert (both.verdict, both.profile) == (
        Verdict.NOT_SUITABLE,
        Profile.NO_SHELLFISH,
    )


# --- Dairy and added sugar by their kind -------------------------------------


@pytest.mark.parametrize(
    ("role", "kind", "code", "notes"),
    [
        ("core", "other", "X1", []),
        ("removable", "other", "M1", []),
        ("possible", "other", "M2", []),
        ("core", "low_lactose", "X1", []),
        ("core", "butter", "S0", ["paleo_butter"]),
        ("removable", "butter", "S0", ["paleo_butter"]),
        ("possible", "butter", "S0", ["paleo_butter"]),
        ("core", "clarified", "S0", []),
        ("possible", "clarified", "S0", []),
    ],
)
def test_paleo_refuses_only_dairy_that_is_not_butter_or_ghee(
    role: str, kind: str, code: str, notes: list[str]
) -> None:
    facts = _facts(dairy=role, kind=kind)
    answer = verdict(facts, "paleo")
    assert (answer.rule, answer.verdict) == (code, verdict_of(code))
    assert list(answer.notes) == notes
    avoided = Group.DAIRY in avoid_set(facts, Profile.PALEO)
    assert avoided == (kind in {"low_lactose", "other"})


@pytest.mark.parametrize(
    ("role", "kind", "code", "notes"),
    [
        ("core", "other", "X1", []),
        ("removable", "other", "M1", []),
        ("possible", "other", "M2", []),
        ("core", "low_lactose", "S0", ["low_lactose"]),
        ("removable", "low_lactose", "S0", ["low_lactose"]),
        ("possible", "low_lactose", "S0", []),
        ("core", "butter", "S0", []),
        ("core", "clarified", "S0", []),
    ],
)
def test_lactose_free_refuses_only_dairy_that_holds_lactose(
    role: str, kind: str, code: str, notes: list[str]
) -> None:
    answer = verdict(_facts(dairy=role, kind=kind), "lactose_free")
    assert (answer.rule, answer.verdict) == (code, verdict_of(code))
    assert list(answer.notes) == notes


@pytest.mark.parametrize("words", ["חלב ללא לקטוז", "Lactose-free milk"])
def test_dairy_the_menu_calls_lactose_free_needs_no_note(words: str) -> None:
    facts = _facts(dairy="core", kind="low_lactose", evidence={"dairy": words})
    answer = verdict(facts, "lactose_free")
    assert (answer.rule, answer.notes) == ("S0", ())


def test_lactose_free_is_never_stricter_than_dairy_free() -> None:
    for row in TABLE:
        facts = parse(row.record())
        for delivery in (False, True):
            lactose = verdict(facts, "lactose_free", delivery).verdict
            dairy = verdict(facts, "dairy_free", delivery).verdict
            assert names.SEVERITY[lactose] <= names.SEVERITY[dairy], row.gloss


def test_only_paleo_accepts_syrup_and_it_says_so() -> None:
    silan = _facts(
        carb="keto_core sweet_or_starch_cooked_in", added_sugar="core", sugar="syrup"
    )
    sugar = _facts(carb="keto_core sweet_or_starch_cooked_in", added_sugar="core")
    answer = verdict(silan, "paleo")
    assert (answer.rule, answer.notes) == ("S0", (Note.PALEO_SYRUP,))
    assert _answer(sugar, "paleo") == ("notSuitable", "X1", ("added_sugar",))
    for profile in ("no_added_sugar", "whole_food"):
        assert _answer(silan, profile) == ("notSuitable", "X1", ("added_sugar",))
    assert _answer(silan, "low_carb") == ("notSuitable", "LX2", ("added_sugar",))


@pytest.mark.parametrize("kind", ["clarified", "butter", "low_lactose", "other"])
def test_every_kind_of_dairy_is_dairy_for_dairy_free_and_vegan(kind: str) -> None:
    facts = _facts(dairy="core", kind=kind)
    for profile in (Profile.DAIRY_FREE, Profile.VEGAN):
        assert _answer(facts, profile) == ("notSuitable", "X1", ("dairy",))
        assert avoid_set(facts, profile) == AVOID_SETS[profile]


def test_paleo_no_longer_refuses_processed_meat_or_honey() -> None:
    sausage = _facts(meat="core", processed_meat="core")
    glazed = _facts(carb="keto_core sweet_or_starch_cooked_in", honey="core")
    for facts, note in ((sausage, "paleo_processed_meat"), (glazed, "paleo_honey")):
        answer = verdict(facts, "paleo")
        assert (answer.verdict, answer.rule) == (Verdict.SUITABLE, "S0")
        assert list(answer.notes) == [note]


# --- The notes ---------------------------------------------------------------------


def test_the_notes_in_their_order() -> None:
    assert [note.value for note in Note] == [
        "low_carb_legumes",
        "dairy_cooking_fat",
        "paleo_butter",
        "paleo_honey",
        "paleo_syrup",
        "paleo_processed_meat",
        "paleo_potato",
        "low_lactose",
    ]


def test_only_paleo_speaks_of_a_potato_and_it_changes_no_verdict() -> None:
    record = _record(gluten="possible")
    plain, potato = parse(record), parse({**record, "potato": True})
    for profile in Profile:
        with_note = verdict(potato, profile)
        assert replace(with_note, notes=()) == replace(
            verdict(plain, profile), notes=()
        )
        assert ("paleo_potato" in with_note.notes) is (profile is Profile.PALEO)
    refused = parse({**_record(grains="core"), "potato": True})
    assert verdict(refused, "paleo").notes == ()


@pytest.mark.parametrize(
    ("role", "kind", "notes"),
    [
        ("possible", "butter", ["dairy_cooking_fat"]),
        ("removable", "butter", ["dairy_cooking_fat"]),
        ("possible", "clarified", ["dairy_cooking_fat"]),
        ("possible", "other", []),
        ("removable", "other", []),
        ("core", "butter", []),
    ],
)
def test_dairy_free_says_when_the_dairy_is_a_cooking_fat(
    role: str, kind: str, notes: list[str]
) -> None:
    answer = verdict(_facts(dairy=role, kind=kind), "dairy_free")
    assert list(answer.notes) == notes


@pytest.mark.parametrize(
    ("carb", "role", "notes"),
    [
        ("carb_body", "core", ["low_carb_legumes"]),
        ("keto_core", "core", []),
        ("carb_body", "removable", []),
        ("carb_body", "possible", []),
    ],
)
def test_low_carb_says_when_a_moderate_dish_is_a_legume_dish(
    carb: str, role: str, notes: list[str]
) -> None:
    answer = verdict(_facts(carb=carb, legumes=role), "low_carb")
    assert answer.verdict is Verdict.SUITABLE
    assert list(answer.notes) == notes


def test_a_refused_dish_has_no_notes() -> None:
    for row in TABLE:
        facts = parse(row.record())
        for profile in Profile:
            for delivery in (False, True):
                answer = verdict(facts, profile, delivery)
                if answer.verdict in {Verdict.NOT_SUITABLE, Verdict.NOT_A_DISH}:
                    assert answer.notes == (), (row.gloss, profile)


def test_a_note_never_changes_a_verdict() -> None:
    # Butter and ghee differ only in a note, for every profile but none's verdict.
    for role in ("core", "removable", "possible"):
        butter = _facts(dairy=role, kind="butter")
        ghee = _facts(dairy=role, kind="clarified")
        for profile in Profile:
            assert verdict(butter, profile).rule == verdict(ghee, profile).rule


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
    glazed = _facts(carb="keto_core sweet_or_starch_cooked_in", honey="core")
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
    assert _answer(plate, "low_carb", delivery=True) == ("notSuitable", "LX3", ())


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


def test_combining_gathers_the_notes_of_every_chosen_profile() -> None:
    steak = _facts(
        protein="high",
        dairy="possible",
        kind="butter",
        meat="core",
        processed_meat="possible",
    )
    answer = combined_verdict(steak, ["paleo", "dairy_free", "high_protein"])
    assert (answer.verdict, answer.rule, answer.profile) == (
        Verdict.MODIFIABLE,
        "M2",
        Profile.DAIRY_FREE,
    )
    assert answer.notes == (
        Note.DAIRY_COOKING_FAT,
        Note.PALEO_BUTTER,
        Note.PALEO_PROCESSED_MEAT,
    )
    refused = combined_verdict(steak, ["paleo", "vegan"])
    assert (refused.verdict, refused.notes) == (Verdict.NOT_SUITABLE, ())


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


def _kinds(facts: DishFacts, profile: str) -> list[str]:
    return [a.kind for a in waiter_actions(facts, verdict(facts, profile))]


def test_what_a_vague_dish_does_state_is_said_before_the_question() -> None:
    chips = _facts(carb="missing_info fixed_carb_side", load="unknown")
    assert _answer(chips, "low_carb") == ("modifiable", "LM3", ())
    assert _answer(chips, "low_carb", delivery=True) == ("modifiable", "LM3", ())
    assert _kinds(chips, "low_carb") == ["swap_side", "ask_contents"]

    sauce = _facts(
        carb="missing_info sweet_sauce_separable",
        added_sugar="removable",
        dairy="removable",
    )
    assert _answer(sauce, "low_carb") == ("modifiable", "LM3", ("added_sugar",))
    assert _kinds(sauce, "low_carb") == ["without", "ask_contents"]
    assert _answer(sauce, "dairy_free") == ("modifiable", "M1", ("dairy",))
    assert _kinds(sauce, "dairy_free") == ["without", "ask_contents"]

    maybe = _facts(carb="missing_info", meat="possible")
    assert _kinds(maybe, "vegan") == ["ask", "ask_contents"]


# --- A group that is written and may also hide elsewhere (D78) -------------


def test_a_pita_can_go_and_the_flour_in_the_mix_is_asked_about() -> None:
    pita = _record(evidence={"gluten": "פיתה"}, gluten="removable", grains="removable")
    facts = parse({**pita, "also_possible": ["gluten"]})
    assert _answer(facts, "gluten_free") == ("modifiable", "M1", ("gluten",))
    assert waiter_actions(facts, verdict(facts, "gluten_free")) == (
        WaiterAction("without", Group.GLUTEN, "פיתה"),
        WaiterAction("ask", Group.GLUTEN, ""),
    )
    assert _answer(facts, "gluten_free", delivery=True)[1] == "X2"
    assert _kinds(facts, "paleo") == ["without"]


def test_a_kind_a_profile_accepts_does_not_hide_the_one_it_avoids() -> None:
    # Mozzarella on a lasagne, and milk in its white sauce.
    lasagne = parse(
        {
            **_record(dairy="core", kind="low_lactose", evidence={"dairy": "מוצרלה"}),
            "also_possible": ["dairy"],
            "also_dairy_kind": "other",
        }
    )
    assert _answer(lasagne, "lactose_free") == ("modifiable", "M2", ("dairy",))
    assert waiter_actions(lasagne, verdict(lasagne, "lactose_free")) == (
        WaiterAction("ask", Group.DAIRY, ""),
    )
    assert _answer(lasagne, "dairy_free")[1] == "X1"


def test_a_hidden_kind_a_profile_accepts_is_not_asked_about() -> None:
    record = {
        **_record(dairy="removable", kind="other"),
        "also_possible": ["dairy"],
        "also_dairy_kind": "butter",
    }
    facts = parse(record)
    assert _kinds(facts, "lactose_free") == ["without"]
    assert _kinds(facts, "dairy_free") == ["without", "ask"]


def test_a_hidden_dairy_of_no_named_kind_is_the_heaviest() -> None:
    record = {**_record(dairy="core", kind="butter"), "also_possible": ["dairy"]}
    assert parse(record).also_dairy_kind == "other"
    assert _answer(parse(record), "lactose_free")[1] == "M2"


@pytest.mark.parametrize(
    ("extra", "error"),
    [
        ({"also_possible": "gluten"}, "also_possible: not a list"),
        ({"also_possible": ["beef"]}, "also_possible: unknown name 'beef'"),
        (
            {"also_possible": ["egg"]},
            "also_possible.egg: the group is not written in the dish",
        ),
        (
            {"also_dairy_kind": "other"},
            "also_dairy_kind: given exactly when dairy may also hide",
        ),
        ({"potato": "yes"}, "potato: not true or false"),
    ],
)
def test_what_the_server_adds_is_checked_too(extra: dict[str, Any], error: str) -> None:
    assert validate({**_record(dairy="removable"), **extra}) == [error]


def test_low_carb_names_the_sugar_and_then_each_starch() -> None:
    facts = _facts(
        carb="keto_core in_bread carb_choice carb_base_or_topping",
        evidence={"added_sugar": "רוטב ברביקיו", "honey": "דבש"},
        options="honey",
        honey="removable",
        added_sugar="removable",
    )
    assert waiter_actions(facts, verdict(facts, "low_carb")) == (
        WaiterAction("choose", Group.HONEY, "דבש"),
        WaiterAction("without", Group.ADDED_SUGAR, "רוטב ברביקיו"),
        WaiterAction("without_bread", None, ""),
        WaiterAction("swap_side", None, ""),
        WaiterAction("without_topping", None, ""),
    )


@pytest.mark.parametrize(
    ("carb", "kinds"),
    [
        ("keto_core in_bread", ["without_bread"]),
        ("keto_core fixed_carb_side", ["swap_side"]),
        ("keto_core carb_choice", ["swap_side"]),
        ("keto_core fixed_carb_side carb_choice", ["swap_side"]),
        ("keto_core carb_base_or_topping", ["without_topping"]),
        ("missing_info", ["ask_contents"]),
    ],
)
def test_low_carb_has_one_action_per_kind_of_starch(
    carb: str, kinds: list[str]
) -> None:
    facts = _facts(carb=carb)
    actions = waiter_actions(facts, verdict(facts, "low_carb"))
    assert [action.kind for action in actions] == kinds


def test_an_unknown_carb_load_asks_what_the_dish_contains() -> None:
    facts = _facts(carb="keto_core", flags="check_binder", load="unknown")
    assert waiter_actions(facts, verdict(facts, "low_carb")) == (
        WaiterAction("ask_contents", None, ""),
    )


@pytest.mark.parametrize(
    ("profile", "carb", "roles"),
    [
        ("vegan", "keto_core in_bread", {}),
        ("vegan", "keto_core in_bread", {"meat": "core"}),
        ("keto", "keto_core in_bread", {"gluten": "removable", "grains": "removable"}),
        ("low_carb", "keto_core", {"gluten": "possible", "grains": "possible"}),
        ("low_carb", "carb_body", {"load": "high"}),
        ("high_protein", "keto_core in_bread", {}),
    ],
)
def test_no_action_for_any_other_answer(
    profile: str, carb: str, roles: dict[str, str]
) -> None:
    facts = _facts(protein="medium", carb=carb, **roles)
    assert waiter_actions(facts, verdict(facts, profile)) == ()


def test_delivery_has_no_action_for_a_refused_dish() -> None:
    facts = _facts(dairy="removable")
    assert waiter_actions(facts, verdict(facts, "dairy_free", delivery=True)) == ()
    plate = _facts(carb="keto_core fixed_carb_side")
    assert waiter_actions(plate, verdict(plate, "low_carb", delivery=True)) == ()
