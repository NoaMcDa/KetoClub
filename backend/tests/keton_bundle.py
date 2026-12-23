"""A tiny stand-in Keton bundle for the runtime's tests (#522).

No real bundle is in git (the fp32 graph is 563 MB) and none exists yet, so
:func:`build_bundle` writes one of a few kilobytes into a folder: a graph
with Keton's inputs and five named outputs at the card's widths, a
word-level ``tokenizer.json`` and a ``model_card.json`` in #515's schema.

The graph mean-pools a token embedding under the attention mask and puts one
linear layer per head on top, so its logits depend on every real token and
not on padding: a text scores the same alone and in a padded batch, as the
real encoder does.
"""

import copy
import hashlib
import json
from pathlib import Path
from typing import Any

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper
from tokenizers import Tokenizer, models, pre_tokenizers, processors

_EXAMPLE_CARD = (
    Path(__file__).resolve().parents[2]
    / "ml"
    / "tags"
    / "fixtures"
    / "model_card_example.json"
)

MAX_LENGTH = 32
"""The fixture card's ``max_length``: small, so truncation is cheap to see."""

WORDS = (
    "steak salad egg fries rice bread cheese sauce chicken fish pasta "
    "pizza burger soup cream butter lettuce tomato onion garlic keton"
).split()
"""The fixture tokenizer's vocabulary, besides the special tokens."""

SPECIALS = ("<pad>", "<unk>", "<cls>", "<sep>")
"""Ids 0 to 3: the pad token is id 0, as in the example card."""

DIM = 8


def example_card() -> dict[str, Any]:
    """#515's documented example card, parsed."""
    card: dict[str, Any] = json.loads(_EXAMPLE_CARD.read_text(encoding="utf-8"))
    return card


def head_widths(card: dict[str, Any]) -> dict[str, int]:
    """Each output's width from the card's label lists, in graph order."""
    return {o["name"]: len(o["labels"]) for o in card["outputs"]}


def build_tokenizer() -> Tokenizer:
    """A word-level tokenizer that wraps each text in ``<cls> … <sep>``."""
    vocab = {token: i for i, token in enumerate((*SPECIALS, *WORDS))}
    tokenizer = Tokenizer(models.WordLevel(vocab, unk_token="<unk>"))
    tokenizer.pre_tokenizer = pre_tokenizers.Whitespace()
    tokenizer.post_processor = processors.TemplateProcessing(
        single="<cls> $A <sep>",
        special_tokens=[("<cls>", 2), ("<sep>", 3)],
    )
    return tokenizer


def build_graph(widths: dict[str, int], vocab_size: int) -> onnx.ModelProto:
    """Embedding, masked mean pooling and one linear layer per output."""
    rng = np.random.default_rng(522)
    initializers = [
        numpy_helper.from_array(
            rng.normal(size=(vocab_size, DIM)).astype(np.float32), "embedding"
        ),
        numpy_helper.from_array(np.array([2], dtype=np.int64), "axis2"),
        numpy_helper.from_array(np.array([1], dtype=np.int64), "axis1"),
    ]
    nodes = [
        helper.make_node("Gather", ["embedding", "input_ids"], ["embedded"]),
        helper.make_node("Cast", ["attention_mask"], ["maskf"], to=TensorProto.FLOAT),
        helper.make_node("Unsqueeze", ["maskf", "axis2"], ["mask3"]),
        helper.make_node("Mul", ["embedded", "mask3"], ["masked"]),
        helper.make_node("ReduceSum", ["masked", "axis1"], ["summed"], keepdims=0),
        helper.make_node("ReduceSum", ["maskf", "axis1"], ["count"], keepdims=1),
        helper.make_node("Div", ["summed", "count"], ["pooled"]),
    ]
    outputs = []
    for head, width in widths.items():
        initializers += [
            numpy_helper.from_array(
                rng.normal(size=(DIM, width)).astype(np.float32), f"{head}_w"
            ),
            numpy_helper.from_array(
                rng.normal(size=(width,)).astype(np.float32), f"{head}_b"
            ),
        ]
        nodes += [
            helper.make_node("MatMul", ["pooled", f"{head}_w"], [f"{head}_mm"]),
            helper.make_node("Add", [f"{head}_mm", f"{head}_b"], [head]),
        ]
        outputs.append(
            helper.make_tensor_value_info(head, TensorProto.FLOAT, ["batch", width])
        )
    inputs = [
        helper.make_tensor_value_info(name, TensorProto.INT64, ["batch", "sequence"])
        for name in ("input_ids", "attention_mask")
    ]
    graph = helper.make_graph(nodes, "keton_fixture", inputs, outputs, initializers)
    model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)])
    model.ir_version = 8
    onnx.checker.check_model(model)
    return model


def build_bundle(
    folder: Path,
    *,
    card: dict[str, Any] | None = None,
    widths: dict[str, int] | None = None,
) -> Path:
    """Write ``model.onnx``, ``tokenizer.json`` and ``model_card.json`` into
    ``folder`` and return it.

    ``card`` replaces the fixture card (the example card named ``keton``
    with :data:`MAX_LENGTH`); ``widths`` replaces the graph's output widths,
    which otherwise follow the card's label lists.
    """
    folder.mkdir(parents=True, exist_ok=True)
    tokenizer = build_tokenizer()
    tokenizer.save(str(folder / "tokenizer.json"))
    if card is None:
        card = copy.deepcopy(example_card())
        card["max_length"] = MAX_LENGTH
    graph_widths = widths or head_widths(example_card())
    graph = build_graph(graph_widths, tokenizer.get_vocab_size())
    onnx.save_model(graph, str(folder / "model.onnx"))
    (folder / "model_card.json").write_text(json.dumps(card), encoding="utf-8")
    return folder


def seal_bundle(folder: Path) -> str:
    """Record the real sha256 and size of ``model.onnx`` and the sha256 of
    ``tokenizer.json`` in the folder's card, as #515's export does (the
    example card carries placeholders), and return the card's own sha256:
    the ``MODEL_BUNDLE_SHA256`` that pins the bundle (#520)."""
    card_path = folder / "model_card.json"
    card = json.loads(card_path.read_text(encoding="utf-8"))
    graph = (folder / "model.onnx").read_bytes()
    card["onnx"]["sha256"] = hashlib.sha256(graph).hexdigest()
    card["onnx"]["bytes"] = len(graph)
    card["tokenizer"]["sha256"] = hashlib.sha256(
        (folder / "tokenizer.json").read_bytes()
    ).hexdigest()
    card_bytes = json.dumps(card).encode("utf-8")
    card_path.write_bytes(card_bytes)
    return hashlib.sha256(card_bytes).hexdigest()
