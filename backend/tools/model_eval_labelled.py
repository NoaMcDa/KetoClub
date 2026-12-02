"""Score Keton and the rule engine on labelled dishes of saved menus (#550).

``tools/model_eval.py`` (#533) scores the served path on the training rows.
This person-run tool scores it on dishes that were never training rows:
menus collected for a measurement (#550's English menus, #504's other
sources), saved as ``Menu`` JSON, with our own labels. It runs exactly what
the server runs for a menu (``app.services.keton_classify``): the converter
of the menu's source (``app.model.sources.converter_for``), the dish text
(#521), the runtime (#522), ``decide`` (#517) and the composer (#524); a
dish whose input does not validate takes the rule engine's verdict, as the
server does. The rule engine (``classify_heuristic``) is scored on the same
dishes beside it.

It makes no network call and calls no model but the local bundle. Every
data path is an argument; the inputs live under ``ml/`` (not in git)::

    cd backend
    uv run python tools/model_eval_labelled.py \\
        --bundle bundle/keton-0.4 \\
        --menus ../ml/eval_english/menus \\
        --labels ../ml/eval_english/labels.jsonl \\
        --pairs ../ml/eval_english/pairs.jsonl \\
        --json-out ../ml/eval_english/results.json

The inputs:

* ``--menus``: a folder of ``<stem>.json`` files, each one ``Menu`` as its
  wire JSON (``app.keto.models.to_json``). A dish is addressed by the key
  ``<stem>/<dish id>``.
* ``--labels``: one JSON line per labelled dish, ``{"key": ..., "verdict":
  "orderAsIs" | "modifiable" | "nonKeto" | "notADish"}``, with an optional
  ``"group"`` (any name, for example ``food`` or ``drink``) to score apart.
* ``--pairs`` (optional): one JSON line per other version of a labelled
  dish, ``{"key": ..., "of": <labelled key>, "tag": ...}``, for example the
  same dish in another language. Each tag is scored against the labels of
  the dishes it stands for, and its verdicts are compared with theirs.

It prints numbers only, never dish text: for all labelled dishes, then per
source and per group, Keton's served rule and the rule engine with
accuracy, macro-F1, green precision, red called green and the unsure share
(each with a 95% Wilson interval); then, per pair tag, the verdicts that
change and the other versions scored alone against the same labels.
``--json-out`` writes the numbers and one row per dish (its key,
label and both engines' answers, Keton's facts and flags; no text).
"""

import argparse
import json
import sys
from collections import Counter, defaultdict
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final, TextIO

import numpy.typing as npt

# ``model_eval`` sits beside this file; mypy and a script run both read the
# tools as top-level modules (as ``tools/model_int8.py`` does).
sys.path.insert(0, str(Path(__file__).resolve().parent))

from model_eval import (  # noqa: E402
    Rate,
    RuleScores,
    Verdict,
    rule_dict,
    rule_lines,
    rule_scores,
)

from app.keto.heuristic import classify_heuristic  # noqa: E402
from app.keto.models import AnalysisOptionsSnapshot, Dish, Menu  # noqa: E402
from app.model.compose import compose_dish  # noqa: E402
from app.model.decision import LABELS, CardSettings, Decision, decide  # noqa: E402
from app.model.dish_input import KetonDishInput  # noqa: E402
from app.model.dish_text import dish_text  # noqa: E402
from app.model.sources import converter_for  # noqa: E402

OPTIONS: Final = AnalysisOptionsSnapshot(net_carb_limit_grams=6, dietary_constraints=[])
"""The options the rule engine runs under: the app's defaults (6 g, no
dietary rule). Keton's verdicts do not read them (#526)."""

_ANALYSED_AT: Final = "1970-01-01T00:00:00.000"

NOT_A_DISH: Final = LABELS.index("notADish")


# --- inputs -----------------------------------------------------------------


@dataclass(frozen=True)
class Label:
    """One labelled dish."""

    key: str
    colour: int
    """An index of :data:`LABELS`."""
    group: str | None = None


@dataclass(frozen=True)
class Pair:
    """Another version of the labelled dish ``of``, scored under ``tag``."""

    key: str
    of: str
    tag: str


def split_key(key: str) -> tuple[str, str]:
    """``(menu stem, dish id)`` of ``<stem>/<dish id>``; :class:`ValueError`
    when either part is empty."""
    stem, _, dish_id = key.partition("/")
    if not stem or not dish_id:
        raise ValueError(f"key {key!r} is not <menu stem>/<dish id>")
    return stem, dish_id


def _objects(lines: Iterable[str], what: str) -> list[tuple[int, dict[str, Any]]]:
    out: list[tuple[int, dict[str, Any]]] = []
    for number, line in enumerate(lines, 1):
        if not line.strip():
            continue
        try:
            value = json.loads(line)
        except json.JSONDecodeError:
            raise ValueError(f"{what} line {number} is not JSON") from None
        if not isinstance(value, dict):
            raise ValueError(f"{what} line {number} is not an object")
        out.append((number, value))
    return out


def read_labels(lines: Iterable[str]) -> list[Label]:
    """The labels file, in order. :class:`ValueError` (naming the line, never
    its text) on a line without a string ``key``, a verdict outside
    :data:`LABELS`, a non-string ``group`` or a repeated key."""
    out: list[Label] = []
    seen: set[str] = set()
    for number, row in _objects(lines, "labels"):
        key, verdict, group = row.get("key"), row.get("verdict"), row.get("group")
        if not isinstance(key, str) or verdict not in LABELS:
            raise ValueError(f"labels line {number}: needs a key and a verdict")
        if group is not None and not isinstance(group, str):
            raise ValueError(f"labels line {number}: group must be a string")
        if key in seen:
            raise ValueError(f"labels line {number}: repeats a key")
        split_key(key)
        seen.add(key)
        out.append(Label(key, LABELS.index(verdict), group))
    return out


def read_pairs(lines: Iterable[str], labelled: Iterable[str]) -> list[Pair]:
    """The pairs file, in order. :class:`ValueError` on a line without string
    ``key``, ``of`` and ``tag``, or whose ``of`` is not a labelled key."""
    known = set(labelled)
    out: list[Pair] = []
    for number, row in _objects(lines, "pairs"):
        key, of, tag = row.get("key"), row.get("of"), row.get("tag")
        if not (isinstance(key, str) and isinstance(of, str) and isinstance(tag, str)):
            raise ValueError(f"pairs line {number}: needs key, of and tag")
        if of not in known:
            raise ValueError(f"pairs line {number}: 'of' is not a labelled key")
        split_key(key)
        out.append(Pair(key, of, tag))
    return out


def read_menus(folder: Path, stems: Iterable[str]) -> dict[str, Menu]:
    """Each needed ``<stem>.json`` of ``folder`` as a ``Menu``."""
    return {
        stem: Menu.model_validate(
            json.loads((folder / f"{stem}.json").read_text(encoding="utf-8"))
        )
        for stem in sorted(set(stems))
    }


# --- the two engines --------------------------------------------------------


@dataclass(frozen=True)
class Answer:
    """One engine's answer for one dish."""

    verdict: Verdict
    decision: Decision | None = None
    """Keton's decision; ``None`` for the rule engine, and for a dish whose
    input did not validate (the rule engine answered it)."""


def first_dishes(menu: Menu) -> dict[str, Dish]:
    """Each dish id of ``menu`` to its first dish."""
    out: dict[str, Dish] = {}
    for dish in menu.all_dishes():
        out.setdefault(dish.id, dish)
    return out


def rule_answers(menu: Menu) -> dict[str, Answer]:
    """The rule engine over ``menu``, per dish id (first occurrence). It has
    no ``notADish`` and no unsure."""
    analysis = classify_heuristic(menu, OPTIONS, analysed_at=_ANALYSED_AT)
    out: dict[str, Answer] = {}
    for dish, analysed in zip(menu.all_dishes(), analysis.dishes, strict=True):
        out.setdefault(dish.id, Answer(Verdict(LABELS.index(analysed.verdict), False)))
    return out


Infer = Callable[[Sequence[str]], Mapping[str, npt.ArrayLike]]
"""``runtime.infer``: texts to raw logits per head."""


def keton_answers(
    menu: Menu,
    wanted: Iterable[str],
    infer: Infer,
    settings: CardSettings,
    rules: Mapping[str, Answer],
) -> dict[str, Answer]:
    """Keton's served answer for each ``wanted`` dish id of ``menu``.

    The converter of the menu's source builds every dish's input, as the
    server does; only the wanted dishes are inferred. A wanted dish whose
    input did not validate, or a menu whose source has no converter, takes
    the rule engine's answer from ``rules``. A ``notADish`` decision is the
    ``notADish`` verdict (the composer leaves it out of ``dishes``).
    """
    want = list(dict.fromkeys(wanted))
    converter = converter_for(menu.venue_ref.source)
    inputs: dict[str, KetonDishInput | None] = {}
    if converter is not None:
        for dish_id, dish_input in converter(menu):
            valid = dish_input if isinstance(dish_input, KetonDishInput) else None
            inputs.setdefault(dish_id, valid)
    ready = [(d, i) for d in want if (i := inputs.get(d)) is not None]
    out = {d: rules[d] for d in want if inputs.get(d) is None}
    if not ready:
        return out
    decisions = decide(infer([dish_text(i) for _, i in ready]), settings)
    dishes = first_dishes(menu)
    for (dish_id, _), decision in zip(ready, decisions, strict=True):
        analysed = compose_dish(dishes[dish_id], decision)
        verdict = (
            Verdict(NOT_A_DISH, False)
            if analysed is None
            else Verdict(LABELS.index(analysed.verdict), bool(analysed.unsure))
        )
        out[dish_id] = Answer(verdict, decision)
    return out


# --- scores -----------------------------------------------------------------


@dataclass(frozen=True)
class PairChanges:
    """One pair tag: the verdicts that change with the version alone."""

    tag: str
    n: int
    changed: int
    """Pairs whose colour differs between the two versions."""
    right_to_wrong: int
    """The labelled version is right, the other wrong."""
    wrong_to_right: int
    unsure_changed: int
    """Pairs whose unsure mark alone differs (same colour)."""
    original: Rate
    """Accuracy of the labelled versions of these pairs."""
    other: Rate
    """Accuracy of the other versions, against the same labels."""


def pair_changes(
    tag: str,
    truth: Sequence[int],
    original: Sequence[Verdict],
    other: Sequence[Verdict],
) -> PairChanges:
    """Compare two parallel verdict lists for the same dishes."""
    if not len(truth) == len(original) == len(other):
        raise ValueError("pair lists differ in length")
    changed = [i for i in range(len(truth)) if original[i].colour != other[i].colour]
    return PairChanges(
        tag=tag,
        n=len(truth),
        changed=len(changed),
        right_to_wrong=sum(
            1 for i in changed if original[i].colour == truth[i] != other[i].colour
        ),
        wrong_to_right=sum(
            1 for i in changed if original[i].colour != truth[i] == other[i].colour
        ),
        unsure_changed=sum(
            1
            for i in range(len(truth))
            if original[i].colour == other[i].colour
            and original[i].unsure != other[i].unsure
        ),
        original=Rate(
            sum(v.colour == t for v, t in zip(original, truth, strict=True)), len(truth)
        ),
        other=Rate(
            sum(v.colour == t for v, t in zip(other, truth, strict=True)), len(truth)
        ),
    )


def pair_lines(p: PairChanges) -> list[str]:
    """:class:`PairChanges` as printable lines."""
    return [
        f"  pairs                      {p.n}",
        f"  colour changes             {p.changed}",
        f"    right to wrong           {p.right_to_wrong}",
        f"    wrong to right           {p.wrong_to_right}",
        f"  unsure mark changes        {p.unsure_changed}",
        f"  accuracy, labelled version {p.original.text()}",
        f"  accuracy, other version    {p.other.text()}",
    ]


def sections(
    labels: Sequence[Label], source_of: Mapping[str, str]
) -> list[tuple[str, list[int]]]:
    """``(title, label indices)``: all, then each source, then each group."""
    out = [("all", list(range(len(labels))))]
    by_source: dict[str, list[int]] = defaultdict(list)
    by_group: dict[str, list[int]] = defaultdict(list)
    for i, label in enumerate(labels):
        by_source[source_of[label.key]].append(i)
        if label.group is not None:
            by_group[label.group].append(i)
    out += [(f"source {s}", ix) for s, ix in sorted(by_source.items())]
    out += [(f"group {g}", ix) for g, ix in sorted(by_group.items())]
    return out


def _decision_row(decision: Decision | None) -> dict[str, Any] | None:
    if decision is None:
        return None
    return {
        "head_colour": decision.head_colour,
        "colour": decision.colour,
        "confidence": decision.confidence,
        "item_type": decision.item_type,
        "rule_code": decision.rule_code,
        "facts": list(decision.facts),
        "flags": list(decision.flags),
    }


# --- the run ----------------------------------------------------------------


def _arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="Score Keton and the rule engine on labelled saved menus."
    )
    p.add_argument("--bundle", type=Path, required=True, help="the bundle folder")
    p.add_argument("--menus", type=Path, required=True, help="Menu JSON files")
    p.add_argument("--labels", type=Path, required=True, help="labels JSONL")
    p.add_argument("--pairs", type=Path, help="other versions of labelled dishes")
    p.add_argument("--batch-size", type=int, default=8)
    p.add_argument("--threads", type=int, default=0)
    p.add_argument("--json-out", type=Path, help="write the numbers and dish rows")
    return p.parse_args(argv)


def main(argv: Sequence[str] | None = None, out: TextIO = sys.stdout) -> int:
    """Score; 0 on success, 2 on an input error (named, without text)."""
    from app.model.runtime import load_bundle

    a = _arguments(argv)
    say: Callable[[str], None] = lambda line: print(line, file=out, flush=True)  # noqa: E731
    try:
        labels = read_labels(a.labels.read_text(encoding="utf-8").splitlines())
        pairs = (
            read_pairs(
                a.pairs.read_text(encoding="utf-8").splitlines(),
                (x.key for x in labels),
            )
            if a.pairs
            else []
        )
        keys = [x.key for x in labels] + [p.key for p in pairs]
        menus = read_menus(a.menus, (split_key(k)[0] for k in keys))
        for key in keys:
            stem, dish_id = split_key(key)
            if dish_id not in first_dishes(menus[stem]):
                raise ValueError(f"no dish {dish_id!r} in menu {stem!r}")
    except (OSError, ValueError) as error:
        say(f"input error: {error}")
        return 2

    runtime = load_bundle(a.bundle, batch_size=a.batch_size, threads=a.threads)
    card = runtime.card_settings
    say(f"bundle {runtime.version}: {len(labels)} labelled dishes, {len(pairs)} pairs")
    wanted: dict[str, list[str]] = defaultdict(list)
    for key in keys:
        stem, dish_id = split_key(key)
        wanted[stem].append(dish_id)
    keton: dict[str, Answer] = {}
    rules: dict[str, Answer] = {}
    fell_back = 0
    for stem, menu in menus.items():
        by_rule = rule_answers(menu)
        by_keton = keton_answers(menu, wanted[stem], runtime.infer, card, by_rule)
        for dish_id in wanted[stem]:
            rules[f"{stem}/{dish_id}"] = by_rule[dish_id]
            keton[f"{stem}/{dish_id}"] = by_keton[dish_id]
            fell_back += by_keton[dish_id].decision is None
    say(f"dishes answered by the rule engine inside Keton's path: {fell_back}")

    source_of = {k: menus[split_key(k)[0]].venue_ref.source for k in keys}
    result: dict[str, Any] = {"bundle": runtime.version, "sections": {}, "pairs": {}}
    for title, index in sections(labels, source_of):
        truth = [labels[i].colour for i in index]
        k_scores: RuleScores = rule_scores(
            truth, [keton[labels[i].key].verdict for i in index]
        )
        r_scores: RuleScores = rule_scores(
            truth, [rules[labels[i].key].verdict for i in index]
        )
        say(f"== {title}: Keton (served rule)")
        for line in rule_lines(k_scores):
            say(line)
        say(f"== {title}: rule engine")
        for line in rule_lines(r_scores):
            say(line)
        result["sections"][title] = {
            "keton": rule_dict(k_scores),
            "rules": rule_dict(r_scores),
        }

    colour_of = {x.key: x.colour for x in labels}
    for tag in sorted({p.tag for p in pairs}):
        mine = [p for p in pairs if p.tag == tag]
        truth = [colour_of[p.of] for p in mine]
        result["pairs"][tag] = {}
        for engine, answers in (("keton", keton), ("rules", rules)):
            other = [answers[p.key].verdict for p in mine]
            changes = pair_changes(
                tag, truth, [answers[p.of].verdict for p in mine], other
            )
            say(f"== pairs {tag}: {engine}")
            for line in pair_lines(changes):
                say(line)
            other_scores = rule_scores(truth, other)
            say(f"== pairs {tag}: {engine}, the other versions scored alone")
            for line in rule_lines(other_scores):
                say(line)
            result["pairs"][tag][engine] = {
                "other_scores": rule_dict(other_scores),
                "n": changes.n,
                "changed": changes.changed,
                "right_to_wrong": changes.right_to_wrong,
                "wrong_to_right": changes.wrong_to_right,
                "unsure_changed": changes.unsure_changed,
                "accuracy_original": changes.original.hits,
                "accuracy_other": changes.other.hits,
            }

    if a.json_out is not None:
        pair_of = {p.key: p for p in pairs}
        group_of = {x.key: x.group for x in labels}
        result["dishes"] = [
            {
                "key": key,
                "label": LABELS[colour_of[pair_of[key].of if key in pair_of else key]],
                "pair_of": pair_of[key].of if key in pair_of else None,
                "tag": pair_of[key].tag if key in pair_of else None,
                "group": group_of.get(key),
                "source": source_of[key],
                "keton": LABELS[keton[key].verdict.colour],
                "keton_unsure": keton[key].verdict.unsure,
                "keton_decision": _decision_row(keton[key].decision),
                "rules": LABELS[rules[key].verdict.colour],
            }
            for key in keys
        ]
        result["counts"] = dict(Counter(source_of.values()))
        a.json_out.write_text(json.dumps(result, indent=1) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
