"""Keton's inference runtime (#522), over the tiny stand-in bundle of
``keton_bundle.py``. No real weights are used."""

import asyncio
import copy
import json
import logging
import subprocess
import sys
import threading
import time
from collections.abc import Sequence
from pathlib import Path
from typing import Any

import numpy as np
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.model import runtime as runtime_module
from app.model.decision import HEADS, decide
from app.model.dish_text import TEXT_FORMAT_VERSION
from app.model.runtime import (
    BundleError,
    InferenceError,
    KetonRuntime,
    load_bundle,
    open_bundle,
)
from app.model.runtime_state import (
    KETON_OFF,
    NO_BUNDLE,
    ModelNotConfigured,
    ModelReady,
)
from tests.constants import settings_with
from tests.keton_bundle import (
    MAX_LENGTH,
    build_bundle,
    example_card,
    head_widths,
)

_TEXTS = [
    "steak salad egg",
    "fries",
    "rice bread cheese sauce chicken fish pasta pizza burger",
    "soup cream",
    "butter lettuce tomato onion garlic steak salad",
    "",
    "keton",
]


@pytest.fixture(scope="module")
def bundle(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """One stand-in bundle shared by the module's read-only tests."""
    return build_bundle(tmp_path_factory.mktemp("keton") / "bundle")


@pytest.fixture(scope="module")
def runtime(bundle: Path) -> KetonRuntime:
    """The stand-in bundle loaded with batches of three."""
    return load_bundle(bundle, batch_size=3, threads=1)


class _Recorder:
    """Wraps a session and records the shape of every batch it runs."""

    def __init__(self, inner: Any) -> None:
        self.inner = inner
        self.feeds: list[tuple[int, int]] = []
        self.ids: list[np.ndarray] = []

    def run(self, names: list[str], feed: dict[str, Any]) -> Sequence[Any]:
        self.feeds.append(feed["input_ids"].shape)
        self.ids.append(feed["input_ids"])
        return list(self.inner.run(names, feed))


def _recording(runtime: KetonRuntime) -> tuple[KetonRuntime, _Recorder]:
    recorder = _Recorder(runtime._session)
    copy_ = KetonRuntime(
        session=recorder,
        tokenizer=runtime._tokenizer,
        card_settings=runtime.card_settings,
        name=runtime.name,
        version=runtime.version,
        max_length=runtime.max_length,
        pad_token_id=runtime.pad_token_id,
        batch_size=runtime.batch_size,
    )
    return copy_, recorder


# --- the bundle -------------------------------------------------------------


def test_the_stand_in_bundle_is_three_small_files(bundle: Path) -> None:
    files = sorted(p.name for p in bundle.iterdir())
    assert files == ["model.onnx", "model_card.json", "tokenizer.json"]
    assert sum(p.stat().st_size for p in bundle.iterdir()) < 100_000


def test_the_card_names_and_widths_come_from_the_card(runtime: KetonRuntime) -> None:
    assert (runtime.name, runtime.version) == ("keton", "0.4")
    assert runtime.max_length == MAX_LENGTH
    assert runtime.pad_token_id == 0
    assert runtime.widths == head_widths(example_card())
    assert list(runtime.widths) == list(HEADS)


# --- the one call -----------------------------------------------------------


def test_rows_come_back_in_input_order_after_sorting(runtime: KetonRuntime) -> None:
    together = runtime.infer(_TEXTS)
    for i, text in enumerate(_TEXTS):
        alone = runtime.infer([text])
        for head in HEADS:
            np.testing.assert_allclose(together[head][i], alone[head][0], atol=1e-4)


def test_one_text_scores_the_same_alone_and_in_a_padded_batch(
    runtime: KetonRuntime,
) -> None:
    text = "fries"
    padded = runtime.infer([text, _TEXTS[2], _TEXTS[4]])
    alone = runtime.infer([text])
    for head in HEADS:
        np.testing.assert_allclose(padded[head][0], alone[head][0], atol=1e-4)


def test_the_output_is_the_mapping_decide_takes(runtime: KetonRuntime) -> None:
    logits = runtime.infer(_TEXTS)
    for head in HEADS:
        assert logits[head].shape == (len(_TEXTS), runtime.widths[head])
        assert logits[head].dtype == np.float32
    assert len(decide(logits, runtime.card_settings)) == len(_TEXTS)


def test_batches_are_sorted_by_length_and_padded_to_their_longest(
    runtime: KetonRuntime,
) -> None:
    recording, recorder = _recording(runtime)
    recording.infer(_TEXTS)
    # 7 texts in batches of 3: shortest first, each padded to its own longest.
    assert [rows for rows, _ in recorder.feeds] == [3, 3, 1]
    lengths = [length for _, length in recorder.feeds]
    assert lengths == sorted(lengths)
    assert lengths[-1] == 11  # the 9-word text plus <cls> and <sep>
    first = recorder.ids[0]
    assert (first[:, -1] == 0).any()  # a shorter row padded with id 0


def test_a_long_text_is_truncated_at_the_cards_length(
    runtime: KetonRuntime,
) -> None:
    recording, recorder = _recording(runtime)
    long_text = " ".join(["steak"] * (MAX_LENGTH * 3))
    recording.infer([long_text, "egg"])
    assert recorder.feeds == [(2, MAX_LENGTH)]
    row = recorder.ids[0][1]
    assert row[0] == 2 and row[-1] == 3  # special tokens kept, on the right


def test_an_empty_list_returns_five_empty_arrays_and_runs_nothing(
    runtime: KetonRuntime,
) -> None:
    class Untouchable:
        def run(self, *_: Any) -> Sequence[Any]:
            raise AssertionError("the session was run")

        def encode_batch(self, *_: Any) -> Sequence[Any]:
            raise AssertionError("the tokenizer was called")

    empty = KetonRuntime(
        session=Untouchable(),
        tokenizer=Untouchable(),
        card_settings=runtime.card_settings,
        name="keton",
        version="0.4",
        max_length=MAX_LENGTH,
        pad_token_id=0,
        batch_size=3,
    )
    logits = empty.infer([])
    assert list(logits) == list(HEADS)
    for head in HEADS:
        assert logits[head].shape == (0, runtime.widths[head])
    assert decide(logits, runtime.card_settings) == []


def test_a_wrong_output_shape_is_an_inference_error(runtime: KetonRuntime) -> None:
    class Narrow:
        def run(self, names: list[str], feed: dict[str, Any]) -> Sequence[Any]:
            rows = feed["input_ids"].shape[0]
            return [np.zeros((rows, 2), np.float32) for _ in names]

    broken = KetonRuntime(
        session=Narrow(),
        tokenizer=runtime._tokenizer,
        card_settings=runtime.card_settings,
        name="keton",
        version="0.4",
        max_length=MAX_LENGTH,
        pad_token_id=0,
        batch_size=3,
    )
    with pytest.raises(InferenceError, match="colour"):
        broken.infer(["egg"])


def test_a_batch_size_below_one_is_refused(runtime: KetonRuntime) -> None:
    with pytest.raises(ValueError, match="batch_size"):
        KetonRuntime(
            session=runtime._session,
            tokenizer=runtime._tokenizer,
            card_settings=runtime.card_settings,
            name="keton",
            version="0.4",
            max_length=MAX_LENGTH,
            pad_token_id=0,
            batch_size=0,
        )


# --- off the event loop -----------------------------------------------------


async def test_inference_runs_off_the_event_loop(runtime: KetonRuntime) -> None:
    started = threading.Event()

    class Slow:
        def __init__(self, inner: Any) -> None:
            self.inner = inner
            self.thread: int | None = None

        def run(self, names: list[str], feed: dict[str, Any]) -> Sequence[Any]:
            self.thread = threading.get_ident()
            started.set()
            time.sleep(0.5)
            return list(self.inner.run(names, feed))

    slow = Slow(runtime._session)
    slow_runtime = KetonRuntime(
        session=slow,
        tokenizer=runtime._tokenizer,
        card_settings=runtime.card_settings,
        name="keton",
        version="0.4",
        max_length=MAX_LENGTH,
        pad_token_id=0,
        batch_size=8,
    )
    ticks = 0

    async def ticker() -> None:
        nonlocal ticks
        while not started.is_set():
            await asyncio.sleep(0.005)
        for _ in range(20):
            await asyncio.sleep(0.01)
            ticks += 1

    inference = asyncio.create_task(slow_runtime.infer_async(["egg", "fries"]))
    await ticker()
    assert not inference.done()  # 20 ticks ran while the graph was busy
    logits = await inference
    assert ticks == 20
    assert slow.thread != threading.get_ident()
    assert logits["colour"].shape == (2, 4)


# --- loading ----------------------------------------------------------------


def test_open_bundle_is_ready_for_a_good_bundle(bundle: Path) -> None:
    state = open_bundle(bundle, batch_size=8, threads=1)
    assert isinstance(state, ModelReady)
    assert state.status == "ready"


def _broken(tmp_path: Path, case: str) -> Path:
    """A bundle folder with one of task 11's failures."""
    folder = tmp_path / case
    if case == "missing_path":
        return folder
    if case == "missing_member":
        build_bundle(folder)
        (folder / "tokenizer.json").unlink()
    elif case == "unreadable_graph":
        build_bundle(folder)
        (folder / "model.onnx").write_bytes(b"not a graph")
    elif case == "unreadable_tokenizer":
        build_bundle(folder)
        (folder / "tokenizer.json").write_text("{not json", encoding="utf-8")
    elif case == "unreadable_card":
        build_bundle(folder)
        (folder / "model_card.json").write_text("[1, 2", encoding="utf-8")
    elif case == "card_missing_max_length":
        card = copy.deepcopy(example_card())
        del card["max_length"]
        build_bundle(folder, card=card)
    elif case == "card_missing_outputs":
        card = copy.deepcopy(example_card())
        del card["outputs"]
        build_bundle(folder, card=card)
    elif case == "card_missing_tokenizer":
        card = copy.deepcopy(example_card())
        del card["tokenizer"]
        build_bundle(folder, card=card)
    elif case == "width_disagrees":
        widths = head_widths(example_card())
        widths["rule"] = 17
        build_bundle(folder, widths=widths)
    elif case == "card_text_format_2":
        card = copy.deepcopy(example_card())
        card["text_format_version"] = "2"
        build_bundle(folder, card=card)
    elif case == "card_missing_text_format":
        card = copy.deepcopy(example_card())
        del card["text_format_version"]
        build_bundle(folder, card=card)
    else:  # pragma: no cover - a typo in the parametrisation
        raise AssertionError(case)
    return folder


_FAILURES = [
    ("missing_path", "is not a folder"),
    ("missing_member", "lacks ['tokenizer.json']"),
    ("unreadable_graph", "INVALID_PROTOBUF"),
    ("unreadable_tokenizer", "Exception"),
    ("unreadable_card", "model_card.json is unreadable"),
    ("card_missing_max_length", "max_length"),
    ("card_missing_outputs", "outputs is missing"),
    ("card_missing_tokenizer", "card tokenizer is missing"),
    ("width_disagrees", "head 'rule' has width 17 in the graph but 16"),
    (
        "card_text_format_2",
        "text_format_version is '2', but the server builds dish text in format '1'",
    ),
    (
        "card_missing_text_format",
        "text_format_version is None, but the server builds dish text in format '1'",
    ),
]


@pytest.mark.parametrize(("case", "reason"), _FAILURES)
def test_every_load_failure_is_not_configured_with_a_reason(
    tmp_path: Path, case: str, reason: str
) -> None:
    state = open_bundle(_broken(tmp_path, case), batch_size=8, threads=1)
    assert isinstance(state, ModelNotConfigured)
    assert state.status == "notConfigured"
    assert reason in state.reason
    assert "\n" not in state.reason and state.reason


def test_the_example_card_is_in_the_servers_text_format_and_loads(
    bundle: Path,
) -> None:
    assert example_card()["text_format_version"] == TEXT_FORMAT_VERSION
    state = open_bundle(bundle, batch_size=8, threads=1)
    assert isinstance(state, ModelReady)


@pytest.mark.parametrize("value", [1, "", " 1", None])
def test_a_text_format_that_is_not_the_string_is_refused(
    tmp_path: Path, value: object
) -> None:
    card = copy.deepcopy(example_card())
    card["text_format_version"] = value
    with pytest.raises(BundleError, match=f"text_format_version is {value!r}"):
        load_bundle(build_bundle(tmp_path / "b", card=card), batch_size=8, threads=1)


@pytest.mark.parametrize("case", ["card_text_format_2", "card_missing_text_format"])
def test_a_bundle_of_another_text_format_leaves_the_model_unconfigured(
    tmp_path: Path, caplog: pytest.LogCaptureFixture, case: str
) -> None:
    app = create_app(settings=_settings(MODEL_BUNDLE_PATH=str(_broken(tmp_path, case))))
    with caplog.at_level(logging.WARNING, logger="ketoclub.model"):
        with TestClient(app) as client:
            health = client.get("/v1/health").json()
    assert health["model_configured"] is False
    assert health["model_version"] is None
    lines = [r.getMessage() for r in caplog.records if r.name == "ketoclub.model"]
    assert len(lines) == 1
    found = "'2'" if case == "card_text_format_2" else "None"
    assert f"text_format_version is {found}" in lines[0]
    assert f"format {TEXT_FORMAT_VERSION!r}" in lines[0]


def test_a_width_the_declared_shapes_miss_is_caught_by_the_probe(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # ONNX Runtime fills in the fixture's widths from its weights, so a
    # graph that leaves one symbolic is stood in for by skipping the check
    # of the declared shapes: the probe run must still refuse the bundle.
    monkeypatch.setattr(runtime_module, "_check_graph", lambda *_: None)
    folder = build_bundle(tmp_path / "symbolic")
    card = json.loads((folder / "model_card.json").read_text(encoding="utf-8"))
    card["mode"], card["label_set"] = "delivery", "v3"
    card["outputs"][1]["labels"].append("R7")
    (folder / "model_card.json").write_text(json.dumps(card), encoding="utf-8")
    state = open_bundle(folder, batch_size=8, threads=1)
    assert isinstance(state, ModelNotConfigured)
    assert "the probe run failed" in state.reason
    assert "head 'rule'" in state.reason


@pytest.mark.parametrize(
    ("change", "reason"),
    [
        ({"precision": "int8"}, "only 'fp32' is served"),
        ({"name": ""}, "card name"),
        ({"max_length": 0}, "max_length"),
        ({"inputs": [{"name": "input_ids", "dtype": "int64"}]}, "card inputs"),
        ({"inputs": None}, "card inputs is missing"),
        (
            {
                "inputs": [
                    {"name": "input_ids", "dtype": "int32"},
                    {"name": "attention_mask", "dtype": "int64"},
                ]
            },
            "dtype 'int32'",
        ),
        ({"onnx": {"file": "model_int8.onnx"}}, "card onnx.file"),
        ({"mode": "takeaway"}, "mode is 'takeaway'"),
    ],
)
def test_a_card_the_runtime_cannot_serve_is_refused(
    tmp_path: Path, change: dict[str, Any], reason: str
) -> None:
    card = copy.deepcopy(example_card())
    card["max_length"] = MAX_LENGTH
    card.update(change)
    with pytest.raises(BundleError, match=reason.replace("(", r"\(")):
        load_bundle(build_bundle(tmp_path / "b", card=card), batch_size=8, threads=1)


def _int8_bundle(folder: Path) -> Path:
    card = copy.deepcopy(example_card())
    card["max_length"] = MAX_LENGTH
    card["precision"] = "int8"
    return build_bundle(folder, card=card)


def test_an_int8_card_loads_only_when_a_tool_asks_for_it(tmp_path: Path) -> None:
    folder = _int8_bundle(tmp_path / "b")
    with pytest.raises(BundleError, match="only 'fp32' is served"):
        load_bundle(folder, batch_size=1, threads=1)
    runtime = load_bundle(folder, batch_size=1, threads=1, precisions=("fp32", "int8"))
    assert runtime.infer(["steak salad"])["colour"].shape == (1, 4)


def test_the_server_never_opens_an_int8_card(tmp_path: Path) -> None:
    state = open_bundle(_int8_bundle(tmp_path / "b"), batch_size=1, threads=1)
    assert isinstance(state, ModelNotConfigured)
    assert "only 'fp32' is served" in state.reason


@pytest.mark.parametrize(
    ("key", "value", "reason"),
    [
        ("file", "vocab.json", "tokenizer.file"),
        ("pad_token_id", -1, "pad_token_id"),
        ("padding_side", "left", "padding_side"),
        ("truncation_side", "middle", "truncation_side"),
    ],
)
def test_a_tokenizer_entry_the_runtime_cannot_serve_is_refused(
    tmp_path: Path, key: str, value: object, reason: str
) -> None:
    card = copy.deepcopy(example_card())
    card["tokenizer"][key] = value
    with pytest.raises(BundleError, match=reason):
        load_bundle(build_bundle(tmp_path / "b", card=card), batch_size=8, threads=1)


def test_a_card_that_is_not_an_object_is_refused(tmp_path: Path) -> None:
    folder = build_bundle(tmp_path / "b")
    (folder / "model_card.json").write_text("[]", encoding="utf-8")
    with pytest.raises(BundleError, match="not a JSON object"):
        load_bundle(folder, batch_size=8, threads=1)


def test_settings_out_of_range_are_refused(bundle: Path) -> None:
    with pytest.raises(BundleError, match="MODEL_BATCH_SIZE"):
        load_bundle(bundle, batch_size=0, threads=1)
    with pytest.raises(BundleError, match="MODEL_THREADS"):
        load_bundle(bundle, batch_size=8, threads=-1)


def test_a_long_reason_is_cut_to_one_short_line(tmp_path: Path) -> None:
    folder = tmp_path / ("x" * 400)
    state = open_bundle(folder, batch_size=8, threads=1)
    assert isinstance(state, ModelNotConfigured)
    assert len(state.reason) == 300 and state.reason.endswith("…")


# --- settings and startup ---------------------------------------------------


def _settings(**overrides: Any) -> Settings:
    """Keton switched on, so a bundle path is loaded (#536's kill switch
    loads nothing with ``CLASSIFIER_ENGINE=off``)."""
    fields: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "CLASSIFIER_ENGINE": "keton",
    }
    fields.update(overrides)
    return settings_with(**fields)


def test_the_defaults_are_off_and_the_measured_numbers() -> None:
    settings = Settings()
    assert settings.MODEL_BUNDLE_PATH == ""
    # Measured by #532: one dish a run and one thread.
    assert runtime_module.MODEL_BATCH_SIZE == 1
    assert settings.MODEL_THREADS == 1


def test_with_no_path_the_app_reports_not_configured(client: TestClient) -> None:
    assert client.app.state.keton is NO_BUNDLE  # type: ignore[attr-defined]
    assert client.app.state.keton.status == "notConfigured"  # type: ignore[attr-defined]
    assert client.get("/v1/health").status_code == 200


def test_a_good_bundle_is_loaded_once_in_the_lifespan(bundle: Path) -> None:
    app = create_app(
        settings=_settings(
            MODEL_BUNDLE_PATH=str(bundle), MODEL_BATCH_SIZE=2, MODEL_THREADS=1
        )
    )
    with TestClient(app) as client:
        assert client.get("/v1/health?wait_for_model=true").status_code == 200
        state = client.app.state.keton  # type: ignore[attr-defined]
        assert isinstance(state, ModelReady)
        assert state.runtime.batch_size == 2
        assert state.runtime.infer(["egg"])["colour"].shape == (1, 4)


@pytest.mark.parametrize(("case", "reason"), _FAILURES)
def test_every_load_failure_starts_the_app_with_one_log_line(
    tmp_path: Path,
    caplog: pytest.LogCaptureFixture,
    case: str,
    reason: str,
) -> None:
    folder = _broken(tmp_path, case)
    app = create_app(settings=_settings(MODEL_BUNDLE_PATH=str(folder)))
    with caplog.at_level(logging.WARNING, logger="ketoclub.model"):
        with TestClient(app) as client:
            assert client.get("/v1/health?wait_for_model=true").status_code == 200
            state = client.app.state.keton  # type: ignore[attr-defined]
            assert state.status == "notConfigured"
    lines = [r for r in caplog.records if r.name == "ketoclub.model"]
    assert len(lines) == 1
    assert reason in lines[0].getMessage()


def test_with_no_path_neither_library_is_imported_at_startup() -> None:
    script = (
        "import sys\n"
        "from fastapi.testclient import TestClient\n"
        "from app.config import Settings\n"
        "from app.main import create_app\n"
        "app = create_app(settings=Settings(DATABASE_URL='sqlite:///:memory:',"
        " ALLOWED_HOSTS='testserver'))\n"
        "with TestClient(app) as client:\n"
        "    assert client.get('/v1/health').status_code == 200\n"
        "    assert app.state.keton.status == 'notConfigured'\n"
        "loaded = [m for m in ('onnxruntime', 'tokenizers', 'app.model.runtime')"
        " if m in sys.modules]\n"
        "print(loaded)\n"
    )
    backend = Path(__file__).resolve().parents[1]
    result = subprocess.run(
        [sys.executable, "-c", script],
        cwd=backend,
        capture_output=True,
        text=True,
        timeout=120,
        env={
            **_environment_without_model(),
            "PYTHONPATH": str(backend),
        },
    )
    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == "[]"


def test_the_kill_switch_loads_no_bundle_even_with_a_path(bundle: Path) -> None:
    app = create_app(
        settings=_settings(CLASSIFIER_ENGINE="off", MODEL_BUNDLE_PATH=str(bundle))
    )
    with TestClient(app) as client:
        assert client.app.state.keton is KETON_OFF  # type: ignore[attr-defined]
        assert client.app.state.keton.status == "notConfigured"  # type: ignore[attr-defined]
        assert client.get("/v1/health").json()["model_configured"] is False


def test_with_the_kill_switch_neither_library_is_imported_at_startup(
    bundle: Path,
) -> None:
    script = (
        "import sys\n"
        "from fastapi.testclient import TestClient\n"
        "from app.config import Settings\n"
        "from app.main import create_app\n"
        "app = create_app(settings=Settings(DATABASE_URL='sqlite:///:memory:',"
        " ALLOWED_HOSTS='testserver', CLASSIFIER_ENGINE='off',"
        f" MODEL_BUNDLE_PATH={str(bundle)!r}))\n"
        "with TestClient(app) as client:\n"
        "    assert client.get('/v1/health').status_code == 200\n"
        "    assert app.state.keton.status == 'notConfigured'\n"
        "loaded = [m for m in ('onnxruntime', 'tokenizers', 'app.model.runtime')"
        " if m in sys.modules]\n"
        "print(loaded)\n"
    )
    backend = Path(__file__).resolve().parents[1]
    result = subprocess.run(
        [sys.executable, "-c", script],
        cwd=backend,
        capture_output=True,
        text=True,
        timeout=120,
        env={
            **_environment_without_model(),
            "PYTHONPATH": str(backend),
        },
    )
    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == "[]"


def _environment_without_model() -> dict[str, str]:
    import os

    return {k: v for k, v in os.environ.items() if not k.startswith("MODEL_")}
