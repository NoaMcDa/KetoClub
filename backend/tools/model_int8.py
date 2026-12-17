"""Quantise Keton's fp32 graph to int8 and score it beside fp32 (#508).

A measuring tool, person-run, for the question of #508: what 8-bit weights
cost Keton in accuracy, size and time. The server's bundle stays fp32: the
runtime opens an int8 card only when a tool asks for it
(``load_bundle(..., precisions=...)``), and the server never does.

It makes no network call, needs no key and calls no model but local
bundles. Nothing private is a default: every path is an argument. CI never
runs it on a real bundle; the tests exercise the pure functions and quantise
the tiny stand-in bundle of ``tests/keton_bundle.py``.

``quantise`` writes an int8 bundle from an fp32 one with ONNX Runtime's
dynamic quantisation (int8 weights; activations quantised per run), in one
of the recipes of :data:`RECIPES`, a copy of the tokenizer and a card that
says ``precision: int8`` and how the graph was made::

    cd backend
    uv run python tools/model_int8.py quantise \\
        --bundle bundle/keton-0.4 --out bundle/keton-0.4-int8 --recipe dynamic

``score`` runs both bundles through the served path (the runtime, ``decide``
and ``compose_menu``, as ``tools/model_eval.py`` steps 4 to 6 do) over one
split of the training rows, with identical settings, and prints the served
rule's numbers for each, the verdicts that differ between them, and how far
the logits moved. On ``dev`` only it also sweeps the int8 green threshold
and names the lowest one that restores fp32's green precision: thresholds
are never chosen on test or gold (``ml/tags/HANDOFF.md``)::

    uv run python tools/model_int8.py score \\
        --fp32 bundle/keton-0.4 --int8 bundle/keton-0.4-int8 \\
        --data ../ml/tags/train_data.jsonl --split dev \\
        --approved ../ml/tags/APPROVED_170.json --json-out dev.json

Numbers only: no dish text is printed or written.
"""

import argparse
import copy
import gc
import hashlib
import json
import shutil
import sys
import time
from collections import Counter
from collections.abc import Callable, Collection, Iterable, Mapping, Sequence
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Any, Final, TextIO

import numpy as np

# ``model_eval`` sits beside this file; mypy and a script run both read the
# tools as top-level modules.
sys.path.insert(0, str(Path(__file__).resolve().parent))

from model_eval import (  # noqa: E402
    GREEN,
    Rate,
    RuleScores,
    Verdict,
    dish_of,
    gold_ids,
    pick_rows,
    rule_dict,
    rule_lines,
    rule_scores,
    served_dishes,
    served_verdicts,
)

from app.model.decision import HEADS, LABELS, CardSettings, decide  # noqa: E402

PRECISIONS: Final[tuple[str, ...]] = ("fp32", "int8")
"""The card precisions this tool opens."""


# --- recipes ----------------------------------------------------------------


@dataclass(frozen=True)
class Recipe:
    """One way of quantising the graph with ``quantize_dynamic``."""

    name: str
    summary: str
    per_channel: bool = False
    """One scale per output channel of a weight instead of one per tensor."""
    unsigned: bool = False
    """``QUInt8`` weights instead of ``QInt8``."""
    keep_ops: tuple[str, ...] = ()
    """Operator types left in fp32 (``Gather`` keeps the token embedding)."""
    keep_heads: bool = False
    """Leave the five heads' last linear layers in fp32."""


RECIPES: Final[dict[str, Recipe]] = {
    r.name: r
    for r in (
        Recipe(
            "dynamic",
            "ONNX Runtime's defaults: int8 weights, one scale per tensor, "
            "every operator type it quantises dynamically",
        ),
        Recipe(
            "dynamic_per_channel",
            "as dynamic, one scale per output channel",
            per_channel=True,
        ),
        Recipe(
            "dynamic_keep_embedding",
            "as dynamic, the token embedding (Gather) left in fp32",
            keep_ops=("Gather",),
        ),
        Recipe(
            "dynamic_keep_heads",
            "as dynamic, the five heads' last linear layers left in fp32",
            keep_heads=True,
        ),
        Recipe(
            "dynamic_per_channel_keep_heads",
            "per channel, the heads' last linear layers left in fp32",
            per_channel=True,
            keep_heads=True,
        ),
        Recipe(
            "dynamic_uint8",
            "as dynamic, unsigned int8 (QUInt8) weights",
            unsigned=True,
        ),
    )
}
"""Every recipe tried, by name."""

LINEAR_OPS: Final[tuple[str, ...]] = ("MatMul", "Gemm")


def op_types(recipe: Recipe, default_ops: Iterable[str]) -> list[str]:
    """The operator types to quantise: ONNX Runtime's dynamic defaults
    (``default_ops``) less the recipe's ``keep_ops``, sorted."""
    return sorted(set(default_ops) - set(recipe.keep_ops))


def head_nodes(
    nodes: Sequence[Any], outputs: Iterable[str], constants: Collection[str]
) -> dict[str, str]:
    """Per graph output, the name of the last linear node (``MatMul`` or
    ``Gemm`` with a constant weight) that feeds it, walking back through
    the producers nearest first.

    ``nodes`` are ONNX ``NodeProto`` (or anything with ``name``,
    ``op_type``, ``input`` and ``output``); ``constants`` the initializer
    names. Raises :class:`ValueError` for an output no such node feeds, or
    a node with no name (``quantize_dynamic`` excludes nodes by name).
    """
    producer = {out: node for node in nodes for out in node.output}
    found: dict[str, str] = {}
    for output in outputs:
        queue, seen = [output], set()
        node_found = None
        while queue and node_found is None:
            name = queue.pop(0)
            node = producer.get(name)
            if node is None or id(node) in seen:
                continue
            seen.add(id(node))
            if node.op_type in LINEAR_OPS and any(i in constants for i in node.input):
                node_found = node
                break
            queue.extend(node.input)
        if node_found is None:
            raise ValueError(f"no linear layer feeds output {output!r}")
        if not node_found.name:
            raise ValueError(f"the linear layer of {output!r} has no name")
        found[output] = str(node_found.name)
    return found


def quantise_arguments(
    recipe: Recipe, default_ops: Iterable[str], heads: Mapping[str, str]
) -> dict[str, Any]:
    """The keyword arguments of ``quantize_dynamic`` for ``recipe``, besides
    the two paths; ``weight_type`` as the ``QuantType`` member's name."""
    return {
        "op_types_to_quantize": op_types(recipe, default_ops),
        "per_channel": recipe.per_channel,
        "reduce_range": False,
        "weight_type": "QUInt8" if recipe.unsigned else "QInt8",
        "nodes_to_exclude": sorted(heads.values()) if recipe.keep_heads else [],
    }


def int8_card(
    card: Mapping[str, Any],
    *,
    onnx_sha256: str,
    onnx_bytes: int,
    recipe: Recipe,
    arguments: Mapping[str, Any],
    libraries: Mapping[str, str],
    seconds: float,
) -> dict[str, Any]:
    """The int8 bundle's card: the fp32 card with ``precision: int8``, the
    new graph's checksum and size, a ``quantisation`` entry saying how it
    was made, and the fp32 card's own measurements (``dev_metrics``,
    ``parity``) moved under ``fp32_reference``: they were not measured on
    this graph. Temperature and thresholds are the fp32 card's, unchanged."""
    out = copy.deepcopy(dict(card))
    out["precision"] = "int8"
    out["onnx"] = {**card["onnx"], "sha256": onnx_sha256, "bytes": onnx_bytes}
    reference = {k: out.pop(k) for k in ("dev_metrics", "parity") if k in out}
    out["fp32_reference"] = reference
    out["quantisation"] = {
        "issue": 508,
        "method": "onnxruntime.quantization.quantize_dynamic",
        "recipe": recipe.name,
        "summary": recipe.summary,
        "arguments": dict(arguments),
        "source_precision": card.get("precision"),
        "source_onnx_sha256": card["onnx"]["sha256"],
        "source_onnx_bytes": card["onnx"].get("bytes"),
        "libraries": dict(libraries),
        "seconds": round(seconds, 1),
        "calibration": "none (dynamic: activations are quantised per run)",
        "card_numbers": "temperature, thresholds and green_threshold are the "
        "fp32 card's, fitted on dev for fp32; not refitted",
        "measuring_only": "the server opens fp32 cards only",
    }
    return out


def sha256_of(path: Path) -> str:
    """The hex sha256 of a file, read in 1 MiB blocks."""
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def quantise(source: Path, target: Path, recipe: Recipe) -> dict[str, Any]:
    """Write the int8 bundle of ``recipe`` from the fp32 bundle ``source``
    into ``target`` and return its card."""
    import onnx
    import onnxruntime
    from onnxruntime.quantization import QuantType, quantize_dynamic
    from onnxruntime.quantization.registry import IntegerOpsRegistry

    card = json.loads((source / "model_card.json").read_text(encoding="utf-8"))
    if card.get("precision") != "fp32":
        raise ValueError(f"the source card's precision is {card.get('precision')!r}")
    graph = onnx.load(str(source / "model.onnx"), load_external_data=False).graph
    heads = (
        head_nodes(
            graph.node,
            [o.name for o in graph.output],
            {i.name for i in graph.initializer},
        )
        if recipe.keep_heads
        else {}
    )
    del graph
    gc.collect()
    arguments = quantise_arguments(recipe, IntegerOpsRegistry, heads)
    target.mkdir(parents=True, exist_ok=True)
    started = time.perf_counter()
    quantize_dynamic(
        source / "model.onnx",
        target / "model.onnx",
        op_types_to_quantize=arguments["op_types_to_quantize"],
        per_channel=arguments["per_channel"],
        reduce_range=arguments["reduce_range"],
        weight_type=getattr(QuantType, arguments["weight_type"]),
        nodes_to_exclude=arguments["nodes_to_exclude"],
    )
    seconds = time.perf_counter() - started
    shutil.copyfile(source / "tokenizer.json", target / "tokenizer.json")
    model = target / "model.onnx"
    new_card = int8_card(
        card,
        onnx_sha256=sha256_of(model),
        onnx_bytes=model.stat().st_size,
        recipe=recipe,
        arguments=arguments,
        libraries={
            "onnx": onnx.__version__,
            "onnxruntime": onnxruntime.__version__,
            "numpy": np.__version__,
        },
        seconds=seconds,
    )
    (target / "model_card.json").write_text(
        json.dumps(new_card, indent=1, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    return new_card


# --- comparing verdicts -------------------------------------------------------


@dataclass(frozen=True)
class VerdictChanges:
    """How two verdict lists over the same dishes differ."""

    total: int
    changed: int
    """Dishes whose colour or unsure mark differs."""
    crossing_green: int
    """Changed dishes shown green by one list and not by the other."""
    into_green: int
    """Not green in the first list, green in the second."""
    out_of_green: int
    """Green in the first list, not green in the second."""
    transitions: dict[str, int]
    """``"<first> -> <second>"`` counts, a colour with ``?`` when unsure."""

    @property
    def share(self) -> Rate:
        """``changed`` of ``total``, with its interval."""
        return Rate(self.changed, self.total)


def _label(v: Verdict) -> str:
    return LABELS[v.colour] + ("?" if v.unsure else "")


def verdict_changes(
    first: Sequence[Verdict], second: Sequence[Verdict]
) -> VerdictChanges:
    """Compare ``first`` (fp32) with ``second`` (int8), dish by dish."""
    if len(first) != len(second):
        raise ValueError(f"{len(first)} verdicts against {len(second)}")
    pairs = [(a, b) for a, b in zip(first, second, strict=True) if a != b]
    into = sum(1 for a, b in pairs if a.colour != GREEN and b.colour == GREEN)
    out = sum(1 for a, b in pairs if a.colour == GREEN and b.colour != GREEN)
    return VerdictChanges(
        total=len(first),
        changed=len(pairs),
        crossing_green=into + out,
        into_green=into,
        out_of_green=out,
        transitions=dict(
            sorted(Counter(f"{_label(a)} -> {_label(b)}" for a, b in pairs).items())
        ),
    )


def changes_dict(c: VerdictChanges) -> dict[str, Any]:
    """:class:`VerdictChanges` as JSON numbers."""
    low, high = c.share.interval
    return {
        "total": c.total,
        "changed": c.changed,
        "share": c.share.value,
        "share_ci95": [low, high],
        "crossing_green": c.crossing_green,
        "into_green": c.into_green,
        "out_of_green": c.out_of_green,
        "transitions": c.transitions,
    }


# --- the green threshold ------------------------------------------------------


def threshold_grid(card_threshold: float) -> list[float]:
    """0.50 to 0.99 by 0.01, and the card's own threshold, sorted."""
    grid = {round(0.5 + k / 100, 2) for k in range(50)}
    grid.add(card_threshold)
    return sorted(grid)


def restoring_threshold(
    sweep: Sequence[tuple[float, Rate]], target: float
) -> float | None:
    """The lowest threshold whose green precision is at least ``target``;
    ``None`` when none reaches it (a threshold that shows no green at all
    has no precision and never counts)."""
    for threshold, rate in sorted(sweep, key=lambda pair: pair[0]):
        if rate.value is not None and rate.value >= target - 1e-12:
            return threshold
    return None


# --- the run ------------------------------------------------------------------


def _read_jsonl(path: Path) -> list[dict[str, Any]]:
    with path.open(encoding="utf-8") as handle:
        return [json.loads(line) for line in handle if line.strip()]


def served(
    logits: Mapping[str, Any], settings: CardSettings, dishes: Sequence[Any]
) -> list[Verdict]:
    """The served verdicts: ``decide`` then ``compose_menu``."""
    return served_verdicts(served_dishes(dishes, decide(logits, settings)))


def logit_drift(
    a: Mapping[str, Any], b: Mapping[str, Any]
) -> dict[str, dict[str, float | int]]:
    """Per head: the largest and the mean absolute difference, and the rows
    whose argmax differs."""
    out: dict[str, dict[str, float | int]] = {}
    for head in HEADS:
        x = np.asarray(a[head], dtype=np.float64)
        y = np.asarray(b[head], dtype=np.float64)
        diff = np.abs(x - y)
        out[head] = {
            "max_abs_diff": float(diff.max()) if diff.size else 0.0,
            "mean_abs_diff": float(diff.mean()) if diff.size else 0.0,
            "argmax_changes": int((x.argmax(1) != y.argmax(1)).sum()) if len(x) else 0,
        }
    return out


def score(a: argparse.Namespace, out: TextIO) -> int:
    """Both bundles over one split; numbers only."""
    from app.model.runtime import load_bundle

    say: Callable[[str], None] = lambda line: print(line, file=out, flush=True)  # noqa: E731
    if a.split == "gold" and a.approved is None:
        say("--approved is required for gold")
        return 2
    gold = (
        gold_ids(json.loads(a.approved.read_text(encoding="utf-8")))
        if a.approved
        else set()
    )
    rows = pick_rows(_read_jsonl(a.data), a.split, gold)
    ids = [str(r["id"]) for r in rows]
    texts = [str(r["text"]) for r in rows]
    dishes = [dish_of(i, t) for i, t in zip(ids, texts, strict=True)]
    result: dict[str, Any] = {
        "split": a.split,
        "rows": len(rows),
        "batch_size": a.batch_size,
        "threads": a.threads,
    }
    logits: dict[str, Any] = {}
    settings: dict[str, CardSettings] = {}
    for label, bundle in (("fp32", a.fp32), ("int8", a.int8)):
        card = json.loads((bundle / "model_card.json").read_text(encoding="utf-8"))
        if card.get("precision") != label:
            say(f"--{label} names a card of precision {card.get('precision')!r}")
            return 2
        runtime = load_bundle(
            bundle, batch_size=a.batch_size, threads=a.threads, precisions=PRECISIONS
        )
        started = time.perf_counter()
        logits[label] = runtime.infer(texts)
        settings[label] = runtime.card_settings
        result[label] = {
            "onnx_sha256": card["onnx"]["sha256"],
            "onnx_bytes": card["onnx"].get("bytes"),
            "recipe": (card.get("quantisation") or {}).get("recipe"),
            "infer_seconds": round(time.perf_counter() - started, 1),
        }
        del runtime
        gc.collect()
    truth = [LABELS.index(r[card["label_set"]][0]) for r in rows]
    say(f"split {a.split}: {len(rows)} rows, batch {a.batch_size}, threads {a.threads}")
    verdicts: dict[str, list[Verdict]] = {}
    scores: dict[str, RuleScores] = {}
    for label in ("fp32", "int8"):
        verdicts[label] = served(logits[label], settings[label], dishes)
        scores[label] = rule_scores(truth, verdicts[label])
        say(f"{label} (recipe {result[label]['recipe']}): the served rule")
        for line in rule_lines(scores[label]):
            say(line)
        result[label]["served_rule"] = rule_dict(scores[label])
    changes = verdict_changes(verdicts["fp32"], verdicts["int8"])
    say("verdicts fp32 -> int8")
    say(f"  changed                    {changes.share.text()}")
    say(f"  crossing green/not green   {changes.crossing_green}")
    say(f"    into green / out of green {changes.into_green} / {changes.out_of_green}")
    for key, count in changes.transitions.items():
        say(f"    {key:30} {count}")
    result["changes"] = changes_dict(changes)
    drift = logit_drift(logits["fp32"], logits["int8"])
    for head, d in drift.items():
        say(
            f"  {head:7} logits max |diff| {d['max_abs_diff']:.3g}, mean "
            f"{d['mean_abs_diff']:.3g}, argmax changes {d['argmax_changes']}"
        )
    result["logit_drift"] = drift

    if a.split == "dev":
        target = scores["fp32"].green_precision
        sweep: list[tuple[float, Rate]] = []
        rows_out = []
        for threshold in threshold_grid(settings["int8"].green_threshold):
            moved = replace(settings["int8"], green_threshold=threshold)
            s = rule_scores(truth, served(logits["int8"], moved, dishes))
            sweep.append((threshold, s.green_precision))
            rows_out.append(
                {
                    "threshold": threshold,
                    "green_precision": rule_dict(s)["green_precision"],
                    "green_recall": rule_dict(s)["green_recall"],
                    "red_called_green": s.red_called_green,
                    "unsure": rule_dict(s)["unsure"],
                }
            )
        restore = (
            restoring_threshold(sweep, target.value)
            if target.value is not None
            else None
        )
        say(f"dev: fp32 green precision {target.text()}")
        say(
            f"  int8 at the card's {settings['int8'].green_threshold}: "
            f"{scores['int8'].green_precision.text()}"
        )
        say(f"  lowest int8 threshold restoring it: {restore}")
        if restore is not None:
            at = next(r for r in rows_out if r["threshold"] == restore)
            say(
                f"    there: green recall {at['green_recall']['hits']}/"
                f"{at['green_recall']['total']}, red called green "
                f"{at['red_called_green']}"
            )
        result["threshold"] = {
            "card": settings["int8"].green_threshold,
            "fp32_green_precision": target.value,
            "restoring": restore,
            "sweep": rows_out,
        }
    if a.json_out is not None:
        a.json_out.write_text(json.dumps(result, indent=1) + "\n", encoding="utf-8")
    return 0


def _arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0] if __doc__ else "")
    sub = p.add_subparsers(dest="command", required=True)
    q = sub.add_parser("quantise", help="write an int8 bundle")
    q.add_argument("--bundle", type=Path, required=True, help="the fp32 bundle")
    q.add_argument("--out", type=Path, required=True, help="the int8 bundle folder")
    q.add_argument("--recipe", choices=sorted(RECIPES), default="dynamic")
    s = sub.add_parser("score", help="fp32 and int8 through the served path")
    s.add_argument("--fp32", type=Path, required=True)
    s.add_argument("--int8", type=Path, required=True)
    s.add_argument("--data", type=Path, required=True, help="train_data.jsonl")
    s.add_argument("--split", choices=("dev", "test", "gold"), required=True)
    s.add_argument("--approved", type=Path, help="APPROVED_170.json (for gold)")
    s.add_argument("--batch-size", type=int, default=1)
    s.add_argument("--threads", type=int, default=0)
    s.add_argument("--json-out", type=Path)
    return p.parse_args(argv)


def main(argv: Sequence[str] | None = None, out: TextIO = sys.stdout) -> int:
    """Run one command; 0 on success, 2 on a usage error."""
    a = _arguments(argv)
    if a.command == "quantise":
        card = quantise(a.bundle, a.out, RECIPES[a.recipe])
        q = card["quantisation"]
        print(
            f"{a.recipe}: {card['onnx']['bytes']:,} bytes "
            f"(from {q['source_onnx_bytes']:,}) in {q['seconds']} s, "
            f"sha256 {card['onnx']['sha256']}",
            file=out,
        )
        print(json.dumps(q["arguments"]), file=out)
        return 0
    return score(a, out)


if __name__ == "__main__":
    sys.exit(main())
