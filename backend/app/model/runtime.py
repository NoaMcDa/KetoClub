"""Keton's inference runtime: one ONNX graph and one tokenizer on the CPU (#522).

:func:`open_bundle` loads a Keton bundle (exactly ``model.onnx``,
``tokenizer.json`` and ``model_card.json``, the three files of #515) from a
local folder once, at startup, and never raises: a bundle it cannot serve is
:class:`~app.model.runtime_state.ModelNotConfigured` with the reason.
:meth:`KetonRuntime.infer` turns a list of dish texts (built by
:func:`app.model.dish_text.dish_text`) into the raw logits of the five heads,
the mapping :func:`app.model.decision.decide` takes;
:meth:`KetonRuntime.infer_async` runs it in a worker thread so the event loop
keeps serving.

The card is read twice over: :func:`app.model.decision.read_card` checks the
heads, their order, activations and label lists (and the numbers the decision
needs), and this module checks what only the runtime needs: the inputs, the
max length, the tokenizer's pad id and sides, the precision, and the dish
text format (the card's ``text_format_version`` must equal
:data:`app.model.dish_text.TEXT_FORMAT_VERSION`, the text the server builds,
#551). Each head's output width must equal the length of its label list in
the card, both in the graph's declared shape and in a probe run at load.

The server opens only an fp32 ``model.onnx``; the int8 graph of #508 is
opened by a measuring tool alone, which asks for it. ``onnxruntime`` and ``tokenizers``
are imported inside :func:`load_bundle` and nowhere else in the package, so a
server with no bundle never imports them. Pure of web, HTTP and database
code (``tests/test_model_purity.py``).
"""

import asyncio
import json
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any, Final, Protocol

import numpy as np
import numpy.typing as npt

from app.model.bundle_pin import BundlePin, verify_bundle
from app.model.decision import HEADS, CardError, CardSettings, read_card
from app.model.dish_text import TEXT_FORMAT_VERSION
from app.model.runtime_state import ModelNotConfigured, ModelReady

MODEL_BATCH_SIZE: Final = 1
"""Dishes in one ONNX Runtime run. 1, measured by #532: on the CPU one dish a
run was the fastest and the leanest (a batch of 32 peaked at 3.5 GiB)."""

BUNDLE_FILES: Final[tuple[str, ...]] = (
    "model.onnx",
    "tokenizer.json",
    "model_card.json",
)
"""The three members of a bundle; nothing else is read."""

INPUTS: Final[tuple[str, ...]] = ("input_ids", "attention_mask")
"""The graph's inputs, in feed order."""

_REASON_LIMIT: Final = 300

Logits = dict[str, npt.NDArray[np.float32]]
"""Head name to an (n, width) array, rows in input order."""


class BundleError(Exception):
    """A bundle the runtime cannot serve, with the reason."""


class InferenceError(Exception):
    """The graph answered with an output of the wrong shape."""


class Encoding(Protocol):
    """One tokenised text: the part of ``tokenizers.Encoding`` used here."""

    @property
    def ids(self) -> list[int]:
        """The token ids, special tokens included, already truncated."""
        ...


class TextTokenizer(Protocol):
    """The part of ``tokenizers.Tokenizer`` the runtime calls."""

    def encode_batch(self, inputs: list[str]) -> Sequence[Encoding]:
        """Tokenise each text, without padding."""
        ...


class Session(Protocol):
    """The part of ``onnxruntime.InferenceSession`` the runtime calls."""

    def run(self, output_names: list[str], input_feed: dict[str, Any]) -> Sequence[Any]:
        """Run the graph; one array per requested output, in that order."""
        ...


class KetonRuntime:
    """A loaded bundle: one session, one tokenizer and the checked card."""

    def __init__(
        self,
        *,
        session: Session,
        tokenizer: TextTokenizer,
        card_settings: CardSettings,
        name: str,
        version: str,
        max_length: int,
        pad_token_id: int,
        batch_size: int,
    ) -> None:
        """Wrap an open session and a tokenizer already set to truncate at
        ``max_length``; :func:`load_bundle` is the usual way in."""
        if batch_size < 1:
            raise ValueError(f"batch_size is {batch_size}, must be at least 1")
        self._session = session
        self._tokenizer = tokenizer
        self.card_settings = card_settings
        """The card as the decision code reads it; pass it to ``decide``."""
        self.name = name
        """The card's ``name``: ``"keton"``."""
        self.version = version
        """The card's ``version``, e.g. ``"0.4"``."""
        self.max_length = max_length
        """Texts are truncated to this many tokens, special tokens included."""
        self.pad_token_id = pad_token_id
        """The id a batch is padded with, on the right, under mask 0."""
        self.batch_size = batch_size
        """The most rows one session run takes."""
        self.widths: dict[str, int] = {
            head: len(card_settings.head_labels(head)) for head in HEADS
        }
        """Each head's output width: the length of its label list."""

    def infer(self, texts: Sequence[str]) -> Logits:
        """The five heads' raw logits for ``texts``, one row per text, in
        input order.

        Each text is tokenised and truncated at :attr:`max_length`; texts are
        sorted by token count, cut into batches of :attr:`batch_size`, each
        batch padded to its own longest row, run, and the rows put back in
        input order. An empty list returns five (0, width) arrays and never
        touches the tokenizer or the session. Blocks: call
        :meth:`infer_async` from the event loop.
        """
        n = len(texts)
        out: Logits = {
            head: np.empty((n, width), dtype=np.float32)
            for head, width in self.widths.items()
        }
        if n == 0:
            return out
        ids = [list(e.ids) for e in self._tokenizer.encode_batch(list(texts))]
        order = sorted(range(n), key=lambda i: len(ids[i]))
        for start in range(0, n, self.batch_size):
            rows = order[start : start + self.batch_size]
            longest = max(1, *(len(ids[i]) for i in rows))
            input_ids = np.full((len(rows), longest), self.pad_token_id, np.int64)
            mask = np.zeros((len(rows), longest), np.int64)
            for r, i in enumerate(rows):
                input_ids[r, : len(ids[i])] = ids[i]
                mask[r, : len(ids[i])] = 1
            results = self._session.run(
                list(HEADS), {"input_ids": input_ids, "attention_mask": mask}
            )
            if len(results) != len(HEADS):
                raise InferenceError(
                    f"the graph returned {len(results)} outputs, expected {len(HEADS)}"
                )
            for head, result in zip(HEADS, results, strict=True):
                array = np.asarray(result, dtype=np.float32)
                if array.shape != (len(rows), self.widths[head]):
                    raise InferenceError(
                        f"head {head!r} returned shape {array.shape}, expected "
                        f"({len(rows)}, {self.widths[head]})"
                    )
                out[head][rows] = array
        return out

    async def infer_async(self, texts: Sequence[str]) -> Logits:
        """:meth:`infer` in a worker thread, so the event loop keeps
        serving other requests while the graph runs."""
        return await asyncio.to_thread(self.infer, list(texts))


def _text(card: Mapping[str, Any], key: str) -> str:
    value = card.get(key)
    if not isinstance(value, str) or not value:
        raise BundleError(f"card {key} is missing or not a string: {value!r}")
    return value


def _int(value: object, what: str, low: int) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value < low:
        raise BundleError(f"{what} is {value!r}, not an integer >= {low}")
    return value


def _object(card: Mapping[str, Any], key: str) -> Mapping[str, Any]:
    value = card.get(key)
    if not isinstance(value, Mapping):
        raise BundleError(f"card {key} is missing or not an object")
    return value


SERVED_PRECISIONS: Final[tuple[str, ...]] = ("fp32",)
"""The card precisions :func:`load_bundle` opens unless told otherwise, and
the only ones :func:`open_bundle` (the server) ever opens."""


class _RuntimeCard:
    """What the runtime itself reads from a card, checked."""

    def __init__(
        self,
        card: Mapping[str, Any],
        precisions: Sequence[str] = SERVED_PRECISIONS,
    ) -> None:
        self.name = _text(card, "name")
        self.version = _text(card, "version")
        self.precision = card.get("precision")
        if self.precision not in precisions:
            allowed = ", ".join(repr(p) for p in precisions)
            raise BundleError(
                f"card precision is {self.precision!r}, only {allowed} is served"
            )
        text_format = card.get("text_format_version")
        if not isinstance(text_format, str) or text_format != TEXT_FORMAT_VERSION:
            # A model trained on another dish text would load, pass the pin
            # and read every dish wrongly, with nothing failing (#551).
            raise BundleError(
                f"card text_format_version is {text_format!r}, but the server "
                f"builds dish text in format {TEXT_FORMAT_VERSION!r}"
            )
        self.max_length = _int(card.get("max_length"), "card max_length", 1)
        inputs = card.get("inputs")
        if not isinstance(inputs, Sequence) or isinstance(inputs, str):
            raise BundleError("card inputs is missing or not a list")
        names = tuple(i.get("name") if isinstance(i, Mapping) else None for i in inputs)
        if names != INPUTS:
            raise BundleError(f"card inputs are {names!r}, expected {list(INPUTS)}")
        for item in inputs:
            if item.get("dtype") != "int64":
                raise BundleError(
                    f"card input {item['name']!r} has dtype "
                    f"{item.get('dtype')!r}, expected 'int64'"
                )
        tokenizer = _object(card, "tokenizer")
        if tokenizer.get("file") != "tokenizer.json":
            raise BundleError(
                f"card tokenizer.file is {tokenizer.get('file')!r}, "
                "expected 'tokenizer.json'"
            )
        self.pad_token_id = _int(
            tokenizer.get("pad_token_id"), "card tokenizer.pad_token_id", 0
        )
        if tokenizer.get("padding_side") != "right":
            raise BundleError(
                f"card tokenizer.padding_side is "
                f"{tokenizer.get('padding_side')!r}, only 'right' is served"
            )
        side = tokenizer.get("truncation_side")
        if side not in ("right", "left"):
            raise BundleError(
                f"card tokenizer.truncation_side is {side!r}, "
                "expected 'right' or 'left'"
            )
        self.truncation_side: str = side
        onnx = _object(card, "onnx")
        if onnx.get("file") != "model.onnx":
            raise BundleError(
                f"card onnx.file is {onnx.get('file')!r}, expected 'model.onnx'"
            )


def _check_graph(session: Any, settings: CardSettings) -> None:
    """The graph's declared inputs, outputs and output widths against the
    card. A width the graph leaves symbolic is checked by the probe run."""
    inputs = tuple(i.name for i in session.get_inputs())
    if sorted(inputs) != sorted(INPUTS):
        raise BundleError(f"graph inputs are {list(inputs)}, expected {list(INPUTS)}")
    outputs = session.get_outputs()
    names = tuple(o.name for o in outputs)
    if names != HEADS:
        raise BundleError(f"graph outputs are {list(names)}, expected {list(HEADS)}")
    for output in outputs:
        expected = len(settings.head_labels(output.name))
        shape = list(output.shape)
        width = shape[-1] if shape else None
        if isinstance(width, int) and width != expected:
            raise BundleError(
                f"head {output.name!r} has width {width} in the graph but "
                f"{expected} labels in the card"
            )


def load_bundle(
    path: str | Path,
    *,
    batch_size: int,
    threads: int,
    pin: BundlePin | None = None,
    precisions: Sequence[str] = SERVED_PRECISIONS,
) -> KetonRuntime:
    """Load the bundle in folder ``path``.

    ``threads`` is ONNX Runtime's intra-op thread count (0 lets it choose).
    ``precisions`` are the card precisions accepted: fp32 only, unless a
    person-run measuring tool (``tools/model_int8.py``, #508) passes more;
    :func:`open_bundle`, the server's way in, never does.
    Raises :class:`BundleError` for a missing member or a card the runtime
    cannot serve; ONNX Runtime and the tokenizer raise their own errors for a
    file they cannot read. :func:`open_bundle` is the call that never raises.

    With a ``pin`` (#520) the folder is first checked by
    :func:`app.model.bundle_pin.verify_bundle`: exactly the three members,
    the card's sha256, name, version and precision as pinned, and each
    member's checksum. Nothing is opened unless all of that holds, and the
    reason of a refusal names no path. With no pin only the members'
    presence is checked, as before #520.
    """
    folder = Path(path)
    if pin is not None:
        rejection = verify_bundle(folder, pin)
        if rejection is not None:
            raise BundleError(f"the bundle does not match its pin: {rejection.reason}")
    if not folder.is_dir():
        raise BundleError(f"{folder} is not a folder")
    missing = [name for name in BUNDLE_FILES if not (folder / name).is_file()]
    if missing:
        raise BundleError(f"the bundle at {folder} lacks {missing}")
    _int(batch_size, "MODEL_BATCH_SIZE", 1)
    _int(threads, "MODEL_THREADS", 0)
    try:
        card = json.loads((folder / "model_card.json").read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as error:
        raise BundleError(f"model_card.json is unreadable: {error}") from error
    if not isinstance(card, dict):
        raise BundleError("model_card.json is not a JSON object")
    runtime_card = _RuntimeCard(card, precisions)
    try:
        settings = read_card(card)
    except CardError as error:
        raise BundleError(f"model_card.json: {error}") from error

    import onnxruntime
    from tokenizers import Tokenizer

    tokenizer = Tokenizer.from_file(str(folder / "tokenizer.json"))
    tokenizer.no_padding()
    tokenizer.enable_truncation(
        runtime_card.max_length, direction=runtime_card.truncation_side
    )
    options = onnxruntime.SessionOptions()
    options.intra_op_num_threads = threads
    options.inter_op_num_threads = 1
    options.execution_mode = onnxruntime.ExecutionMode.ORT_SEQUENTIAL
    session = onnxruntime.InferenceSession(
        str(folder / "model.onnx"),
        sess_options=options,
        providers=["CPUExecutionProvider"],
    )
    _check_graph(session, settings)
    runtime = KetonRuntime(
        session=session,
        tokenizer=tokenizer,
        card_settings=settings,
        name=runtime_card.name,
        version=runtime_card.version,
        max_length=runtime_card.max_length,
        pad_token_id=runtime_card.pad_token_id,
        batch_size=batch_size,
    )
    try:
        runtime.infer(["keton"])
    except InferenceError as error:
        raise BundleError(f"the probe run failed: {error}") from error
    return runtime


def open_bundle(
    path: str | Path,
    *,
    batch_size: int,
    threads: int,
    pin: BundlePin | None = None,
) -> ModelReady | ModelNotConfigured:
    """:func:`load_bundle`, made soft: never raises.

    Any failure, ours or a library's, a bundle that does not match its
    ``pin`` included, is :class:`ModelNotConfigured` with a one-line reason,
    so the server starts and answers as it does with no bundle.
    """
    try:
        runtime = load_bundle(path, batch_size=batch_size, threads=threads, pin=pin)
    except BundleError as error:
        return ModelNotConfigured(_one_line(str(error)))
    except Exception as error:  # noqa: BLE001 - ORT and tokenizers raise many types
        return ModelNotConfigured(_one_line(f"{type(error).__name__}: {error}"))
    return ModelReady(runtime)


def _one_line(reason: str) -> str:
    flat = " ".join(reason.split())
    return flat if len(flat) <= _REASON_LIMIT else flat[: _REASON_LIMIT - 1] + "…"
