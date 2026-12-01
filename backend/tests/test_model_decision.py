"""Keton's decision code (#517): the port changes no branch of the owner's trees.

The port in ``app.model.decision`` is checked against the training code it
was ported from, ``ml/tags/derive.py`` and ``ml/tags/decide.py`` (in git
since #513): the unit table is imported from there and replayed in both
modes, and the soft tree and the guard are compared on synthetic scores.
Only these tests import ``ml/tags``; the backend never does.

``fixtures/model/decision_rows.json`` holds seeded random probability rows
with ``ml/tags/decide.py::soft_tree``'s answers, so the comparison also
stands without the training code. From ``backend/``, this rewrites it::

    uv run python -m tests.test_model_decision
"""

import copy
import importlib
import itertools
import json
import math
import sys
from pathlib import Path
from types import ModuleType
from typing import Any

import numpy as np
import pytest

from app.model import decision
from app.model.decision import (
    CHECKS,
    FACTS,
    FLAGS,
    ITEM_TYPES,
    LABELS,
    ONE_CHECK,
    CardError,
    CardSettings,
    consistency,
    decide,
    derive,
    read_card,
    soft_tree,
)

_REPO = Path(__file__).resolve().parents[2]
_ML_TAGS = _REPO / "ml" / "tags"
_CARD = _ML_TAGS / "fixtures" / "model_card_example.json"
_ROWS = Path(__file__).resolve().parent / "fixtures" / "model" / "decision_rows.json"
_SEED = 517
_N_ROWS = 200


def _ml(name: str) -> ModuleType:
    """A module of ``ml/tags`` (``derive`` or ``decide``), for comparison."""
    if str(_ML_TAGS) not in sys.path:
        sys.path.insert(0, str(_ML_TAGS))
    return importlib.import_module(name)


def _card(mode: str = "restaurant") -> dict[str, Any]:
    card: dict[str, Any] = json.loads(_CARD.read_text(encoding="utf-8"))
    if mode == "delivery":
        card["mode"], card["label_set"] = "delivery", "v3"
        card["outputs"][1]["labels"].append("R7")
    return card


# ---------------------------------------------------------------- name lists


def test_the_name_lists_are_the_training_code_lists() -> None:
    derive_py = _ml("derive")
    decide_py = _ml("decide")
    assert ITEM_TYPES == derive_py.ITEM_TYPES
    assert FACTS == derive_py.FACTS
    assert FLAGS == derive_py.FLAGS
    assert CHECKS == derive_py.CHECKS
    assert list(LABELS) == decide_py.LABELS
    assert ONE_CHECK == decide_py.ONE_CHECK
    assert decision.CHECK_IDX == decide_py.CHECK_IDX
    assert np.array_equal(decision.BITS, decide_py.BITS)
    assert decision.BITS.dtype == decide_py.BITS.dtype


def test_the_rule_codes_are_the_training_code_lists() -> None:
    source = (_ML_TAGS / "train_tags.py").read_text(encoding="utf-8")
    v2 = '"v2": ["' + '", "'.join(decision.RULES_RESTAURANT) + '"]'
    assert v2 in source
    assert 'RULES["v3"] = RULES["v2"] + ["R7"]' in source
    assert decision.RULES_DELIVERY == (*decision.RULES_RESTAURANT, "R7")


# ------------------------------------------------------- derive, consistency


def test_the_unit_table_has_its_22_rows() -> None:
    assert len(_ml("derive").TABLE) == 22


@pytest.mark.parametrize("row", range(22))
def test_each_unit_table_row_derives_the_same_in_both_modes(row: int) -> None:
    _, item_type, facts, flags, v2, v3 = _ml("derive").TABLE[row]
    assert derive(item_type, facts, flags, False) == v2
    assert derive(item_type, facts, flags, True) == v3


def test_derive_and_consistency_match_the_source_on_every_combination() -> None:
    derive_py = _ml("derive")
    flag_sets: list[list[str]] = [[]] + [[f] for f in FLAGS]
    flag_sets.append(sorted(CHECKS))
    for item_type in ITEM_TYPES:
        for row in decision.BITS:
            facts = [f for f, b in zip(FACTS, row, strict=True) if b]
            for flags in flag_sets:
                for delivery in (False, True):
                    assert derive(item_type, facts, flags, delivery) == (
                        derive_py.derive(item_type, facts, flags, delivery)
                    )
                assert consistency(item_type, facts, flags) == (
                    derive_py.consistency(item_type, facts, flags)
                )


def test_consistency_names_every_rule_it_breaks() -> None:
    assert consistency("soup", ["keto_core"], []) == ["unknown item_type"]
    assert consistency("dish", ["bread"], ["check_salt"]) == [
        "unknown fact",
        "unknown flag",
    ]
    assert consistency("not_a_dish", [], ["gray_keto"]) == [
        "not_a_dish with facts or flags"
    ]
    assert consistency("dish", ["carb_body", "keto_core"], []) == [
        "carb_body with keto_core"
    ]
    assert consistency("dish", ["adjustable_drink"], []) == [
        "adjustable_drink on a non-drink"
    ]
    assert consistency("dip", ["in_bread"], []) == ["in_bread on a non-dish"]
    assert consistency("dish", ["coated"], ["check_coating"]) == [
        "coated with check_coating"
    ]
    assert consistency("dish", ["missing_info", "coated"], []) == [
        "missing_info with a red fact"
    ]
    assert consistency("dish", ["keto_core"], ["small_portion"]) == []


# ----------------------------------------------------------------- soft tree


def test_the_tables_equal_the_source_tables() -> None:
    decide_py = _ml("decide")
    for delivery in (False, True):
        out, ok = decision.tables(delivery)
        ref_out, ref_ok = decide_py.tables(delivery)
        assert np.array_equal(out, ref_out)
        assert np.array_equal(ok, ref_ok)
        assert not out.flags.writeable


@pytest.mark.parametrize("delivery", [False, True])
def test_exact_probabilities_give_derives_colour(delivery: bool) -> None:
    """Every consistent combination of facts, check flag and type, as 0/1."""
    for t, item_type in enumerate(ITEM_TYPES):
        for flags in ([], *([c] for c in sorted(CHECKS))):
            rows, expected = [], []
            for row in decision.BITS:
                facts = [f for f, b in zip(FACTS, row, strict=True) if b]
                if consistency(item_type, facts, flags):
                    continue
                rows.append(row)
                label = derive(item_type, facts, flags, delivery)[0]
                expected.append(LABELS.index(label))
            n = len(rows)
            if n == 0:
                continue
            ptype = np.zeros((n, len(ITEM_TYPES)))
            ptype[:, t] = 1.0
            pflags = np.zeros((n, len(FLAGS)))
            for f in flags:
                pflags[:, FLAGS.index(f)] = 1.0
            pfacts = np.array(rows, dtype=np.float64)
            got = soft_tree(ptype, pfacts, pflags, delivery, consistent=True)
            assert np.array_equal(got.argmax(1), np.array(expected)), (
                item_type,
                flags,
            )


def _random_rows(seed: int, n: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    rng = np.random.default_rng(seed)
    ptype = rng.dirichlet(np.full(len(ITEM_TYPES), 0.5), n)
    pfacts = rng.beta(0.4, 0.4, (n, len(FACTS)))
    pflags = rng.beta(0.4, 0.4, (n, len(FLAGS)))
    # A few rows at exactly 0 and 1, so the clipping is exercised.
    pfacts[:10] = pfacts[:10].round()
    pflags[:10] = pflags[:10].round()
    return ptype, pfacts, pflags


def _fixture_rows() -> dict[str, Any]:
    decide_py = _ml("decide")
    ptype, pfacts, pflags = _random_rows(_SEED, _N_ROWS)
    out: dict[str, Any] = {
        "note": (
            "Synthetic probability rows (numpy default_rng seed "
            f"{_SEED}) with ml/tags/decide.py::soft_tree's answers; no dish "
            "data. From backend/: uv run python -m tests.test_model_decision"
        ),
        "ptype": ptype.tolist(),
        "pfacts": pfacts.tolist(),
        "pflags": pflags.tolist(),
    }
    for mode, v3 in (("restaurant", False), ("delivery", True)):
        for key, consistent in (("soft", False), ("soft_consistent", True)):
            got = decide_py.soft_tree(ptype, pfacts, pflags, v3, consistent)
            out[f"{mode}_{key}"] = got.tolist()
    return out


def test_the_soft_tree_matches_the_committed_fixture() -> None:
    rows = json.loads(_ROWS.read_text(encoding="utf-8"))
    assert "decide.py" in rows["note"]
    ptype, pfacts, pflags = (np.array(rows[k]) for k in ("ptype", "pfacts", "pflags"))
    assert len(ptype) == _N_ROWS
    for mode, delivery in (("restaurant", False), ("delivery", True)):
        for key, consistent in (("soft", False), ("soft_consistent", True)):
            got = soft_tree(ptype, pfacts, pflags, delivery, consistent)
            expected = np.array(rows[f"{mode}_{key}"])
            assert np.abs(got - expected).max() <= 1e-6, (mode, key)


def test_the_fixture_is_what_the_source_writes_today() -> None:
    rows = json.loads(_ROWS.read_text(encoding="utf-8"))
    fresh = _fixture_rows()
    assert rows.keys() == fresh.keys()
    for key in fresh:
        if key != "note":
            assert np.allclose(rows[key], fresh[key], atol=1e-6, rtol=0), key


@pytest.mark.parametrize("delivery", [False, True])
def test_the_soft_tree_matches_the_source_on_fresh_rows(delivery: bool) -> None:
    decide_py = _ml("decide")
    ptype, pfacts, pflags = _random_rows(_SEED + 1, 300)
    for consistent in (False, True):
        got = soft_tree(ptype, pfacts, pflags, delivery, consistent)
        ref = decide_py.soft_tree(ptype, pfacts, pflags, delivery, consistent)
        assert np.abs(got - ref).max() <= 1e-6


# --------------------------------------------------------------- card reader


@pytest.mark.parametrize("mode", ["restaurant", "delivery"])
def test_a_good_card_is_read(mode: str) -> None:
    card = _card(mode)
    s = read_card(card)
    assert s.mode == mode
    assert s.delivery is (mode == "delivery")
    assert s.label_set == {"restaurant": "v2", "delivery": "v3"}[mode]
    assert s.temperature == card["temperature"]
    assert s.green_threshold == card["green_threshold"]
    assert s.fact_thresholds == tuple(card["thresholds"][f] for f in FACTS)
    assert s.flag_thresholds == tuple(card["thresholds"][f] for f in FLAGS)
    assert len(s.fact_thresholds) + len(s.flag_thresholds) == 17
    for output in card["outputs"]:
        assert s.head_labels(output["name"]) == tuple(output["labels"])
    assert len(s.rule_labels) == {"restaurant": 16, "delivery": 17}[mode]


def _broken(change: str) -> dict[str, Any]:
    card = _card()
    heads = {o["name"]: o for o in card["outputs"]}
    if change == "fact name":
        heads["facts"]["labels"][2] = "fried"
    elif change == "flag name":
        heads["flags"]["labels"][0] = "check_glue"
    elif change == "type name":
        heads["type"]["labels"][1] = "sauce"
    elif change == "colour label":
        heads["colour"]["labels"][0] = "green"
    elif change == "rule code":
        heads["rule"]["labels"][0] = "G0"
    elif change == "reordered facts":
        labels = heads["facts"]["labels"]
        labels[0], labels[1] = labels[1], labels[0]
    elif change == "reordered colours":
        heads["colour"]["labels"].reverse()
    elif change == "R7 in restaurant mode":
        heads["rule"]["labels"].append("R7")
    elif change == "labels not a list":
        heads["type"]["labels"] = None
    elif change == "reordered heads":
        card["outputs"][0], card["outputs"][1] = (
            card["outputs"][1],
            card["outputs"][0],
        )
    elif change == "missing head":
        card["outputs"].pop()
    elif change == "head not an object":
        card["outputs"][4] = "flags"
    elif change == "outputs missing":
        del card["outputs"]
    elif change == "activation":
        heads["facts"]["activation"] = "softmax"
    elif change == "mode":
        card["mode"] = "takeaway"
    elif change == "label set":
        card["label_set"] = "v3"
    elif change == "missing threshold":
        del card["thresholds"]["gray_keto"]
    elif change == "threshold not a number":
        card["thresholds"]["coated"] = "0.4"
    elif change == "threshold a boolean":
        card["thresholds"]["coated"] = True
    elif change == "threshold above 1":
        card["thresholds"]["coated"] = 1.5
    elif change == "unknown threshold":
        card["thresholds"]["spicy"] = 0.5
    elif change == "thresholds missing":
        del card["thresholds"]
    elif change == "temperature missing":
        del card["temperature"]
    elif change == "temperature zero":
        card["temperature"] = 0
    elif change == "temperature not finite":
        card["temperature"] = math.inf
    elif change == "green threshold missing":
        del card["green_threshold"]
    else:  # pragma: no cover - a typo in the parameter list
        raise AssertionError(change)
    return card


_BROKEN = {
    "fact name": "head 'facts' has labels",
    "flag name": "head 'flags' has labels",
    "type name": "head 'type' has labels",
    "colour label": "head 'colour' has labels",
    "rule code": "head 'rule' has labels",
    "reordered facts": "in that order",
    "reordered colours": "head 'colour' has labels",
    "R7 in restaurant mode": "head 'rule' has labels",
    "labels not a list": "head 'type' has labels None",
    "reordered heads": "outputs are ['rule', 'colour'",
    "missing head": "outputs are",
    "head not an object": "outputs are",
    "outputs missing": "outputs is missing",
    "activation": "activation 'softmax'",
    "mode": "mode is 'takeaway'",
    "label set": "label_set is 'v3'",
    "missing threshold": "threshold 'gray_keto' is missing",
    "threshold not a number": "threshold 'coated' is missing or not a number",
    "threshold a boolean": "threshold 'coated' is missing or not a number",
    "threshold above 1": "threshold 'coated' is 1.5",
    "unknown threshold": "unknown tags: ['spicy']",
    "thresholds missing": "thresholds is missing",
    "temperature missing": "temperature is missing",
    "temperature zero": "temperature is 0.0",
    "temperature not finite": "temperature is inf",
    "green threshold missing": "green_threshold is missing",
}


@pytest.mark.parametrize("change", sorted(_BROKEN))
def test_a_card_that_differs_from_the_trees_is_rejected(change: str) -> None:
    with pytest.raises(CardError) as error:
        read_card(_broken(change))
    assert _BROKEN[change] in str(error.value)


def test_a_delivery_card_without_r7_is_rejected() -> None:
    card = _card("delivery")
    card["outputs"][1]["labels"].pop()
    with pytest.raises(CardError, match="head 'rule' has labels"):
        read_card(card)


def test_the_module_holds_no_tuned_number() -> None:
    """No number of the example card appears in the module's source."""
    source = Path(decision.__file__).read_text(encoding="utf-8")
    card = _card()
    for value in (
        card["temperature"],
        card["green_threshold"],
        *card["thresholds"].values(),
    ):
        assert repr(value) not in source, value


# -------------------------------------------------------------------- decide


def _settings(**changes: Any) -> CardSettings:
    card = _card()
    card.update(changes)
    return read_card(card)


def _logits_for(
    s: CardSettings,
    colour: list[float],
    rule: str,
    *,
    soft_green: bool,
) -> dict[str, np.ndarray]:
    """One dish's logits: colour probabilities, a rule code, a soft tree."""
    facts = np.full(len(FACTS), -20.0)
    facts[FACTS.index("keto_core" if soft_green else "carb_body")] = 20.0
    rule_logits = np.zeros(len(s.rule_labels))
    rule_logits[s.rule_labels.index(rule)] = 20.0
    kind = np.zeros(len(ITEM_TYPES))
    kind[ITEM_TYPES.index("dish")] = 20.0
    return {
        "colour": np.array([s.temperature * np.log(colour)]),
        "rule": np.array([rule_logits]),
        "type": np.array([kind]),
        "facts": np.array([facts]),
        "flags": np.full((1, len(FLAGS)), -20.0),
    }


# With a green threshold of 0.35 the green probability can be over it while
# the head is not green, so all 16 rows of the truth table exist.
_COLOUR_ROWS = {
    (True, True): [0.6, 0.2, 0.1, 0.1],
    (True, False): [0.3, 0.25, 0.25, 0.2],
    (False, True): [0.4, 0.5, 0.05, 0.05],
    (False, False): [0.1, 0.2, 0.6, 0.1],
}


@pytest.mark.parametrize(
    ("head_green", "over", "rule_green", "soft_green"),
    list(itertools.product([True, False], repeat=4)),
)
def test_the_guard_truth_table(
    head_green: bool, over: bool, rule_green: bool, soft_green: bool
) -> None:
    s = _settings(green_threshold=0.35)
    rule = "G1" if rule_green else "Y1"
    logits = _logits_for(s, _COLOUR_ROWS[head_green, over], rule, soft_green=soft_green)
    (d,) = decide(logits, s)
    green_p = d.colour_probabilities["orderAsIs"]
    assert (green_p >= s.green_threshold) is over
    assert (d.head_colour == "orderAsIs") is head_green
    assert d.rule_code == rule
    if head_green and over and rule_green and soft_green:
        assert (d.colour, d.unsure) == ("orderAsIs", False)
    elif head_green:
        assert (d.colour, d.unsure) == ("modifiable", True)
    else:
        assert (d.colour, d.unsure) == (d.head_colour, False)
        assert d.colour != "orderAsIs"


def test_a_decision_carries_every_field() -> None:
    s = read_card(_card())
    colour = np.array([[2.0, 1.0, -1.0, 0.5]])
    facts = np.full((1, len(FACTS)), -5.0)
    facts[0, FACTS.index("keto_core")] = 3.0
    facts[0, FACTS.index("carb_choice")] = 3.0
    flags = np.full((1, len(FLAGS)), -5.0)
    flags[0, FLAGS.index("small_portion")] = 3.0
    kind = np.array([[0.0, 0.0, 4.0, 0.0, 0.0]])
    rule = np.zeros((1, len(s.rule_labels)))
    rule[0, s.rule_labels.index("Y1")] = 3.0
    logits = {
        "colour": colour,
        "rule": rule,
        "type": kind,
        "facts": facts,
        "flags": flags,
    }
    (d,) = decide(logits, s)
    z = np.exp(colour[0] / s.temperature)
    calibrated = z / z.sum()
    assert list(d.colour_probabilities) == list(LABELS)
    assert np.allclose(list(d.colour_probabilities.values()), calibrated)
    assert d.facts == ("keto_core", "carb_choice")
    assert d.flags == ("small_portion",)
    assert d.item_type == "drink"
    assert d.rule_code == "Y1"
    assert d.head_colour == "orderAsIs"
    assert d.confidence == pytest.approx(calibrated[0])
    # The rule head says Y1, so the green is vetoed.
    assert (d.colour, d.unsure) == ("modifiable", True)


def test_the_thresholds_are_the_cards() -> None:
    s = read_card(_card())
    t = s.fact_thresholds[FACTS.index("missing_info")]
    just = math.log(t / (1 - t))
    for delta, on in ((1e-6, True), (-1e-6, False)):
        logits = _logits_for(s, [0.1, 0.8, 0.05, 0.05], "Y5", soft_green=False)
        logits["facts"][0, FACTS.index("missing_info")] = just + delta
        (d,) = decide(logits, s)
        assert ("missing_info" in d.facts) is on


def test_a_batch_keeps_its_order_and_a_large_logit_is_safe() -> None:
    s = read_card(_card("delivery"))
    rows = [
        _logits_for(s, [0.97, 0.01, 0.01, 0.01], "G1", soft_green=True),
        _logits_for(s, [0.01, 0.01, 0.97, 0.01], "R7", soft_green=False),
    ]
    logits = {h: np.concatenate([r[h] for r in rows]) for h in decision.HEADS}
    logits["flags"][1] = -1000.0
    first, second = decide(logits, s)
    assert (first.colour, first.unsure) == ("orderAsIs", False)
    assert (second.colour, second.rule_code) == ("nonKeto", "R7")


def test_the_guard_matches_the_measured_agreement_rule() -> None:
    """decide_eval.py's unanimous veto, plus the card's green threshold."""
    decide_py = _ml("decide")
    s = _settings(green_threshold=0.5)
    rng = np.random.default_rng(_SEED + 2)
    n = 2000
    logits = {h: rng.normal(0, 3, (n, len(s.head_labels(h)))) for h in decision.HEADS}
    # Lean the rows towards green, so every branch of the guard is reached.
    logits["colour"][:, 0] += 2
    logits["rule"][:, :3] += 2
    logits["facts"] -= 4
    logits["facts"][:, FACTS.index("keto_core")] += 8
    logits["flags"] -= 4
    got = decide(logits, s)

    def softmax(z: np.ndarray) -> np.ndarray:
        e = np.exp(z - z.max(1, keepdims=True))
        return e / e.sum(1, keepdims=True)

    ph = softmax(logits["colour"] / s.temperature)
    sig = 1 / (1 + np.exp(-logits["facts"])), 1 / (1 + np.exp(-logits["flags"]))
    soft = decide_py.soft_tree(softmax(logits["type"]), *sig, False, True)
    rule = np.array([s.rule_labels[k][0] == "G" for k in logits["rule"].argmax(1)])
    head = ph.argmax(1)
    keep = (ph[:, 0] >= s.green_threshold) & rule & (soft.argmax(1) == 0)
    veto = (head == 0) & ~keep
    assert veto.any() and (keep & (head == 0)).any()
    assert [d.unsure for d in got] == veto.tolist()
    expected = np.where(veto, 1, head)
    assert [LABELS.index(d.colour) for d in got] == expected.tolist()


def test_an_empty_batch_is_empty() -> None:
    s = read_card(_card())
    logits = {h: np.zeros((0, len(s.head_labels(h)))) for h in decision.HEADS}
    assert decide(logits, s) == []


def test_logits_of_the_wrong_shape_are_refused() -> None:
    s = read_card(_card())
    good = {h: np.zeros((2, len(s.head_labels(h)))) for h in decision.HEADS}
    missing = copy.deepcopy(good)
    del missing["flags"]
    with pytest.raises(ValueError, match="no logits for head 'flags'"):
        decide(missing, s)
    narrow = copy.deepcopy(good)
    narrow["rule"] = np.zeros((2, 17))
    with pytest.raises(ValueError, match=r"expected \(n, 16\)"):
        decide(narrow, s)
    flat = copy.deepcopy(good)
    flat["type"] = np.zeros(5)
    with pytest.raises(ValueError, match="head 'type' logits have shape"):
        decide(flat, s)
    short = copy.deepcopy(good)
    short["facts"] = np.zeros((1, len(FACTS)))
    with pytest.raises(ValueError, match="number of rows"):
        decide(short, s)


def test_the_module_imports_only_the_standard_library_and_numpy() -> None:
    import ast

    tree = ast.parse(Path(decision.__file__).read_text(encoding="utf-8"))
    roots = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            roots.update(a.name.split(".")[0] for a in node.names)
        elif isinstance(node, ast.ImportFrom) and node.module:
            roots.add(node.module.split(".")[0])
    assert roots - set(sys.stdlib_module_names) == {"numpy"}


if __name__ == "__main__":
    _ROWS.parent.mkdir(parents=True, exist_ok=True)
    _ROWS.write_text(json.dumps(_fixture_rows(), indent=1) + "\n", encoding="utf-8")
    print(f"wrote {_ROWS}")
