"""Keton's inference budget (#532).

Two kinds of test. The first kind runs everywhere, CI included, on the
stand-in bundle of ``keton_bundle.py``: it guards the code path the measured
budget depends on. A menu is sorted by length, cut into batches of
``MODEL_BATCH_SIZE`` and each batch padded to its own longest row, never to
the card's ``max_length``: padding a 60-dish menu to 1024 tokens would cost
several times the measured latency on the real graph.

The second kind times the real bundle and is opt-in: set
``KETON_BUDGET_BUNDLE`` to a bundle folder (``bundle/keton-0.4``). It
classifies the generated 60-dish menu of ``tools/model_bench.py`` with the
default settings and fails only when the median exceeds three times the one
recorded in ``backend/README.md`` ("Keton's latency and memory budget"), so
an ordinary slower machine passes and a regression of the code path does
not. Without the variable it is skipped, so CI passes without a bundle.
"""

import copy
import os
import statistics
import time
from collections.abc import Sequence
from pathlib import Path
from typing import Any, Final

import numpy as np
import pytest

from app.config import Settings
from app.model.dish_text import dish_text
from app.model.runtime import KetonRuntime, load_bundle
from tests.keton_bundle import build_bundle, example_card
from tools.model_bench import classify_menu, dish_inputs, generate_menu

RECORDED_MEDIAN_S: Final = 5.94
"""The median seconds of the generated 60-dish menu (seed 532) on the real
bundle at the default settings (1 thread, batches of 1, 1024 tokens): 20
runs on the Intel Core i7-10700 named in ``backend/README.md``."""

BUDGET_FACTOR: Final = 3
"""How much slower than :data:`RECORDED_MEDIAN_S` a run may be."""

_LONG_CARD_LENGTH: Final = 1024


class _Recorder:
    """Wraps a session and records the shape of every batch it runs."""

    def __init__(self, inner: Any) -> None:
        self.inner = inner
        self.feeds: list[tuple[int, int]] = []
        self.masks: list[np.ndarray] = []

    def run(self, names: list[str], feed: dict[str, Any]) -> Sequence[Any]:
        self.feeds.append(feed["input_ids"].shape)
        self.masks.append(feed["attention_mask"])
        return list(self.inner.run(names, feed))


@pytest.fixture(scope="module")
def folder(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """The stand-in bundle with the real card's 1024-token length."""
    card = copy.deepcopy(example_card())
    card["max_length"] = _LONG_CARD_LENGTH
    return build_bundle(tmp_path_factory.mktemp("keton") / "bundle", card=card)


@pytest.fixture(params=["default", 8], scope="module")
def runtime(folder: Path, request: pytest.FixtureRequest) -> KetonRuntime:
    """The stand-in bundle at the default batch size, and at 8 so the
    sorting and per-batch padding are seen with several rows a batch."""
    settings = Settings()
    size = settings.MODEL_BATCH_SIZE if request.param == "default" else request.param
    return load_bundle(folder, batch_size=size, threads=settings.MODEL_THREADS)


def _recording(runtime: KetonRuntime) -> tuple[KetonRuntime, _Recorder]:
    recorder = _Recorder(runtime._session)
    wrapped = KetonRuntime(
        session=recorder,
        tokenizer=runtime._tokenizer,
        card_settings=runtime.card_settings,
        name=runtime.name,
        version=runtime.version,
        max_length=runtime.max_length,
        pad_token_id=runtime.pad_token_id,
        batch_size=runtime.batch_size,
    )
    return wrapped, recorder


def test_each_batch_is_padded_to_its_longest_dish_not_the_cards_length(
    runtime: KetonRuntime,
) -> None:
    wrapped, recorder = _recording(runtime)
    menu = generate_menu(150, seed=532)
    lengths = sorted(
        len(e.ids)
        for e in runtime._tokenizer.encode_batch(
            [dish_text(d) for d in dish_inputs(menu)]
        )
    )
    classify_menu(wrapped, menu)
    size = runtime.batch_size
    assert len(recorder.feeds) == -(-150 // size)
    # Sorted by length, so batch k holds the k-th slice of the sorted lengths
    # and is exactly as wide as the longest of them.
    expected = [
        (len(lengths[i : i + size]), max(lengths[i : i + size]))
        for i in range(0, 150, size)
    ]
    assert recorder.feeds == expected
    # Every row of every batch has a real first token: none is all padding.
    assert all(mask[:, 0].all() for mask in recorder.masks)
    padded = sum(rows * width for rows, width in recorder.feeds)
    assert padded < 0.5 * 150 * _LONG_CARD_LENGTH


def test_a_150_dish_menu_runs_well_inside_a_generous_bound(
    runtime: KetonRuntime,
) -> None:
    # The stand-in graph takes milliseconds; the bound only catches a path
    # that has become pathological (a per-dish reload, a quadratic loop).
    menu = generate_menu(150, seed=532)
    started = time.perf_counter()
    analysis = classify_menu(runtime, menu)
    assert time.perf_counter() - started < 10
    assert len(analysis.dishes) <= 150


_BUNDLE = os.environ.get("KETON_BUDGET_BUNDLE", "")


@pytest.mark.skipif(not _BUNDLE, reason="KETON_BUDGET_BUNDLE is not set")
def test_the_real_bundle_stays_within_three_times_the_recorded_median() -> None:
    settings = Settings()
    real = load_bundle(
        Path(_BUNDLE),
        batch_size=settings.MODEL_BATCH_SIZE,
        threads=settings.MODEL_THREADS,
    )
    menu = generate_menu(60, seed=532)
    classify_menu(real, menu)
    samples = []
    for _ in range(5):
        started = time.perf_counter()
        classify_menu(real, menu)
        samples.append(time.perf_counter() - started)
    median = statistics.median(samples)
    assert median <= BUDGET_FACTOR * RECORDED_MEDIAN_S, (
        f"median {median:.2f} s is over {BUDGET_FACTOR} x the recorded "
        f"{RECORDED_MEDIAN_S:.2f} s"
    )
