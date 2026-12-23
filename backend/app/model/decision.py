"""Keton's decision code: the two trees, the soft tree and the green guard (#517).

Keton scores each dish with five heads: a colour, a rule code, an item type,
12 facts and 5 flags. This module turns those scores into one decision per
dish with fixed code the product owner wrote, ported from the training code
in ``ml/tags/`` without changing a branch:

* :func:`derive` and :func:`consistency` are ``ml/tags/derive.py``'s two
  decision trees (restaurant mode, the ``v2`` label set, and delivery mode,
  ``v3``, which adds ``R7``) and its nine consistency rules, line for line.
* :func:`tables` and :func:`soft_tree` are ``ml/tags/decide.py``'s soft tree:
  the trees applied to probabilities over all 4,096 fact combinations, with
  facts, flags and type taken as independent. ``map_tree`` is not ported:
  nothing serves it.
* :func:`read_card` checks a parsed ``model_card.json`` (the schema of #515)
  against the trees' own name lists and returns :class:`CardSettings`. Every
  tuned number (temperature, the 17 thresholds, the green threshold) comes
  from the card; this module holds none of its own.
* :func:`decide` is the one entry point for a batch of dishes.

The green guard (the agreement rule) in :func:`decide`: a dish the colour
head calls green stays green only when its calibrated green probability is at
least the card's ``green_threshold``, the rule head's code starts with ``G``
and the soft tree (``consistent=True``) makes green its most probable colour.
Otherwise it is ``modifiable`` with ``unsure`` set, and keeps the rule head's
own code. A head colour that is not green is never changed. This differs on
purpose from ``ml/tags/decide_eval.py::routes``, where a vetoed green falls
to the head's next colour.

Pure: standard library and numpy only; no I/O, no clock, no network.
"""

import math
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass
from functools import cache
from typing import Any, Final

import numpy as np
import numpy.typing as npt

ITEM_TYPES: Final[tuple[str, ...]] = (
    "dish",
    "dip",
    "drink",
    "deal",
    "not_a_dish",
)
"""The item types, in ``ml/tags/derive.py``'s order (the type head's)."""

FACTS: Final[tuple[str, ...]] = (
    "keto_core",
    "carb_body",
    "coated",
    "sweet_or_starch_cooked_in",
    "in_bread",
    "fixed_carb_side",
    "carb_choice",
    "carb_base_or_topping",
    "sweet_sauce_separable",
    "adjustable_drink",
    "keto_option_exists",
    "missing_info",
)
"""The 12 facts, in ``ml/tags/derive.py``'s order (the facts head's)."""

FLAGS: Final[tuple[str, ...]] = (
    "check_binder",
    "check_coating",
    "check_sugar_or_starch",
    "small_portion",
    "gray_keto",
)
"""The 5 flags, in ``ml/tags/derive.py``'s order (the flags head's)."""

CHECKS: Final[frozenset[str]] = frozenset(
    {"check_binder", "check_coating", "check_sugar_or_starch"}
)
"""The three kitchen-check flags: any one of them makes a green ``Y6``."""

LABELS: Final[tuple[str, ...]] = (
    "orderAsIs",
    "modifiable",
    "nonKeto",
    "notADish",
)
"""The four colours, in the colour head's order (``ml/tags/train_tags.py``)."""

RULES_RESTAURANT: Final[tuple[str, ...]] = (
    "G1",
    "G2",
    "G3",
    "Y1",
    "Y2",
    "Y3",
    "Y4",
    "Y5",
    "Y6",
    "R1",
    "R2",
    "R3",
    "R4",
    "R5",
    "R6",
    "N1",
)
"""The 16 rule codes of restaurant mode (``RULES["v2"]`` in training)."""

RULES_DELIVERY: Final[tuple[str, ...]] = (*RULES_RESTAURANT, "R7")
"""The 17 rule codes of delivery mode (``RULES["v3"]`` in training)."""

MODES: Final[Mapping[str, tuple[str, tuple[str, ...]]]] = {
    "restaurant": ("v2", RULES_RESTAURANT),
    "delivery": ("v3", RULES_DELIVERY),
}
"""Each card ``mode`` with its ``label_set`` and its rule codes."""

HEADS: Final[tuple[str, ...]] = ("colour", "rule", "type", "facts", "flags")
"""The five heads, in the graph's output order."""

_ACTIVATIONS: Final[Mapping[str, str]] = {
    "colour": "softmax",
    "rule": "softmax",
    "type": "softmax",
    "facts": "sigmoid",
    "flags": "sigmoid",
}

_RULE_COLOUR: Final[Mapping[str, str]] = {
    "G": "orderAsIs",
    "Y": "modifiable",
    "R": "nonKeto",
    "N": "notADish",
}

_GREEN_RULE: Final[Mapping[str, str]] = {
    "dish": "G1",
    "deal": "G1",
    "dip": "G2",
    "drink": "G3",
}


def derive(
    item_type: str, facts: Iterable[str], flags: Iterable[str], delivery: bool
) -> tuple[str, str]:
    """The owner's tree: an item type, its true facts and flags to (label, rule).

    ``delivery=False`` is restaurant mode (``v3=False`` in training),
    ``delivery=True`` delivery mode, which makes a dish whose carbs could be
    swapped ``R7`` unless a keto option exists.
    """
    fs, fl = set(facts), set(flags)

    def f(k: str) -> bool:
        return k in fs

    t = item_type
    if t == "not_a_dish":
        return "notADish", "N1"
    if f("carb_body") and t == "dip":
        return "nonKeto", "R5"
    if f("carb_body"):
        return "nonKeto", "R1"
    if f("coated"):
        return "nonKeto", "R2"
    if f("sweet_or_starch_cooked_in"):
        return "nonKeto", "R3"
    if f("in_bread") and not f("keto_core"):
        return "nonKeto", "R4"
    if t == "deal" and not f("keto_core"):
        return "nonKeto", "R6"
    if f("missing_info"):
        return "modifiable", "Y5"
    s = None
    if f("in_bread"):
        s = "Y2"
    elif f("fixed_carb_side") or f("carb_choice"):
        s = "Y1"
    elif f("carb_base_or_topping") or f("sweet_sauce_separable"):
        s = "Y3"
    elif f("adjustable_drink"):
        s = "Y4"
    if s:
        if delivery and not f("keto_option_exists"):
            return "nonKeto", "R7"
        return "modifiable", s
    if fl & CHECKS:
        return "modifiable", "Y6"
    return "orderAsIs", _GREEN_RULE[t]


def consistency(
    item_type: str, facts: Iterable[str], flags: Iterable[str]
) -> list[str]:
    """The nine automatic checks; returns the constraints the tags break."""
    fs, fl = set(facts), set(flags)
    bad: list[str] = []
    if item_type not in ITEM_TYPES:
        bad.append("unknown item_type")
    if fs - set(FACTS):
        bad.append("unknown fact")
    if fl - set(FLAGS):
        bad.append("unknown flag")
    if item_type == "not_a_dish" and (fs or fl):
        bad.append("not_a_dish with facts or flags")
    if "carb_body" in fs and "keto_core" in fs:
        bad.append("carb_body with keto_core")
    if "adjustable_drink" in fs and item_type != "drink":
        bad.append("adjustable_drink on a non-drink")
    if "in_bread" in fs and item_type not in ("dish", "deal"):
        bad.append("in_bread on a non-dish")
    if "coated" in fs and "check_coating" in fl:
        bad.append("coated with check_coating")
    if "missing_info" in fs and fs & {
        "carb_body",
        "coated",
        "sweet_or_starch_cooked_in",
    }:
        bad.append("missing_info with a red fact")
    return bad


_FloatArray = npt.NDArray[np.floating[Any]]

BITS: Final[npt.NDArray[np.float32]] = (
    (np.arange(1 << len(FACTS))[:, None] >> np.arange(len(FACTS))) & 1
).astype(np.float32)
"""Every fact combination as a row of 0/1, fact ``j`` in bit ``j``: (4096, 12)."""

CHECK_IDX: Final[list[int]] = [i for i, f in enumerate(FLAGS) if f in CHECKS]
"""The positions of the kitchen-check flags in :data:`FLAGS`."""

ONE_CHECK: Final[str] = sorted(CHECKS)[0]
"""The kitchen-check flag :func:`tables` stands in for "some check flag"."""


@cache
def tables(
    delivery: bool,
) -> tuple[npt.NDArray[np.int8], npt.NDArray[np.bool_]]:
    """``outcome[t, c, combo]`` is a colour index; ``allowed[t, combo]`` is
    whether the combination breaks no consistency rule.

    ``c`` is 1 when some kitchen-check flag is set. Read-only: cached.
    """
    out = np.zeros((len(ITEM_TYPES), 2, len(BITS)), dtype=np.int8)
    ok = np.zeros((len(ITEM_TYPES), len(BITS)), dtype=bool)
    for k, row in enumerate(BITS):
        facts = [f for f, b in zip(FACTS, row, strict=True) if b]
        for t, name in enumerate(ITEM_TYPES):
            ok[t, k] = not consistency(name, facts, [])
            for c in (0, 1):
                flags = [ONE_CHECK] if c else []
                label = derive(name, facts, flags, delivery)[0]
                out[t, c, k] = LABELS.index(label)
    out.flags.writeable = False
    ok.flags.writeable = False
    return out, ok


def _combo_logp(pfacts: _FloatArray) -> _FloatArray:
    p = np.clip(pfacts, 1e-6, 1 - 1e-6).astype(np.float32)
    logp: _FloatArray = np.log(p) @ BITS.T + np.log(1 - p) @ (1 - BITS).T
    return logp  # (n, 4096)


def soft_tree(
    ptype: _FloatArray,
    pfacts: _FloatArray,
    pflags: _FloatArray,
    delivery: bool,
    consistent: bool = False,
) -> npt.NDArray[np.float64]:
    """The trees on probabilities: an (n, 4) array over :data:`LABELS`.

    ``ptype`` is (n, 5), ``pfacts`` (n, 12) and ``pflags`` (n, 5), each a
    probability. A colour's probability is the total probability of the
    combinations that give it. With ``consistent=True`` the combinations
    :func:`consistency` forbids are dropped before normalising.
    """
    out, ok = tables(bool(delivery))
    pc = 1 - np.prod(1 - pflags[:, CHECK_IDX], axis=1)  # P(some check flag)
    pcombo = np.exp(_combo_logp(pfacts))
    res = np.zeros((len(ptype), 4), dtype=np.float64)
    for t in range(len(ITEM_TYPES)):
        w = pcombo * ok[t] if consistent else pcombo
        for c, pcv in ((0, 1 - pc), (1, pc)):
            onehot = np.eye(4, dtype=np.float32)[out[t, c]]  # (4096, 4)
            res += (ptype[:, t] * pcv)[:, None] * (w @ onehot)
    normalised: npt.NDArray[np.float64] = res / res.sum(1, keepdims=True)
    return normalised


class CardError(ValueError):
    """A model card the decision code cannot serve, with the reason."""


@dataclass(frozen=True)
class CardSettings:
    """What the decision code reads from a model card, checked."""

    mode: str
    """``"restaurant"`` or ``"delivery"``."""
    label_set: str
    """``"v2"`` (restaurant) or ``"v3"`` (delivery)."""
    temperature: float
    """Divides the colour logits before the softmax."""
    fact_thresholds: tuple[float, ...]
    """One threshold per fact, in :data:`FACTS` order."""
    flag_thresholds: tuple[float, ...]
    """One threshold per flag, in :data:`FLAGS` order."""
    green_threshold: float
    """The calibrated green probability a green head needs to stay green."""
    colour_labels: tuple[str, ...]
    """The colour head's labels: :data:`LABELS`."""
    rule_labels: tuple[str, ...]
    """The rule head's codes: 16 in restaurant mode, 17 in delivery mode."""
    type_labels: tuple[str, ...]
    """The type head's labels: :data:`ITEM_TYPES`."""
    fact_names: tuple[str, ...]
    """The facts head's names: :data:`FACTS`."""
    flag_names: tuple[str, ...]
    """The flags head's names: :data:`FLAGS`."""

    @property
    def delivery(self) -> bool:
        """Whether the trees run in delivery mode."""
        return self.mode == "delivery"

    def head_labels(self, head: str) -> tuple[str, ...]:
        """The label list of one of :data:`HEADS`."""
        return {
            "colour": self.colour_labels,
            "rule": self.rule_labels,
            "type": self.type_labels,
            "facts": self.fact_names,
            "flags": self.flag_names,
        }[head]


def _number(value: object, what: str, low: float, high: float) -> float:
    if isinstance(value, bool) or not isinstance(value, int | float):
        raise CardError(f"{what} is missing or not a number: {value!r}")
    number = float(value)
    if not math.isfinite(number) or not low <= number <= high:
        raise CardError(f"{what} is {number}, outside [{low}, {high}]")
    return number


def read_card(card: Mapping[str, Any]) -> CardSettings:
    """Check a parsed ``model_card.json`` and return its decision settings.

    Raises :class:`CardError` when the mode or label set is unknown or they
    disagree, when a head's name, activation, labels or their order differ
    from the trees' lists, or when the temperature, a threshold or the green
    threshold is missing or out of range.
    """
    mode = card.get("mode")
    if not isinstance(mode, str) or mode not in MODES:
        raise CardError(f"mode is {mode!r}, not one of {sorted(MODES)}")
    label_set, rules = MODES[mode]
    if card.get("label_set") != label_set:
        raise CardError(
            f"label_set is {card.get('label_set')!r}; mode {mode!r} needs {label_set!r}"
        )
    expected = {
        "colour": LABELS,
        "rule": rules,
        "type": ITEM_TYPES,
        "facts": FACTS,
        "flags": FLAGS,
    }
    outputs = card.get("outputs")
    if not isinstance(outputs, Sequence) or isinstance(outputs, str):
        raise CardError("outputs is missing or not a list")
    names = tuple(o.get("name") if isinstance(o, Mapping) else None for o in outputs)
    if names != HEADS:
        raise CardError(f"outputs are {list(names)}, expected {list(HEADS)}")
    for output in outputs:
        head = output["name"]
        if output.get("activation") != _ACTIVATIONS[head]:
            raise CardError(
                f"head {head!r} has activation {output.get('activation')!r}, "
                f"expected {_ACTIVATIONS[head]!r}"
            )
        labels = output.get("labels")
        got = tuple(labels) if isinstance(labels, Sequence) else labels
        if got != expected[head]:
            raise CardError(
                f"head {head!r} has labels {labels!r}, expected "
                f"{list(expected[head])} in that order"
            )
    temperature = _number(card.get("temperature"), "temperature", 1e-9, math.inf)
    thresholds = card.get("thresholds")
    if not isinstance(thresholds, Mapping):
        raise CardError("thresholds is missing or not an object")
    unknown = set(thresholds) - set(FACTS) - set(FLAGS)
    if unknown:
        raise CardError(f"thresholds name unknown tags: {sorted(unknown)}")

    def threshold(name: str) -> float:
        return _number(thresholds.get(name), f"threshold {name!r}", 0.0, 1.0)

    green = _number(card.get("green_threshold"), "green_threshold", 0.0, 1.0)
    return CardSettings(
        mode=mode,
        label_set=label_set,
        temperature=temperature,
        fact_thresholds=tuple(threshold(f) for f in FACTS),
        flag_thresholds=tuple(threshold(f) for f in FLAGS),
        green_threshold=green,
        colour_labels=LABELS,
        rule_labels=rules,
        type_labels=ITEM_TYPES,
        fact_names=FACTS,
        flag_names=FLAGS,
    )


@dataclass(frozen=True)
class Decision:
    """The decision for one dish."""

    colour_probabilities: Mapping[str, float]
    """The colour head's calibrated probabilities, by label."""
    facts: tuple[str, ...]
    """The facts whose probability is at least their threshold."""
    flags: tuple[str, ...]
    """The flags whose probability is at least their threshold."""
    item_type: str
    """The type head's most probable item type."""
    rule_code: str
    """The rule head's most probable code, kept when a green is vetoed."""
    head_colour: str
    """The colour head's most probable colour, before the guard."""
    colour: str
    """The final colour, after the guard."""
    confidence: float
    """The calibrated probability of :attr:`head_colour`."""
    unsure: bool
    """True only for a green head the guard turned ``modifiable``."""


def _softmax(z: npt.NDArray[np.float64]) -> npt.NDArray[np.float64]:
    z = z - z.max(1, keepdims=True)
    e = np.exp(z)
    p: npt.NDArray[np.float64] = e / e.sum(1, keepdims=True)
    return p


def _sigmoid(x: npt.NDArray[np.float64]) -> npt.NDArray[np.float64]:
    with np.errstate(over="ignore"):
        p: npt.NDArray[np.float64] = 1 / (1 + np.exp(-x))
    return p


def _head(
    logits: Mapping[str, npt.ArrayLike], settings: CardSettings, head: str
) -> npt.NDArray[np.float64]:
    if head not in logits:
        raise ValueError(f"no logits for head {head!r}")
    array = np.asarray(logits[head], dtype=np.float64)
    width = len(settings.head_labels(head))
    if array.ndim != 2 or array.shape[1] != width:
        raise ValueError(
            f"head {head!r} logits have shape {array.shape}, expected (n, {width})"
        )
    return array


def decide(
    logits: Mapping[str, npt.ArrayLike], card_settings: CardSettings
) -> list[Decision]:
    """Decide a batch of dishes from their raw logits, one per row.

    ``logits`` maps each of :data:`HEADS` to an (n, width) array in the
    card's label order. Returns one :class:`Decision` per row, in order.
    """
    s = card_settings
    colour, rule, kind, facts, flags = (_head(logits, s, h) for h in HEADS)
    n = len(colour)
    if any(len(a) != n for a in (rule, kind, facts, flags)):
        raise ValueError("the heads' logits differ in their number of rows")
    if n == 0:
        return []
    pcolour = _softmax(colour / s.temperature)
    ptype = _softmax(kind)
    pfacts, pflags = _sigmoid(facts), _sigmoid(flags)
    soft = soft_tree(ptype, pfacts, pflags, s.delivery, consistent=True)
    fact_on = pfacts >= np.array(s.fact_thresholds)
    flag_on = pflags >= np.array(s.flag_thresholds)
    green = s.colour_labels.index("orderAsIs")
    decisions: list[Decision] = []
    for i in range(n):
        head = int(pcolour[i].argmax())
        code = s.rule_labels[int(rule[i].argmax())]
        final, unsure = s.colour_labels[head], False
        if head == green and not (
            pcolour[i, green] >= s.green_threshold
            and _RULE_COLOUR[code[0]] == "orderAsIs"
            and LABELS[int(soft[i].argmax())] == "orderAsIs"
        ):
            final, unsure = "modifiable", True
        decisions.append(
            Decision(
                colour_probabilities=dict(
                    zip(s.colour_labels, map(float, pcolour[i]), strict=True)
                ),
                facts=tuple(
                    f for f, on in zip(s.fact_names, fact_on[i], strict=True) if on
                ),
                flags=tuple(
                    f for f, on in zip(s.flag_names, flag_on[i], strict=True) if on
                ),
                item_type=s.type_labels[int(ptype[i].argmax())],
                rule_code=code,
                head_colour=s.colour_labels[head],
                colour=final,
                confidence=float(pcolour[i, head]),
                unsure=unsure,
            )
        )
    return decisions
