"""Tests for ``tools/model_int8.py`` (#508): the recipes, the card, the
verdict comparison and the threshold search, with no real bundle. The one
end-to-end test quantises the tiny stand-in bundle of ``keton_bundle.py``."""

import json
from pathlib import Path
from types import SimpleNamespace

import pytest

from app.model.decision import LABELS
from app.model.runtime import BundleError, load_bundle
from tests.keton_bundle import build_bundle, seal_bundle
from tools.model_int8 import (
    RECIPES,
    Rate,
    Verdict,
    head_nodes,
    int8_card,
    main,
    op_types,
    quantise_arguments,
    restoring_threshold,
    threshold_grid,
    verdict_changes,
)

G, Y, R = (LABELS.index(c) for c in ("orderAsIs", "modifiable", "nonKeto"))


def _node(name: str, op: str, inputs: list[str], outputs: list[str]) -> object:
    return SimpleNamespace(name=name, op_type=op, input=inputs, output=outputs)


def test_op_types_leave_out_the_kept_ones() -> None:
    default = ["Gather", "MatMul", "Attention"]
    assert op_types(RECIPES["dynamic"], default) == ["Attention", "Gather", "MatMul"]
    assert op_types(RECIPES["dynamic_keep_embedding"], default) == [
        "Attention",
        "MatMul",
    ]


def test_head_nodes_find_the_last_linear_layer_of_each_output() -> None:
    nodes = [
        _node("emb", "Gather", ["E", "ids"], ["x"]),
        _node("enc", "MatMul", ["x", "W0"], ["h"]),
        _node("pool", "ReduceMean", ["h"], ["p"]),
        _node("a_mm", "Gemm", ["p", "Wa", "ba"], ["a"]),
        _node("b_mm", "MatMul", ["p", "Wb"], ["b0"]),
        _node("b_add", "Add", ["b0", "bb"], ["b"]),
    ]
    constants = {"E", "W0", "Wa", "ba", "Wb", "bb"}
    assert head_nodes(nodes, ["a", "b"], constants) == {"a": "a_mm", "b": "b_mm"}


def test_head_nodes_refuse_an_unnamed_or_missing_layer() -> None:
    unnamed = [_node("", "MatMul", ["p", "W"], ["a"])]
    with pytest.raises(ValueError, match="no name"):
        head_nodes(unnamed, ["a"], {"W"})
    # A MatMul of two activations is not a layer with weights.
    no_weight = [_node("m", "MatMul", ["p", "q"], ["a"])]
    with pytest.raises(ValueError, match="no linear layer"):
        head_nodes(no_weight, ["a"], set())


def test_quantise_arguments_follow_the_recipe() -> None:
    heads = {"colour": "c_mm", "rule": "r_mm"}
    plain = quantise_arguments(RECIPES["dynamic"], ["MatMul", "Gather"], heads)
    assert plain == {
        "op_types_to_quantize": ["Gather", "MatMul"],
        "per_channel": False,
        "reduce_range": False,
        "weight_type": "QInt8",
        "nodes_to_exclude": [],
    }
    kept = quantise_arguments(
        RECIPES["dynamic_per_channel_keep_heads"], ["MatMul"], heads
    )
    assert kept["per_channel"] is True
    assert kept["nodes_to_exclude"] == ["c_mm", "r_mm"]
    assert quantise_arguments(RECIPES["dynamic_uint8"], [], {})["weight_type"] == (
        "QUInt8"
    )


def test_the_int8_card_says_int8_and_keeps_the_fp32_numbers_apart() -> None:
    card = {
        "precision": "fp32",
        "temperature": 4.0,
        "green_threshold": 0.82,
        "onnx": {"file": "model.onnx", "sha256": "aa", "bytes": 100},
        "dev_metrics": {"accuracy": 0.9},
        "parity": {"passed": True},
    }
    out = int8_card(
        card,
        onnx_sha256="bb",
        onnx_bytes=30,
        recipe=RECIPES["dynamic"],
        arguments={"per_channel": False},
        libraries={"onnxruntime": "1"},
        seconds=1.23,
    )
    assert out["precision"] == "int8"
    assert out["onnx"] == {"file": "model.onnx", "sha256": "bb", "bytes": 30}
    assert out["temperature"] == 4.0 and out["green_threshold"] == 0.82
    assert "dev_metrics" not in out and "parity" not in out
    assert out["fp32_reference"] == {
        "dev_metrics": {"accuracy": 0.9},
        "parity": {"passed": True},
    }
    q = out["quantisation"]
    assert q["recipe"] == "dynamic" and q["source_onnx_sha256"] == "aa"
    assert card["precision"] == "fp32"  # the input is not changed


def test_verdict_changes_count_the_green_crossings() -> None:
    first = [Verdict(G, False), Verdict(G, False), Verdict(Y, True), Verdict(R, False)]
    second = [Verdict(G, False), Verdict(Y, True), Verdict(G, False), Verdict(Y, False)]
    c = verdict_changes(first, second)
    assert (c.total, c.changed) == (4, 3)
    assert (c.crossing_green, c.into_green, c.out_of_green) == (2, 1, 1)
    assert c.transitions == {
        "orderAsIs -> modifiable?": 1,
        "modifiable? -> orderAsIs": 1,
        "nonKeto -> modifiable": 1,
    }
    assert c.share == Rate(3, 4)
    with pytest.raises(ValueError):
        verdict_changes(first, second[:2])


def test_an_unsure_mark_alone_is_a_change_but_not_a_crossing() -> None:
    c = verdict_changes([Verdict(Y, False)], [Verdict(Y, True)])
    assert (c.changed, c.crossing_green) == (1, 0)


def test_the_grid_holds_the_card_threshold() -> None:
    grid = threshold_grid(0.825)
    assert grid[0] == 0.5 and grid[-1] == 0.99 and 0.825 in grid
    assert grid == sorted(grid) and len(grid) == 51


def test_the_restoring_threshold_is_the_lowest_that_reaches_the_target() -> None:
    sweep = [
        (0.9, Rate(9, 9)),
        (0.8, Rate(8, 10)),
        (0.85, Rate(9, 10)),
        (0.95, Rate(0, 0)),
    ]
    assert restoring_threshold(sweep, 0.9) == 0.85
    assert restoring_threshold(sweep, 0.8) == 0.8
    assert restoring_threshold([(0.95, Rate(0, 0))], 0.5) is None


def test_quantise_writes_an_int8_bundle_a_tool_can_load(tmp_path: Path) -> None:
    source = build_bundle(tmp_path / "fp32")
    seal_bundle(source)
    target = tmp_path / "int8"
    lines: list[str] = []

    class Out:
        def write(self, text: str) -> None:
            lines.append(text)

        def flush(self) -> None:
            pass

    code = main(
        ["quantise", "--bundle", str(source), "--out", str(target)],
        out=Out(),  # type: ignore[arg-type]
    )
    assert code == 0
    card = json.loads((target / "model_card.json").read_text(encoding="utf-8"))
    assert card["precision"] == "int8"
    assert card["onnx"]["bytes"] == (target / "model.onnx").stat().st_size
    assert (target / "tokenizer.json").read_bytes() == (
        source / "tokenizer.json"
    ).read_bytes()
    with pytest.raises(BundleError, match="only 'fp32' is served"):
        load_bundle(target, batch_size=1, threads=1)
    runtime = load_bundle(target, batch_size=1, threads=1, precisions=("fp32", "int8"))
    assert runtime.infer(["steak salad"])["colour"].shape == (1, 4)
