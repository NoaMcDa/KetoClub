"""Score the served Keton pipeline against the offline evaluation (#533).

Keton was evaluated offline, in PyTorch, by the scripts under ``ml/tags``.
The backend serves it through other code: the dish text of #521, the fp32
ONNX graph of #522, the decision module of #517 and the composer of #524.
This person-run tool runs that served path over the same dishes and compares
the two, dish by dish, then scores the served rule.

It makes no network call, needs no key and calls no model but the local
bundle. Nothing private is a default: every data path is an argument, and
``ml/`` is not in git, so CI never runs it (the tests exercise the pure
functions on synthetic input)::

    cd backend
    uv run python tools/model_eval.py \\
        --bundle bundle/keton-0.4 \\
        --data ../ml/tags/train_data.jsonl --split test \\
        --outputs ../ml/runs/tags_v2_tags_r1/seed_2026/r2out_full.npz \\
        --outputs-rows ../ml/tags/train_data_r2.jsonl \\
        --approved ../ml/tags/APPROVED_170.json \\
        --ml-tags ../ml/tags --menus ../ml/newdata/menus \\
        --expect ../ml/tags/R2_EVAL.json \\
        --expect-key runs r1/v2/seed_2026 full test

The checks, in order (each prints one block; the run exits 1 when a
required one fails, 2 on a usage error):

1. **Text.** Where a raw Wolt assortment exists for a row (``--menus``), the
   row's dish is mapped with ``map_wolt_menu``, converted by the Wolt source
   (#516) and written by ``dish_text`` (#521); the result is compared with
   the row's training ``text``. Differences are counted and characterised per
   field, never printed as text unless ``--show-text`` asks for it.
   Required: zero differing rows.
2. **Logits.** The row texts go through the runtime (#522). Per head, the
   largest absolute difference against the saved PyTorch logits and the rows
   whose argmax changes (facts and flags also by the card's thresholds).
   Saved outputs either carry ``ids`` (``dev_outputs.npz``, the
   ``outputs_<split>.npz`` of ``step9_predict.py``) or follow the row order
   of ``ml/tags/r2_eval.py`` over ``--outputs-rows`` (``r2out_*.npz``, colour
   head only). A head with no saved logits is reported as such. Required:
   every argmax identical.
3. **Reproduction.** The colour head with the card's temperature (argmax
   only, so the temperature cannot change it): accuracy, macro-F1, the
   confusion matrix and the green counts, on the saved logits, compared with
   the run's offline numbers: ``--expect`` at ``--expect-key``, or the card's
   own ``dev_metrics`` on ``dev``. Required: every number the reference holds
   is equal.
4. **Reference verdicts.** :func:`reference_verdicts` recomputes the served
   rule with ``derive.py`` and ``decide.py`` imported from ``--ml-tags``:
   green only when the colour head says green with a calibrated probability
   of at least the card's ``green_threshold``, the rule head's code starts
   with ``G`` and the soft tree (without forbidden combinations) says green;
   a green that fails is ``modifiable`` and unsure. The composer then turns
   a green with a kitchen-check flag over its threshold into ``modifiable``
   (``compose.py``, the parser's first rule): that step is applied too and
   its effect counted separately.
5. **Served verdicts.** The served logits through ``decide`` (#517) and
   ``compose_menu`` (#524). Required: 100% equal to step 4 on the same
   logits. Every differing row is listed by id. The reference is also
   computed on the saved PyTorch logits (where a head is not saved, the
   served one stands in) and its differences counted.
6. **Scores** of the served rule (:func:`rule_scores`): accuracy and
   macro-F1, green precision with counts, the true greens still shown green,
   red called green, the unsure share, each with a 95% Wilson interval.
7. **Shape.** Every ``modifiable`` dish has a ``modification``; no
   ``notADish`` row is in ``dishes``. Required.
8. **End to end.** Where the served text of step 1 differs from the
   training text, those rows are run again on the served text, and the
   served rule is scored on what the server would really read.

The table starts with the bundle's version and the sha256 of its graph and
tokenizer.

**Ablation** (``--ablate``, #504). ``options`` empties every row's options
line before inference, ``options-description`` its options and description
lines, as the text builder writes an empty field (the label and one space).
This asks how Keton does on a dish with less text, as a 10bis or website
dish often is. The saved logits, the raw menus and the reference numbers all
belong to the full text, so checks 1, 2, 3 and 8 are skipped and
``--outputs`` is not needed; checks 4 to 7 run on the ablated text::

    uv run python tools/model_eval.py --bundle bundle/keton-0.4 \\
        --data ../ml/tags/train_data.jsonl --split dev \\
        --ml-tags ../ml/tags --ablate options
"""

import argparse
import hashlib
import importlib
import json
import math
import sys
from collections import Counter
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from types import ModuleType
from typing import Any, Final, TextIO

import numpy as np
import numpy.typing as npt

from app.keto.models import AnalysedDish, Dish, Menu, MenuCategory, VenueRef
from app.model.compose import compose_menu, keton_engine
from app.model.decision import HEADS, LABELS, CardSettings, Decision, decide
from app.model.dish_input import KetonDishInput
from app.model.dish_text import MANDATORY_MARK, PAID_MARK, dish_text
from app.model.sources import wolt
from app.platforms.wolt_menu import map_wolt_menu

Z_95: Final = 1.959963984540054
"""The normal quantile of a two-sided 95% interval."""


def wilson(successes: int, trials: int, z: float = Z_95) -> tuple[float, float]:
    """The Wilson score interval of ``successes`` in ``trials``; ``(0, 1)``
    for no trials (as ``tools/prediction_stats.py``, which a script run from
    ``tools/`` cannot import)."""
    if trials == 0:
        return 0.0, 1.0
    p = successes / trials
    denominator = 1 + z * z / trials
    centre = (p + z * z / (2 * trials)) / denominator
    half = z * math.sqrt(p * (1 - p) / trials + z * z / (4 * trials * trials))
    half /= denominator
    return max(0.0, centre - half), min(1.0, centre + half)


@dataclass(frozen=True)
class Rate:
    """``hits`` out of ``total``, with its 95% interval."""

    hits: int
    total: int

    @property
    def value(self) -> float | None:
        """The rate, or ``None`` with nothing to divide by."""
        return self.hits / self.total if self.total else None

    @property
    def interval(self) -> tuple[float, float]:
        """The 95% Wilson interval."""
        return wilson(self.hits, self.total)

    def text(self) -> str:
        """``"0.750 (3/4, 95% CI 0.301-0.954)"``, or ``"n/a (0/0)"``."""
        if self.value is None:
            return "n/a (0/0)"
        low, high = self.interval
        return (
            f"{self.value:.3f} ({self.hits}/{self.total}, 95% CI {low:.3f}-{high:.3f})"
        )


SPLITS: Final[tuple[str, ...]] = ("dev", "test", "gold")
"""The splits this tool scores; ``gold`` keeps only ``role: "gold"``."""

R2_EVAL_SPLITS: Final[tuple[str, ...]] = ("dev", "test", "gold", "test_thin")
"""The splits ``ml/tags/r2_eval.py`` keeps, in file order, for its npz."""

FIELDS: Final[tuple[str, ...]] = ("category", "name", "description", "options")
"""The four lines of a dish text, in order."""

_PREFIXES: Final[tuple[str, ...]] = ("קטגוריה: ", "מנה: ", "תיאור: ", "אפשרויות: ")

GREEN: Final = LABELS.index("orderAsIs")
YELLOW: Final = LABELS.index("modifiable")
RED: Final = LABELS.index("nonKeto")

FloatArray = npt.NDArray[np.float64]
Logits = Mapping[str, npt.ArrayLike]


# --- rows -------------------------------------------------------------------


def gold_ids(approved: Iterable[Mapping[str, Any]]) -> set[str]:
    """The ``dish_id`` of every entry of ``APPROVED_170.json`` whose ``role``
    is ``gold``."""
    return {str(d["dish_id"]) for d in approved if d.get("role") == "gold"}


def pick_rows(
    rows: Sequence[Mapping[str, Any]], split: str, gold: set[str]
) -> list[Mapping[str, Any]]:
    """The rows to score, in file order: every row of ``split``, and for
    ``gold`` only those whose id is in ``gold``."""
    if split not in SPLITS:
        raise ValueError(f"split is {split!r}, not one of {list(SPLITS)}")
    return [
        r for r in rows if r["split"] == split and (split != "gold" or r["id"] in gold)
    ]


def r2_eval_ids(rows: Sequence[Mapping[str, Any]], gold: set[str]) -> list[str]:
    """The row ids in the order of ``ml/tags/r2_eval.py``'s saved npz: the
    rows of :data:`R2_EVAL_SPLITS` in file order, gold rows only when in
    ``gold``."""
    return [
        str(r["id"])
        for r in rows
        if r["split"] in R2_EVAL_SPLITS and (r["split"] != "gold" or r["id"] in gold)
    ]


def align_saved(
    saved: Mapping[str, npt.NDArray[Any]],
    order: Sequence[str] | None,
    ids: Sequence[str],
) -> dict[str, FloatArray]:
    """The saved logits of each head present, in the order of ``ids``.

    ``saved`` is a loaded npz. Its row ids are its own ``ids`` array when it
    has one, else ``order``. Raises :class:`ValueError` when neither gives
    ids, when their number differs from the rows, or when an id is missing.
    """
    own = saved.get("ids")
    row_ids = [str(i) for i in own] if own is not None else order
    if row_ids is None:
        raise ValueError("the saved outputs have no ids and no row order was given")
    heads = {h: np.asarray(saved[h], dtype=np.float64) for h in HEADS if h in saved}
    for head, array in heads.items():
        if len(array) != len(row_ids):
            raise ValueError(
                f"saved head {head!r} has {len(array)} rows for {len(row_ids)} ids"
            )
    position = {i: k for k, i in enumerate(row_ids)}
    missing = [i for i in ids if i not in position]
    if missing:
        raise ValueError(f"{len(missing)} rows have no saved logits")
    index = [position[i] for i in ids]
    return {head: array[index] for head, array in heads.items()}


# --- text -------------------------------------------------------------------


def split_text(text: str) -> tuple[str, str, str, str] | None:
    """A dish text's four field values, or ``None`` when it is not four
    lines with the four labels."""
    lines = text.split("\n")
    if len(lines) != len(_PREFIXES):
        return None
    values: list[str] = []
    for line, prefix in zip(lines, _PREFIXES, strict=True):
        if not line.startswith(prefix):
            return None
        values.append(line[len(prefix) :])
    return values[0], values[1], values[2], values[3]


ABLATIONS: Final[dict[str, tuple[str, ...]]] = {
    "none": (),
    "options": ("options",),
    "options-description": ("description", "options"),
}
"""``--ablate`` choices: the fields each one empties."""


def ablate_text(text: str, fields: Iterable[str]) -> str:
    """``text`` with the named fields of :data:`FIELDS` emptied, each kept as
    its label and one space (as ``dish_text`` writes an empty field).

    Raises :class:`ValueError` for a text that is not four labelled lines or
    a field name that is not one of :data:`FIELDS`.
    """
    drop = set(fields)
    unknown = drop - set(FIELDS)
    if unknown:
        raise ValueError(f"unknown fields {sorted(unknown)}")
    values = split_text(text)
    if values is None:
        raise ValueError("the text is not four labelled lines")
    return "\n".join(
        prefix + ("" if name in drop else value)
        for prefix, name, value in zip(_PREFIXES, FIELDS, values, strict=True)
    )


def _bare(text: str) -> str:
    """``text`` without format (Cf) characters, whitespace collapsed."""
    import unicodedata

    kept = "".join(c for c in text if unicodedata.category(c) != "Cf")
    return " ".join(kept.split())


def _unmarked_groups(options: str) -> list[str]:
    groups = [g for g in _bare(options).split("; ") if g]
    out = []
    for group in groups:
        for mark in (MANDATORY_MARK + " ", PAID_MARK + " "):
            if group.startswith(mark):
                group = group[len(mark) :]
        out.append(group)
    return out


def field_difference(name: str, training: str, served: str) -> str:
    """How one field of the served text differs from the training text, as a
    category that never holds the text itself."""
    if training == served:
        return "equal"
    if _bare(training) == _bare(served):
        return "invisible characters only"
    if name != "options":
        if _bare(training).casefold() == _bare(served).casefold():
            return "letter case only"
        return "other"
    if not training.strip():
        return "options only in served"
    if not served.strip():
        return "options only in training"
    a, b = _unmarked_groups(training), _unmarked_groups(served)
    if a == b:
        return "group marks only"
    if sorted(a) == sorted(b):
        return "group order"
    if set(a) < set(b):
        return "served has more groups"
    if set(b) < set(a):
        return "training has more groups"
    return "other"


def text_difference(training: str, served: str) -> dict[str, str]:
    """Per field, :func:`field_difference`; ``{"text": "unparsable"}`` when
    either text is not four labelled lines."""
    a, b = split_text(training), split_text(served)
    if a is None or b is None:
        return {"text": "unparsable"}
    return {
        name: field_difference(name, x, y)
        for name, x, y in zip(FIELDS, a, b, strict=True)
    }


def wolt_location(row_id: str) -> tuple[str, str] | None:
    """``(venue slug, item id)`` of a row id: ``slug/item`` (new data) or
    ``wolt/slug/item`` (old data); ``None`` for any other id."""
    parts = row_id.split("/")
    if len(parts) == 3 and parts[0] == "wolt":
        return parts[1], parts[2]
    if len(parts) == 2 and all(parts):
        return parts[0], parts[1]
    return None


@dataclass
class ServedText:
    """What the served path builds for one row from its raw Wolt file."""

    status: str
    """``built``, ``no raw file``, ``menu not mapped``, ``item not in menu``,
    ``invalid input`` or ``not a Wolt id``."""
    text: str | None = None
    dish: Dish | None = None
    category: str | None = None


def served_texts(
    row_ids: Sequence[str], load_menu: Callable[[str], object | None]
) -> list[ServedText]:
    """The served text of each row, from ``load_menu(slug)`` (the parsed raw
    assortment, or ``None`` when there is no file)."""
    menus: dict[str, dict[str, tuple[str, Dish, KetonDishInput | None]] | None] = {}
    out: list[ServedText] = []
    for row_id in row_ids:
        where = wolt_location(row_id)
        if where is None:
            out.append(ServedText("not a Wolt id"))
            continue
        slug, item = where
        if slug not in menus:
            menus[slug] = _menu_index(slug, load_menu(slug))
        index = menus[slug]
        if index is None:
            raw_missing = load_menu(slug) is None
            out.append(ServedText("no raw file" if raw_missing else "menu not mapped"))
            continue
        if item not in index:
            out.append(ServedText("item not in menu"))
            continue
        category, dish, dish_input = index[item]
        if dish_input is None:
            out.append(ServedText("invalid input"))
            continue
        out.append(ServedText("built", dish_text(dish_input), dish, category))
    return out


def _menu_index(
    slug: str, raw: object | None
) -> dict[str, tuple[str, Dish, KetonDishInput | None]] | None:
    if raw is None:
        return None
    menu = map_wolt_menu(
        raw,
        ref=VenueRef(source="wolt", platform_id=slug),
        fetched_at="1970-01-01T00:00:00.000",
    )
    if menu is None:
        return None
    # The mapper gives each dish to the first category that lists it, so a
    # dish id appears once in the menu and once in ``dish_inputs``.
    dishes = {d.id: (c.name, d) for c in menu.categories for d in c.dishes}
    index: dict[str, tuple[str, Dish, KetonDishInput | None]] = {}
    for dish_id, dish_input in wolt.dish_inputs(menu):
        category, dish = dishes[dish_id]
        valid = dish_input if isinstance(dish_input, KetonDishInput) else None
        index[dish_id] = (category, dish, valid)
    return index


# --- logits -----------------------------------------------------------------


def _softmax(z: FloatArray) -> FloatArray:
    z = z - z.max(1, keepdims=True)
    e = np.exp(z)
    p: FloatArray = e / e.sum(1, keepdims=True)
    return p


def _sigmoid(x: FloatArray) -> FloatArray:
    with np.errstate(over="ignore"):
        p: FloatArray = 1 / (1 + np.exp(-x))
    return p


@dataclass(frozen=True)
class HeadParity:
    """One head's served logits against the saved ones."""

    head: str
    max_abs_diff: float
    argmax_changes: int
    threshold_changes: int | None
    """Facts and flags: cells whose on/off at the card's threshold differs."""


def logit_parity(
    served: Mapping[str, FloatArray],
    saved: Mapping[str, FloatArray],
    settings: CardSettings,
) -> list[HeadParity]:
    """Per head present in ``saved``, in :data:`HEADS` order."""
    out: list[HeadParity] = []
    for head in HEADS:
        if head not in saved:
            continue
        a = np.asarray(served[head], dtype=np.float64)
        b = np.asarray(saved[head], dtype=np.float64)
        if a.shape != b.shape:
            raise ValueError(f"head {head!r}: served {a.shape}, saved {b.shape}")
        changes = int((a.argmax(1) != b.argmax(1)).sum()) if len(a) else 0
        cells: int | None = None
        if head in ("facts", "flags"):
            limits = np.array(
                settings.fact_thresholds
                if head == "facts"
                else settings.flag_thresholds
            )
            cells = int(((_sigmoid(a) >= limits) != (_sigmoid(b) >= limits)).sum())
        diff = float(np.abs(a - b).max()) if a.size else 0.0
        out.append(HeadParity(head, diff, changes, cells))
    return out


# --- scores -----------------------------------------------------------------


def confusion(truth: Sequence[int], pred: Sequence[int], k: int = 4) -> list[list[int]]:
    """``m[t][p]``: rows are the true colour, columns the predicted one."""
    m = [[0] * k for _ in range(k)]
    for t, p in zip(truth, pred, strict=True):
        m[t][p] += 1
    return m


def macro_f1(matrix: Sequence[Sequence[int]]) -> float:
    """The mean F1 over every colour, an absent one counting 0 (sklearn's
    ``average="macro"`` with ``zero_division=0`` and all labels given)."""
    k = len(matrix)
    total = 0.0
    for c in range(k):
        tp = matrix[c][c]
        fp = sum(matrix[r][c] for r in range(k)) - tp
        fn = sum(matrix[c]) - tp
        total += 2 * tp / (2 * tp + fp + fn) if tp + fp + fn else 0.0
    return total / k


@dataclass(frozen=True)
class ColourScores:
    """The colour head's numbers, as ``EVAL.json`` and ``R2_EVAL.json``
    keep them."""

    n: int
    correct: int
    accuracy: float
    macro_f1: float
    confusion: list[list[int]]
    green_verdicts: int
    green_correct: int
    red_called_green: int

    def as_dict(self) -> dict[str, Any]:
        """The numbers under the offline files' key names."""
        return {
            "n": self.n,
            "correct": self.correct,
            "accuracy": self.accuracy,
            "macro_f1": self.macro_f1,
            "confusion": self.confusion,
            "green_verdicts": self.green_verdicts,
            "green_correct": self.green_correct,
            "red_called_green": self.red_called_green,
        }


def colour_scores(truth: Sequence[int], pred: Sequence[int]) -> ColourScores:
    """Accuracy, macro-F1, confusion and the green counts of ``pred``."""
    m = confusion(truth, pred)
    n = len(truth)
    correct = sum(m[c][c] for c in range(4))
    return ColourScores(
        n=n,
        correct=correct,
        accuracy=correct / n if n else 0.0,
        macro_f1=macro_f1(m),
        confusion=m,
        green_verdicts=sum(m[t][GREEN] for t in range(4)),
        green_correct=m[GREEN][GREEN],
        red_called_green=m[RED][GREEN],
    )


def compare_reference(
    got: ColourScores, reference: Mapping[str, Any]
) -> list[tuple[str, Any, Any]]:
    """``(key, got, expected)`` for every number of ``reference`` that
    :class:`ColourScores` also has and that differs (floats to 1e-9)."""
    mine = got.as_dict()
    out: list[tuple[str, Any, Any]] = []
    for key, expected in reference.items():
        if key not in mine:
            continue
        value = mine[key]
        if isinstance(expected, float) and isinstance(value, float):
            same = abs(expected - value) <= 1e-9
        else:
            same = value == expected
        if not same:
            out.append((key, value, expected))
    return out


def card_dev_reference(card: Mapping[str, Any]) -> dict[str, Any]:
    """The card's ``dev_metrics`` under :class:`ColourScores`' names."""
    d = card.get("dev_metrics") or {}
    keys = (
        "n",
        "accuracy",
        "macro_f1",
        "confusion",
        "green_verdicts",
        "green_correct",
        "red_called_green",
    )
    return {k: d[k] for k in keys if k in d}


def dig(document: Any, steps: Sequence[str]) -> Any:
    """``document`` at the keys ``steps``, in turn; :class:`KeyError` when a
    step is missing. A step may itself hold ``/`` (``"r1/v2/seed_2026"``)."""
    for step in steps:
        if not isinstance(document, Mapping) or step not in document:
            raise KeyError(f"{list(steps)!r}: no {step!r}")
        document = document[step]
    return document


@dataclass(frozen=True)
class Verdict:
    """One dish's verdict: a colour index of :data:`LABELS` and ``unsure``."""

    colour: int
    unsure: bool


def reference_verdicts(
    logits: Mapping[str, FloatArray],
    settings: CardSettings,
    derive: ModuleType,
    decide_module: ModuleType,
    *,
    compose_rule: bool = True,
) -> list[Verdict]:
    """The served rule from raw logits, with the offline code.

    ``derive`` and ``decide_module`` are ``ml/tags/derive.py`` and
    ``ml/tags/decide.py`` (read: ``CHECKS``, ``FLAGS``, ``LABELS``,
    ``soft_tree``). Green stays green only when the calibrated green
    probability is at least ``green_threshold``, the rule head's code starts
    with ``G`` and the soft tree without forbidden combinations says green;
    otherwise it is ``modifiable`` and unsure. With ``compose_rule``, a green
    left standing with a kitchen-check flag at or over its threshold becomes
    ``modifiable`` (not unsure), as the composer does.
    """
    if list(decide_module.LABELS) != list(LABELS):
        raise ValueError("decide.py's colours differ from the served ones")
    colour = np.asarray(logits["colour"], dtype=np.float64)
    n = len(colour)
    if n == 0:
        return []
    pcolour = _softmax(colour / settings.temperature)
    ptype = _softmax(np.asarray(logits["type"], dtype=np.float64))
    pfacts = _sigmoid(np.asarray(logits["facts"], dtype=np.float64))
    pflags = _sigmoid(np.asarray(logits["flags"], dtype=np.float64))
    soft = decide_module.soft_tree(
        ptype, pfacts, pflags, settings.delivery, consistent=True
    ).argmax(1)
    codes = [settings.rule_labels[k] for k in np.asarray(logits["rule"]).argmax(1)]
    check_columns = [j for j, name in enumerate(derive.FLAGS) if name in derive.CHECKS]
    limits = np.array(settings.flag_thresholds)[check_columns]
    has_check = (pflags[:, check_columns] >= limits).any(1)
    head = pcolour.argmax(1)
    out: list[Verdict] = []
    for i in range(n):
        c, unsure = int(head[i]), False
        if c == GREEN and not (
            pcolour[i, GREEN] >= settings.green_threshold
            and codes[i].startswith("G")
            and int(soft[i]) == GREEN
        ):
            c, unsure = YELLOW, True
        if compose_rule and c == GREEN and has_check[i]:
            c = YELLOW
        out.append(Verdict(c, unsure))
    return out


def served_dishes(
    dishes: Sequence[Dish], decisions: Sequence[Decision]
) -> list[AnalysedDish | None]:
    """The composer's answer per row (``None`` for a ``notADish``), through
    :func:`compose_menu` over a menu of one category per row."""
    menu = Menu(
        venue_ref=VenueRef(source="wolt", platform_id="model-eval"),
        currency="ILS",
        fetched_at="1970-01-01T00:00:00.000",
        categories=[
            MenuCategory(id=f"c{i}", name="-", dishes=[d]) for i, d in enumerate(dishes)
        ],
    )
    analysis = compose_menu(
        menu,
        list(decisions),
        engine=keton_engine({"version": "eval"}),
        options=None,
        analysed_at="1970-01-01T00:00:00.000",
    )
    by_id = {d.dish_id: d for d in analysis.dishes}
    return [by_id.get(d.id) for d in dishes]


def served_verdicts(analysed: Sequence[AnalysedDish | None]) -> list[Verdict]:
    """One :class:`Verdict` per row; a missing dish is ``notADish``."""
    return [
        Verdict(LABELS.index("notADish"), False)
        if a is None
        else Verdict(LABELS.index(a.verdict), bool(a.unsure))
        for a in analysed
    ]


def differing(a: Sequence[Verdict], b: Sequence[Verdict]) -> list[int]:
    """The row indices where two verdict lists differ."""
    if len(a) != len(b):
        raise ValueError(f"{len(a)} verdicts against {len(b)}")
    return [i for i, (x, y) in enumerate(zip(a, b, strict=True)) if x != y]


def shape_problems(
    analysed: Sequence[AnalysedDish | None], head_colours: Sequence[str]
) -> list[str]:
    """Rows breaking the wire shape: a ``modifiable`` dish with no
    modification, or a ``notADish`` decision that reached ``dishes``."""
    out: list[str] = []
    for i, (a, colour) in enumerate(zip(analysed, head_colours, strict=True)):
        if a is None:
            continue
        if colour == "notADish":
            out.append(f"row {i}: a notADish item is in dishes")
        if a.verdict == "modifiable" and not (a.modification or "").strip():
            out.append(f"row {i}: modifiable with no modification")
    return out


@dataclass(frozen=True)
class RuleScores:
    """The served rule on one split."""

    n: int
    accuracy: Rate
    macro_f1: float
    confusion: list[list[int]]
    green_precision: Rate
    """Of the dishes shown green, those labelled green."""
    green_recall: Rate
    """Of the dishes labelled green, those still shown green."""
    red_called_green: int
    yellow_called_green: int
    unsure: Rate
    """Of all dishes, those shown as an unsure yellow."""
    unsure_true_green: int
    """Unsure dishes whose label is green (a green lost to the guard)."""
    unsure_true_red: int
    """Unsure dishes whose label is red (a red the guard caught)."""


def rule_scores(truth: Sequence[int], verdicts: Sequence[Verdict]) -> RuleScores:
    """Score ``verdicts`` against the true colours ``truth``."""
    pred = [v.colour for v in verdicts]
    m = confusion(truth, pred)
    n = len(truth)
    unsure = [i for i, v in enumerate(verdicts) if v.unsure]
    shown_green = sum(m[t][GREEN] for t in range(4))
    return RuleScores(
        n=n,
        accuracy=Rate(sum(m[c][c] for c in range(4)), n),
        macro_f1=macro_f1(m),
        confusion=m,
        green_precision=Rate(m[GREEN][GREEN], shown_green),
        green_recall=Rate(m[GREEN][GREEN], sum(m[GREEN])),
        red_called_green=m[RED][GREEN],
        yellow_called_green=m[YELLOW][GREEN],
        unsure=Rate(len(unsure), n),
        unsure_true_green=sum(1 for i in unsure if truth[i] == GREEN),
        unsure_true_red=sum(1 for i in unsure if truth[i] == RED),
    )


def rule_lines(s: RuleScores) -> list[str]:
    """:class:`RuleScores` as printable lines (numbers only)."""
    return [
        f"  dishes                     {s.n}",
        f"  accuracy                   {s.accuracy.text()}",
        f"  macro-F1                   {s.macro_f1:.4f}",
        f"  green precision            {s.green_precision.text()}",
        f"  true greens shown green    {s.green_recall.text()}",
        f"  red called green           {s.red_called_green}",
        f"  yellow called green        {s.yellow_called_green}",
        f"  unsure share               {s.unsure.text()}",
        f"    of them labelled green   {s.unsure_true_green}",
        f"    of them labelled red     {s.unsure_true_red}",
        f"  confusion (rows = label G/Y/R/N, columns = shown) {s.confusion}",
    ]


def rule_dict(s: RuleScores) -> dict[str, Any]:
    """:class:`RuleScores` as JSON numbers."""

    def rate(r: Rate) -> dict[str, Any]:
        low, high = r.interval
        return {"hits": r.hits, "total": r.total, "value": r.value, "ci95": [low, high]}

    return {
        "n": s.n,
        "accuracy": rate(s.accuracy),
        "macro_f1": s.macro_f1,
        "confusion": s.confusion,
        "green_precision": rate(s.green_precision),
        "green_recall": rate(s.green_recall),
        "red_called_green": s.red_called_green,
        "yellow_called_green": s.yellow_called_green,
        "unsure": rate(s.unsure),
        "unsure_true_green": s.unsure_true_green,
        "unsure_true_red": s.unsure_true_red,
    }


def dish_of(row_id: str, text: str) -> Dish:
    """A ``Dish`` for the composer from a training text's name and
    description (blank parts become ``-``)."""
    parts = split_text(text)
    name, description = (parts[1], parts[2]) if parts else ("", "")
    return Dish(
        id=row_id,
        name=name if name.strip() else "-",
        description=description,
        price=0,
        options=[],
    )


# --- the run ----------------------------------------------------------------


def sha256_of(path: Path) -> str:
    """The hex sha256 of a file, read in 1 MiB blocks."""
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def load_offline(ml_tags: Path) -> tuple[ModuleType, ModuleType]:
    """``derive`` and ``decide`` imported from the ``ml/tags`` folder.

    Any ``derive`` or ``decide`` already imported is dropped first, so the
    modules read are this folder's (``decide.py`` imports ``derive`` by
    name).
    """
    folder = str(ml_tags.resolve())
    if folder in sys.path:
        sys.path.remove(folder)
    sys.path.insert(0, folder)
    for name in ("derive", "decide"):
        sys.modules.pop(name, None)
    return importlib.import_module("derive"), importlib.import_module("decide")


def _read_jsonl(path: Path) -> list[dict[str, Any]]:
    with path.open(encoding="utf-8") as handle:
        return [json.loads(line) for line in handle if line.strip()]


def _arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="Score the served Keton path against the offline evaluation."
    )
    p.add_argument("--bundle", type=Path, required=True, help="the bundle folder")
    p.add_argument("--data", type=Path, required=True, help="train_data.jsonl")
    p.add_argument("--split", choices=SPLITS, required=True)
    p.add_argument(
        "--outputs",
        type=Path,
        help="the run's saved logits (npz); required unless --ablate",
    )
    p.add_argument(
        "--ablate",
        choices=tuple(ABLATIONS),
        default="none",
        help="empty these fields of every text first (skips checks 1-3 and 8)",
    )
    p.add_argument(
        "--outputs-rows",
        type=Path,
        help="the rows file whose r2_eval.py order an npz without ids follows",
    )
    p.add_argument("--approved", type=Path, help="APPROVED_170.json (for gold)")
    p.add_argument(
        "--ml-tags", type=Path, required=True, help="the folder of derive.py"
    )
    p.add_argument("--menus", type=Path, help="raw Wolt assortments, <slug>.json")
    p.add_argument("--expect", type=Path, help="the offline numbers (JSON)")
    p.add_argument("--expect-key", nargs="+", help="the keys to the split's entry")
    p.add_argument("--batch-size", type=int, default=8)
    p.add_argument("--threads", type=int, default=0)
    p.add_argument("--json-out", type=Path, help="write every number as JSON")
    p.add_argument(
        "--show-text",
        type=int,
        default=0,
        help="print the texts of this many differing rows (default none)",
    )
    return p.parse_args(argv)


def main(argv: Sequence[str] | None = None, out: TextIO = sys.stdout) -> int:
    """Run the checks; 0 when every required one passes, 1 when one fails,
    2 on a usage error."""
    from app.model.runtime import load_bundle

    a = _arguments(argv)
    say: Callable[[str], None] = lambda line: print(line, file=out, flush=True)  # noqa: E731
    if a.split == "gold" and a.approved is None:
        say("--approved is required for gold")
        return 2
    if (a.expect is None) != (a.expect_key is None):
        say("--expect and --expect-key go together")
        return 2
    ablated = a.ablate != "none"
    if not ablated and a.outputs is None:
        say("--outputs is required unless --ablate")
        return 2
    failures: list[str] = []
    result: dict[str, Any] = {"split": a.split, "ablate": a.ablate}

    card = json.loads((a.bundle / "model_card.json").read_text(encoding="utf-8"))
    onnx_sha = sha256_of(a.bundle / "model.onnx")
    tok_sha = sha256_of(a.bundle / "tokenizer.json")
    say(f"bundle {card.get('name')} {card.get('version')} ({card.get('mode')})")
    say(f"  model.onnx sha256      {onnx_sha}")
    say(f"  tokenizer.json sha256  {tok_sha}")
    run_name, text_format = (
        dig(card, ["training", "run"]),
        card.get("text_format_version"),
    )
    say(f"  run {run_name}, text format {text_format}")
    say(f"  precision {card.get('precision')}")
    if onnx_sha != dig(card, ["onnx", "sha256"]) or tok_sha != dig(
        card, ["tokenizer", "sha256"]
    ):
        failures.append("bundle checksum differs from its card")
        say("  FAIL: a checksum differs from the card")
    result["bundle"] = {
        "version": card.get("version"),
        "precision": card.get("precision"),
        "onnx_sha256": onnx_sha,
        "tokenizer_sha256": tok_sha,
    }

    gold = (
        gold_ids(json.loads(a.approved.read_text(encoding="utf-8")))
        if a.approved
        else set()
    )
    rows = pick_rows(_read_jsonl(a.data), a.split, gold)
    ids = [str(r["id"]) for r in rows]
    texts = [str(r["text"]) for r in rows]
    truth = [
        LABELS.index(r["v2" if card["label_set"] == "v2" else "v3"][0]) for r in rows
    ]
    say(f"split {a.split}: {len(rows)} rows")
    result["rows"] = len(rows)
    if ablated:
        texts = [ablate_text(t, ABLATIONS[a.ablate]) for t in texts]
        say(
            f"ablation {a.ablate}: emptied {', '.join(ABLATIONS[a.ablate])}; "
            "checks 1, 2, 3 and 8 compare with the full text and are skipped"
        )

    # 1. text
    built: list[ServedText] = []
    if a.menus is not None and not ablated:
        menus_dir: Path = a.menus

        cache: dict[str, object | None] = {}

        def load_menu(slug: str) -> object | None:
            if slug not in cache:
                path = menus_dir / f"{slug}.json"
                cache[slug] = (
                    json.loads(path.read_text(encoding="utf-8"))
                    if path.is_file()
                    else None
                )
            return cache[slug]

        built = served_texts(ids, load_menu)
        status = Counter(b.status for b in built)
        diffs = [
            (i, text_difference(texts[i], b.text))
            for i, b in enumerate(built)
            if b.text is not None and b.text != texts[i]
        ]
        kinds: Counter[str] = Counter()
        for _, d in diffs:
            for name, kind in d.items():
                if kind != "equal":
                    kinds[f"{name}: {kind}"] += 1
        say("1. text (served from the raw Wolt file against the training text)")
        for key, count in sorted(status.items()):
            say(f"  {key:28} {count}")
        say(f"  differing rows             {len(diffs)} of {status['built']}")
        for key, count in kinds.most_common():
            say(f"    {key:40} {count}")
        for i, d in diffs[:10]:
            say(f"    {ids[i]}  {d}")
        for i, _ in diffs[: a.show_text]:
            say(f"    training: {texts[i]!r}\n    served:   {built[i].text!r}")
        if diffs:
            failures.append(f"text: {len(diffs)} rows differ")
        result["text"] = {
            "status": dict(status),
            "differing": len(diffs),
            "kinds": dict(kinds),
            "differing_fields_per_row": dict(
                Counter(
                    ", ".join(sorted(k for k, v in d.items() if v != "equal"))
                    for _, d in diffs
                )
            ),
        }

    # 2. logits
    # The int8 graph of #508 is scored too; the header names the precision.
    runtime = load_bundle(
        a.bundle,
        batch_size=a.batch_size,
        threads=a.threads,
        precisions=("fp32", "int8"),
    )
    settings = runtime.card_settings
    say(f"2. logits ({len(texts)} texts through the runtime)")
    served = {h: np.asarray(x, np.float64) for h, x in runtime.infer(texts).items()}
    served_colour = colour_scores(truth, list(served["colour"].argmax(1)))
    saved: dict[str, FloatArray] = {}
    if not ablated:
        with np.load(a.outputs) as npz:
            saved_npz = {k: npz[k] for k in npz.files}
        order = (
            r2_eval_ids(_read_jsonl(a.outputs_rows), gold) if a.outputs_rows else None
        )
        saved = align_saved(saved_npz, order, ids)
        parity = logit_parity(served, saved, settings)
        for hp in parity:
            extra = (
                ""
                if hp.threshold_changes is None
                else f", {hp.threshold_changes} cells change at the thresholds"
            )
            say(
                f"  {hp.head:7} max |diff| {hp.max_abs_diff:.3g}, "
                f"argmax changes {hp.argmax_changes}{extra}"
            )
            if hp.argmax_changes:
                failures.append(
                    f"logits: {hp.head} argmax changes on {hp.argmax_changes} rows"
                )
        missing_heads = [h for h in HEADS if h not in saved]
        if missing_heads:
            say(f"  no saved logits for {missing_heads}: not compared")
        result["logits"] = {
            "parity": [hp.__dict__ for hp in parity],
            "heads_not_saved": missing_heads,
        }

        # 3. reproduction
        offline = colour_scores(truth, list(saved["colour"].argmax(1)))
        reference: Mapping[str, Any] | None = None
        if a.expect is not None:
            reference = dig(
                json.loads(a.expect.read_text(encoding="utf-8")), a.expect_key
            )
        elif a.split == "dev":
            reference = card_dev_reference(card)
        say("3. reproduction (colour head, saved logits, temperature applied)")
        say(
            f"  accuracy {offline.correct}/{offline.n} = {offline.accuracy:.4f}, "
            f"macro-F1 {offline.macro_f1:.4f}"
        )
        say(
            f"  green {offline.green_correct}/{offline.green_verdicts}, "
            f"red called green {offline.red_called_green}"
        )
        say(f"  confusion {offline.confusion}")
        if served_colour != offline:
            failures.append("reproduction: the served colour head scores differently")
            say("  FAIL: the served colour head scores differently from the saved one")
        if reference is not None:
            wrong = compare_reference(offline, reference)
            checked = sorted(set(reference) & set(offline.as_dict()))
            say(
                f"  against the reference: {checked}: {'equal' if not wrong else wrong}"
            )
            if wrong:
                failures.append(f"reproduction: {wrong}")
        result["reproduction"] = {
            "saved": offline.as_dict(),
            "reference": dict(reference or {}),
        }

    # 4-5. reference and served verdicts
    derive_module, decide_module = load_offline(a.ml_tags)
    decisions = decide(served, settings)
    dishes = [dish_of(i, t) for i, t in zip(ids, texts, strict=True)]
    analysed = served_dishes(dishes, decisions)
    mine = served_verdicts(analysed)
    ref = reference_verdicts(served, settings, derive_module, decide_module)
    ref_guard_only = reference_verdicts(
        served, settings, derive_module, decide_module, compose_rule=False
    )
    bad = differing(mine, ref)
    compose_changed = len(differing(ref, ref_guard_only))
    say("4-5. served verdicts against the reference (same served logits)")
    say(f"  differing dishes           {len(bad)} of {len(ids)}")
    say(f"  greens the composer's check-flag rule turns yellow: {compose_changed}")
    for i in bad:
        say(f"    {ids[i]}: served {mine[i]}, reference {ref[i]}")
    if bad:
        failures.append(f"verdicts: {len(bad)} dishes differ from the reference")
    result["verdicts"] = {
        "differing": len(bad),
        "composer_check_flag_rule_changed": compose_changed,
    }
    if saved:
        hybrid = {h: saved.get(h, served[h]) for h in HEADS}
        ref_saved = reference_verdicts(hybrid, settings, derive_module, decide_module)
        saved_bad = differing(mine, ref_saved)
        say(
            "  against the reference on the saved PyTorch logits: "
            f"{len(saved_bad)} differ"
        )
        result["verdicts"]["differing_against_saved_logits"] = len(saved_bad)
        result["verdicts"]["saved_heads_used"] = sorted(saved)

    # 6. scores
    scores = rule_scores(truth, mine)
    say(
        "6. the served rule "
        + ("(training text)" if not ablated else f"(text ablated: {a.ablate})")
    )
    for line in rule_lines(scores):
        say(line)
    result["served_rule"] = rule_dict(scores)
    result["head_argmax"] = served_colour.as_dict()

    # 7. shape
    problems = shape_problems(analysed, [d.colour for d in decisions])
    say(f"7. shape: {len(problems)} problems")
    for problem in problems:
        say(f"  {problem}")
    if problems:
        failures.append(f"shape: {len(problems)} problems")
    result["shape_problems"] = len(problems)

    # 8. end to end on the served text
    if built:
        redo = [
            i for i, b in enumerate(built) if b.text is not None and b.text != texts[i]
        ]
        say(f"8. end to end: {len(redo)} rows run again on the served text")
        if redo:
            served_text_logits = runtime.infer([str(built[i].text) for i in redo])
            redo_decisions = decide(served_text_logits, settings)
            redo_dishes = [built[i].dish or dishes[i] for i in redo]
            redo_mine = served_verdicts(served_dishes(redo_dishes, redo_decisions))
            e2e = list(mine)
            for k, i in enumerate(redo):
                e2e[i] = redo_mine[k]
            changed = differing(mine, e2e)
            right_to_wrong = sum(
                1 for i in changed if mine[i].colour == truth[i] != e2e[i].colour
            )
            wrong_to_right = sum(
                1 for i in changed if mine[i].colour != truth[i] == e2e[i].colour
            )
            say(f"  verdicts that change       {len(changed)}")
            say(f"    right to wrong           {right_to_wrong}")
            say(f"    wrong to right           {wrong_to_right}")
            e2e_scores = rule_scores(truth, e2e)
            for line in rule_lines(e2e_scores):
                say(line)
            result["end_to_end"] = {
                "rows_rerun": len(redo),
                "verdicts_changed": len(changed),
                "right_to_wrong": right_to_wrong,
                "wrong_to_right": wrong_to_right,
                "served_rule": rule_dict(e2e_scores),
            }

    say("")
    say("PASS" if not failures else "FAIL: " + "; ".join(failures))
    result["failures"] = failures
    if a.json_out is not None:
        a.json_out.write_text(json.dumps(result, indent=1) + "\n", encoding="utf-8")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
