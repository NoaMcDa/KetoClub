"""The parity fixture of the diet rules on the phone (D64).

``lib/utils/diet_rules.dart``, ``lib/models/dish_facts.dart`` and
``lib/models/keton_tree.dart`` are ports of :mod:`app.facts.profiles`,
:mod:`app.facts.record` and :func:`app.model.decision.derive`, and Python is
the source of truth. This module writes what Python answers to
``test/fixtures/diet/diet_rules.json``;
``test/utils/diet_rules_parity_test.dart`` replays it, and
:func:`test_the_committed_fixture_is_fresh` fails when the file no longer
says what the code does. From ``backend/``, this rewrites it::

    uv run python -m tests.test_diet_rules_fixture

What the file holds:

* ``names``: every enum's names on the wire, in order;
* ``verdicts``: the verdict each rule code stands for;
* ``combinations``: the preferences chosen together that the rows answer;
* ``tree``: Keton's tree and its consistency rules over **every**
  combination of the twelve facts;
* ``dishes``: the ninety-six dishes of the unit table;
* ``edges`` and ``generated``: records at the edge of the validator, and
  seeded random ones, all valid;
* ``invalid``: records the validator refuses, each with its reasons. A break
  in the keys the server adds (:data:`~app.facts.record.SERVER_KEYS`) is not
  among them: the phone skips what it does not know there.

A row's answer is its rule code alone, or ``[code, groups, notes, actions]``
when it has any of the three; an action is ``kind:group:evidence``. In
``delivery`` an answer equal to the restaurant's is ``null``. A combined
answer is ``[combination, restaurant, delivery]``, each of the last
two ``[code, profile, groups, notes]``. ``onlyBread`` names the profiles that
refuse the dish for its bread alone, and is left out when there are none.
"""

import json
import sys
from collections import Counter
from collections.abc import Iterable, Mapping
from functools import cache
from pathlib import Path
from random import Random
from typing import Any, Final

from app.facts.names import (
    SUBSETS,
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
from app.facts.profiles import (
    STARCH_ACTIONS,
    CombinedVerdict,
    combined_verdict,
    only_the_bread,
    verdict,
    waiter_actions,
)
from app.facts.record import OPTIONAL_KEYS, REQUIRED_KEYS, DishFacts, parse, validate
from app.model.decision import (
    FACTS,
    FLAGS,
    ITEM_TYPES,
    RULES_DELIVERY,
    consistency,
    derive,
)
from tests.test_diet_profiles_table import ALL_CODES, TABLE, verdict_of

FIXTURE = (
    Path(__file__).resolve().parents[2] / "test" / "fixtures" / "diet"
) / "diet_rules.json"

SCHEMA_VERSION: Final = 3
"""The version of the fact record (``dish_facts.schema.json``)."""

COMBINATIONS: Final[tuple[tuple[str, ...], ...]] = (
    # Every preference alone, then pairs and more, never in the app's order
    # alone: the answer must not depend on the order they were chosen in.
    *((profile.value,) for profile in Profile),
    ("low_carb", "keto"),
    ("high_protein", "keto"),
    ("high_protein", "low_carb"),
    ("vegan", "high_protein"),
    ("gluten_free", "dairy_free"),
    ("no_shellfish", "pescatarian"),
    ("vegan", "vegetarian", "pescatarian"),
    ("paleo", "dairy_free", "high_protein"),
    ("whole_food", "no_added_sugar"),
    ("lactose_free", "keto", "no_shellfish"),
    ("paleo", "low_carb"),
    ("paleo", "lactose_free", "gluten_free", "no_added_sugar"),
    tuple(profile.value for profile in reversed(Profile)),
)

SEED: Final = 20261222
GENERATED: Final = 1000
"""How many random valid records the file holds."""
MOST_PER_SHAPE: Final = 30
"""The most random records that get the same keto and low-carb codes, so a
common shape does not crowd out the rare ones."""
MOST_PER_REASON: Final = 12
"""The most random refused records with the same reason."""


# --- The answers -------------------------------------------------------------


def _answer(facts: DishFacts, profile: Profile, delivery: bool) -> object:
    answer = verdict(facts, profile, delivery)
    assert answer.verdict is verdict_of(answer.rule)
    actions = [
        f"{action.kind}:{action.group or ''}:{action.evidence}"
        for action in waiter_actions(facts, answer)
    ]
    if not (answer.groups or answer.notes or actions):
        return answer.rule
    return [answer.rule, list(answer.groups), list(answer.notes), actions]


def _combined(answer: CombinedVerdict) -> list[object]:
    assert answer.verdict is verdict_of(answer.rule)
    return [answer.rule, answer.profile, list(answer.groups), list(answer.notes)]


def _row(record: Mapping[str, Any], combinations: Iterable[int]) -> dict[str, Any]:
    facts = parse(record)
    restaurant = [_answer(facts, profile, False) for profile in Profile]
    delivery = [_answer(facts, profile, True) for profile in Profile]
    bread = [p for p in Profile if only_the_bread(facts, verdict(facts, p))]
    return {
        "record": record,
        **({"onlyBread": bread} if bread else {}),
        "restaurant": restaurant,
        "delivery": [
            None if there == here else there
            for there, here in zip(delivery, restaurant, strict=True)
        ],
        "combined": [
            [
                index,
                _combined(combined_verdict(facts, COMBINATIONS[index], False)),
                _combined(combined_verdict(facts, COMBINATIONS[index], True)),
            ]
            for index in combinations
        ],
    }


def _combination(chosen: tuple[str, ...]) -> dict[str, list[str]]:
    """Which answers a combined verdict carries: the same for every dish."""
    answer = combined_verdict(parse(TABLE[0].record()), chosen)
    return {
        "profiles": list(chosen),
        "byProfile": [a.profile.value for a in answer.by_profile],
        "goals": [a.profile.value for a in answer.goals],
    }


# --- Keton's tree, exhaustively ------------------------------------------------


def _tree() -> dict[str, Any]:
    """Keton's tree over every combination of facts.

    Each string has 4,096 characters. Character ``n`` answers the
    combination in which ``FACTS[j]`` is true when bit ``j`` of ``n`` is
    set: in ``rules`` it is the position of the code in ``codes`` as a
    letter from ``A``, in ``agrees`` it is ``1`` when no rule is broken.
    """
    combinations = [
        frozenset(fact for j, fact in enumerate(FACTS) if mask >> j & 1)
        for mask in range(1 << len(FACTS))
    ]
    letter = {code: chr(ord("A") + i) for i, code in enumerate(RULES_DELIVERY)}
    flag_sets = ([], ["check_coating"])
    return {
        "codes": list(RULES_DELIVERY),
        "rules": [
            {
                "item_type": item_type,
                "carb_flags": flags,
                "delivery": delivery,
                "answers": "".join(
                    letter[derive(item_type, facts, flags, delivery)[1]]
                    for facts in combinations
                ),
            }
            for item_type in ITEM_TYPES
            for flags in flag_sets
            for delivery in (False, True)
        ],
        "agrees": [
            {
                "item_type": item_type,
                "carb_flags": flags,
                "answers": "".join(
                    "0" if consistency(item_type, facts, flags) else "1"
                    for facts in combinations
                ),
            }
            for item_type in ITEM_TYPES
            for flags in flag_sets
        ],
    }


# --- Generated records -----------------------------------------------------------


def _pick(rng: Random, weights: Mapping[str, float]) -> str:
    """One key by weight. Only :meth:`Random.random` is used here: it is the
    one method Python promises to keep the same for a seed."""
    point = rng.random() * sum(weights.values())
    for name, weight in weights.items():
        point -= weight
        if point < 0:
            return name
    return next(reversed(weights))


_ROLES: Final = {"none": 5.0, "possible": 1.0, "removable": 1.6, "core": 1.2}
_WRITTEN: Final = ("removable", "core")
_FACT_ODDS: Final = {
    "keto_core": 0.5,
    "missing_info": 0.1,
    "keto_option_exists": 0.3,
    "adjustable_drink": 0.25,
}


def _random_record(rng: Random) -> dict[str, Any]:
    """A record in the schema's shape that is often, not always, valid."""
    item_type = _pick(rng, {"dish": 5, "dip": 2, "drink": 2, "deal": 2})
    groups = {group.value: _pick(rng, _ROLES) for group in Group}
    rank = {role.value: i for i, role in enumerate(Role)}
    for narrow, wide in SUBSETS:
        if rank[groups[narrow]] > rank[groups[wide]] and rng.random() < 0.97:
            groups[wide] = groups[narrow]
    kinds: dict[str, str] = {}
    for key, group, names in (
        ("dairy_kind", Group.DAIRY, list(DairyKind)),
        ("sugar_kind", Group.ADDED_SUGAR, list(SugarKind)),
    ):
        given = (groups[group] != "none") == (rng.random() < 0.98)
        kinds[key] = _pick(rng, {n.value: 1 for n in names[1:]}) if given else "none"
    loads = {"trace": 2.0, "moderate": 2.0, "high": 1.0, "unknown": 1.0}
    record: dict[str, Any] = {
        "item_type": item_type,
        "groups": groups,
        "evidence": {
            name: f"מ{i}"
            for i, (name, role) in enumerate(groups.items())
            if rng.random() < (0.002 if role == "none" else 0.3)
        },
        "option_exists": [
            name
            for name, role in groups.items()
            if rng.random() < (0.4 if role == "removable" else 0.002)
        ],
        **kinds,
        "protein_level": _pick(rng, {level.value: 1 for level in ProteinLevel}),
        "carb_load": _pick(rng, loads),
        "carb_facts": [f for f in FACTS if rng.random() < _FACT_ODDS.get(f, 0.16)],
        "carb_flags": [f for f in FLAGS if rng.random() < 0.12],
    }
    # What the server adds (D78): seldom on a dish that says nothing of it.
    written = [name for name, role in groups.items() if role in _WRITTEN]
    also = [name for name in written if rng.random() < 0.15]
    if also:
        record["also_possible"] = also
    if "dairy" in also:
        names = [kind.value for kind in DairyKind][1:]
        record["also_dairy_kind"] = _pick(rng, dict.fromkeys(names, 1))
    if rng.random() < 0.15:
        record["potato"] = True
    # And what it says of the bread and of the menu's mark (D80).
    if "in_bread" in record["carb_facts"] and rng.random() < 0.6:
        built_in = (
            groups["grains"] == "core" and "keto_core" not in record["carb_facts"]
        )
        record["bread"] = (Bread.IS_THE_DISH if built_in else Bread.ASK_FOR_PLATE).value
    if "missing_info" in record["carb_facts"] and rng.random() < 0.5:
        absent = [name for name, role in groups.items() if role == "none"]
        record["ruled_out"] = [name for name in absent if rng.random() < 0.9]
    # An optional key that says nothing may be left out.
    for key in OPTIONAL_KEYS:
        if record[key] in ({}, [], "none") and rng.random() < 0.3:
            del record[key]
    return record


@cache
def _generated() -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Random records: :data:`GENERATED` valid ones, and those that break
    exactly one rule, each kept only while its kind is still rare."""
    rng = Random(SEED)
    valid: list[dict[str, Any]] = []
    refused: list[dict[str, Any]] = []
    shapes: Counter[tuple[str, ...]] = Counter()
    reasons: Counter[str] = Counter()
    while len(valid) < GENERATED:
        record = _random_record(rng)
        errors = validate(record)
        if len(errors) == 1 and reasons[errors[0]] < MOST_PER_REASON:
            reasons[errors[0]] += 1
            refused.append(record)
        if errors:
            continue
        facts = parse(record)
        shape = tuple(
            verdict(facts, profile, delivery).rule
            for profile in (Profile.KETO, Profile.LOW_CARB)
            for delivery in (False, True)
        )
        if shapes[shape] < MOST_PER_SHAPE:
            shapes[shape] += 1
            valid.append(record)
    return valid, refused


# --- Records at the edge of the validator --------------------------------------


def _base(**changes: Any) -> dict[str, Any]:
    """A plain salad with cheese, changed."""
    record = {
        "item_type": "dish",
        "groups": {g.value: "removable" if g is Group.DAIRY else "none" for g in Group},
        "evidence": {"dairy": "גבינה"},
        "option_exists": ["dairy"],
        "dairy_kind": "other",
        "sugar_kind": "none",
        "protein_level": "medium",
        "carb_load": "trace",
        "carb_facts": ["keto_core"],
        "carb_flags": ["small_portion"],
    }
    return {**record, **changes}


def _bare(*missing: str) -> dict[str, Any]:
    """A plain salad with nothing in it, and some keys left out."""
    empty = _base(
        groups={group.value: "none" for group in Group},
        evidence={},
        option_exists=[],
        dairy_kind="none",
    )
    return {key: value for key, value in empty.items() if key not in missing}


def _roles(**roles: str) -> dict[str, str]:
    return {**_base()["groups"], **roles}


def _edges() -> list[dict[str, Any]]:
    """Valid records a port could wrongly refuse."""
    return [
        _bare(*OPTIONAL_KEYS),
        _bare("evidence"),
        # Sixty characters are sixty, however many code units they take.
        *(_base(evidence={"dairy": c * 60}) for c in "aג🧀"),
        # Python's strip does not call these three characters blank.
        *(_base(evidence={"dairy": c}) for c in "\ufeff\u200b\u180e"),
        _base(evidence={"dairy": "\n גבינה \t"}),
        # The server's own keys, saying nothing and saying something.
        _base(also_possible=[], also_dairy_kind="none", potato=False),
        _base(bread="none", ruled_out=[]),
        _base(also_possible=["dairy"], also_dairy_kind="butter", potato=True),
        # The order of a list means nothing.
        _base(carb_facts=["keto_option_exists", "carb_choice", "keto_core"]),
        {
            **_bare(),
            "item_type": "not_a_dish",
            "protein_level": "unknown",
            "carb_load": "unknown",
            "carb_facts": [],
            "carb_flags": [],
        },
    ]


_WRONG: Final[tuple[object, ...]] = (None, 3, True, "lots", "", [], {}, ["dairy"])


def _shape_breaks() -> list[dict[str, Any]]:
    """Records the schema refuses, and the blank evidence of every kind."""
    keys = (*REQUIRED_KEYS, *OPTIONAL_KEYS)
    candidates = [
        *(_bare(key) for key in REQUIRED_KEYS),
        *(_base(**{key: value}) for key in keys for value in _WRONG),
        _base(calories=450),
        _base(ingredient_flags=[]),
        *(
            _base(groups={g: r for g, r in _roles().items() if g != group.value})
            for group in Group
        ),
        _base(groups=_roles(alcohol="core")),
        *(
            _base(groups=_roles(egg=role))
            for role in (None, 1, "maybe", "Core", ["core"])
        ),
        *(_base(evidence={"dairy": words}) for words in (None, 7, ["גבינה"], "")),
        *(_base(evidence={"dairy": c * 61}) for c in "aג🧀"),
        _base(evidence={"alcohol": "יין"}),
        *(
            _base(evidence={"dairy": chr(c)})
            for c in range(0x10000)
            if chr(c).isspace()
        ),
        _base(evidence={"dairy": " \t\u3000"}),
        _base(evidence={"dairy": "גבינה", "egg": "ביצה"}),
        _base(option_exists=["dairy", "dairy"]),
        _base(option_exists=["dairy", "alcohol"]),
        _base(option_exists=["dairy", "egg"]),
        _base(carb_facts=["keto_core", "keto_core"]),
        _base(carb_facts=["keto_core", "sugary"]),
        _base(carb_facts=["keto_core", None]),
        _base(carb_flags=["check_oil"]),
        _base(carb_flags=["small_portion", "small_portion"]),
        *(_base(item_type=item_type) for item_type in ("snack", "Dish", "not_a_dish")),
    ]
    return [record for record in candidates if validate(record)]


# --- The file --------------------------------------------------------------------


def _document() -> dict[str, Any]:
    valid, refused = _generated()
    count = len(COMBINATIONS)
    return {
        "note": (
            "Generated from backend/app/facts by backend/tests/"
            "test_diet_rules_fixture.py, do not edit. Every dish is invented."
        ),
        "schemaVersion": SCHEMA_VERSION,
        "names": {
            "item_type": list(ITEM_TYPES),
            "group": list(Group),
            "role": list(Role),
            "protein_level": list(ProteinLevel),
            "carb_load": list(CarbLoad),
            "dairy_kind": list(DairyKind),
            "sugar_kind": list(SugarKind),
            "bread": list(Bread),
            "carb_facts": list(FACTS),
            "carb_flags": list(FLAGS),
            "profile": list(Profile),
            "verdict": list(Verdict),
            "note": list(Note),
            "action": [
                "without",
                "choose",
                "ask",
                "ask_contents",
                "ask_for_plate",
                *(kind for kind, _ in STARCH_ACTIONS),
            ],
        },
        "verdicts": {code: verdict_of(code) for code in sorted(ALL_CODES)},
        "combinations": [_combination(chosen) for chosen in COMBINATIONS],
        "tree": _tree(),
        "dishes": [
            {"dish": row.gloss, **_row(row.record(), range(count))} for row in TABLE
        ],
        "edges": [_row(record, [0]) for record in _edges()],
        "generated": [_row(record, [i % count]) for i, record in enumerate(valid)],
        "invalid": [
            {"why": "; ".join(validate(record)), "record": record}
            for record in [*_shape_breaks(), *refused]
        ],
    }


def _compact(value: object) -> str:
    """One line of JSON: Hebrew as it is, but nothing invisible."""
    text = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    return "".join(
        c if c.isprintable() else json.dumps(c, ensure_ascii=True)[1:-1] for c in text
    )


def render() -> str:
    """The file's text: one row a line, so that a change reads in a diff."""
    parts = []
    for key, value in _document().items():
        if isinstance(value, list):
            rows = ",\n".join(_compact(row) for row in value)
            parts.append(f'"{key}":[\n{rows}\n]')
        else:
            parts.append(f'"{key}":{_compact(value)}')
    return "{\n" + ",\n".join(parts) + "\n}\n"


# --- The tests -------------------------------------------------------------------


def test_the_committed_fixture_is_fresh() -> None:
    fresh = render() == FIXTURE.read_text(encoding="utf-8")
    assert fresh, "run: uv run python -m tests.test_diet_rules_fixture"


def test_the_fixture_reads_back_as_what_was_written() -> None:
    assert json.loads(render()) == json.loads(json.dumps(_document()))


def test_the_generated_records_reach_every_rule_code_and_note() -> None:
    codes: Counter[str] = Counter()
    notes: set[Note] = set()
    valid, _ = _generated()
    for record in valid:
        facts = parse(record)
        for profile in Profile:
            for delivery in (False, True):
                answer = verdict(facts, profile, delivery)
                codes[answer.rule] += 1
                notes |= set(answer.notes)
    # N1 alone is the edges': there is only one record that is not a dish.
    assert {code for code, seen in codes.items() if seen >= 10} == ALL_CODES - {"N1"}
    assert notes == set(Note)


def test_the_refused_records_break_every_kind_of_rule() -> None:
    reasons = " ".join(error for r in _generated()[1] for error in validate(r))
    for wanted in (
        "carb_load: carb_body needs moderate or high",
        "carb_load: coated needs moderate or high",
        "carb_load: high on a dish",
        "carb_load: unknown on a dish",
        "sweetener: core",
        "sweetener: removable",
        "sweet_sauce_separable with no",
        "dairy_kind: missing",
        "dairy_kind: given",
        "sugar_kind: missing",
        "sugar_kind: given",
        "is stronger than",
        "the group's role is none",
        "the group's role is not removable",
        "carb_body with keto_core",
        "adjustable_drink on a non-drink",
        "in_bread on a non-dish",
        "coated with check_coating",
        "missing_info with a red fact",
    ):
        assert wanted in reasons


def main() -> None:
    """Rewrite the committed fixture."""
    FIXTURE.parent.mkdir(parents=True, exist_ok=True)
    FIXTURE.write_text(render(), encoding="utf-8", newline="\n")
    sys.stdout.write(f"wrote {FIXTURE} ({FIXTURE.stat().st_size} bytes)\n")


if __name__ == "__main__":
    main()
