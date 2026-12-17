"""Time Keton on the CPU: load, memory and latency per menu (#532), and
whole requests under concurrent load (#552).

A person-run tool. It makes no network call except to a backend it starts
itself on ``127.0.0.1`` (``health``, ``concurrent``), needs no key and runs
no model but the local bundle. ``check.sh`` never runs it;
``tests/test_model_bench.py`` covers its pure parts with no bundle::

    cd backend
    # The table: every thread count x batch size x truncation length,
    # each configuration in a fresh process.
    uv run python tools/model_bench.py table --bundle bundle/keton-0.4
    # One configuration, as one JSON object (what ``table`` runs).
    uv run python tools/model_bench.py measure --bundle bundle/keton-0.4 \\
        --threads 1 --batch-size 8 --max-length 1024
    # A phone-like run (#508): batch 1, pinned to as many physical cores
    # as threads, and each dish of the 150-dish menu also timed alone.
    uv run python tools/model_bench.py table --bundle bundle/keton-0.4 \\
        --threads 1 2 4 --batch-sizes 1 --max-lengths 1024 --pin --per-dish
    # Speed against accuracy: dishes over 512 tokens, and Keton's verdicts
    # at 512 against 1024 on the gold dishes (files from ml/, not in git).
    uv run python tools/model_bench.py gold --bundle bundle/keton-0.4 \\
        --data ../ml/tags/train_data.jsonl \\
        --approved ../ml/tags/APPROVED_170.json --menus ../ml/newdata/menus
    # The event loop: GET /v1/health while a 150-dish menu is classified
    # through a backend this starts on 127.0.0.1.
    uv run python tools/model_bench.py health --bundle bundle/keton-0.4
    # Concurrent load (#552): 3 simultaneous /v1/classify requests per
    # round, 60 and 150 dishes, at 1 and 2 inference slots by 1 and 2
    # threads, each configuration in a backend of its own on 127.0.0.1.
    uv run python tools/model_bench.py concurrent --bundle bundle/keton-0.4
    # The first pass at a dish cap (D59): one menu at a time of 100, 150,
    # 200 and 300 generated dishes, 3 each, on one logical processor and
    # one thread, as on a 1-vCPU host; the median of each size.
    # --menus pool reads committed fixture dishes instead (shorter text).
    uv run python tools/model_bench.py first-pass --bundle bundle/keton-0.5.1 \\
        --cpus 1 --threads 1
    # The same against a running backend, such as the deployed one
    # (docs/DEPLOY_CLOUD_RUN.md, step 11); its own cap and threads apply.
    uv run python tools/model_bench.py first-pass --url https://<service> \\
        --dishes 100 110 --repeats 5

**The menus.** :func:`generate_menu` builds a Hebrew Wolt ``Menu`` in code
from a fixed list of generic food words, so no training text is in it.
Its *shape* follows the real Wolt menus Keton was trained on: the number of
words in a category, a name and a description, the option groups per dish,
the values per group and the words per value and label are drawn from the
quantiles in :data:`SHAPE`, measured on 48,954 dishes of 728 Wolt menus
(numbers only). The dishes reach Keton the way a served menu does: the Wolt
converter (#516) and ``dish_text`` (#521). The same seed gives the same
menu. The third menu is the committed ``test/fixtures/wolt_inventa_menu.json``
(56 dishes) through ``map_wolt_menu``.

**What a run times** is Keton's whole CPU path for a menu, as
``app.services.keton_classify`` runs it: convert, write the texts,
tokenise, infer, decide and compose. Not timed: the analysis cache, the
rate limit and the HTTP layer (``health`` reports the end-to-end request
too).

**Peak memory** is the process's peak working set and peak private bytes
(Windows), read with ``psutil`` (a dev dependency); elsewhere the peak
resident set from ``resource``. Each configuration runs in its own process,
so its peak is its own: the bundle loaded and every menu run.
"""

import argparse
import json
import math
import os
import random
import re
import socket
import statistics
import subprocess
import sys
import tempfile
import threading
import time
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final, TextIO

from app.keto.models import (
    Dish,
    DishOption,
    Menu,
    MenuAnalysed,
    MenuCategory,
    ModelEngine,
    VenueRef,
    to_json,
)
from app.model.compose import KETON_MODEL, compose_menu
from app.model.decision import Decision, decide
from app.model.dish_input import KetonDishInput
from app.model.dish_text import dish_text
from app.model.runtime import KetonRuntime
from app.model.sources import wolt
from app.platforms.wolt_menu import map_wolt_menu

# --- the menus ----------------------------------------------------------------

PERCENTILES: Final[tuple[float, ...]] = (
    0, 5, 10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 97.5, 99, 99.5, 99.9, 100,
)  # fmt: skip
"""The percentiles every row of :data:`SHAPE` gives a value at."""

SHAPE: Final[Mapping[str, tuple[float, ...]]] = {
    "category_words": (1, 1, 1, 1, 1, 1, 2, 2, 2, 3, 3, 4, 5, 6, 6, 8, 11),
    "name_words": (1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 5, 6, 7, 8, 9, 11, 50),
    "description_words": (
        0, 0, 0, 0, 1, 4, 6, 9, 11, 14, 19, 23, 28, 36, 45, 71, 272,
    ),
    "groups": (0, 0, 0, 0, 0, 0, 1, 1, 2, 3, 5, 6, 8, 9, 11, 20, 119),
    "values": (1, 1, 1, 2, 2, 3, 4, 5, 7, 8, 12, 15, 20, 25, 27, 40, 61),
    "value_words": (1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 4, 5, 5, 7, 8, 12, 28),
    "label_words": (1, 2, 2, 2, 2, 2, 2, 3, 3, 4, 4, 5, 6, 7, 8, 13, 17),
}  # fmt: skip
"""Per dish part, its value at each of :data:`PERCENTILES`, measured on the
48,954 dishes (78,607 option groups, 438,585 values) of the 728 Wolt menus
of ``ml/newdata/menus`` through ``map_wolt_menu`` and the Wolt converter."""

REQUIRED_SHARE: Final = 0.44
"""Option groups the diner must choose from: 34,603 of 78,607."""

PAID_SHARE: Final = 0.517
"""Values that cost money: 226,724 of 438,585. The generator decides it per
group (all values paid or none), as a real group mostly is."""

REAL_TOKENS: Final[tuple[float, ...]] = (
    25, 31, 33, 38, 43, 57, 79, 110, 150, 212, 331, 442, 577, 805, 1073, 1659,
    14056,
)  # fmt: skip
"""The served text's token count (Keton 0.4's tokenizer, no truncation) at
each of :data:`PERCENTILES`, on the same 48,954 dishes: what a generated
menu's lengths are compared with. 1,648 (3.4%) are over 512 tokens and 266
(0.5%) over 1024."""

WORDS: Final[tuple[str, ...]] = tuple(
    """
    סלט עוף בקר הודו דג סלמון טונה ביצה ביצים גבינה צהובה לבנה פטה עגבניה
    מלפפון בצל שום פטרוזיליה כוסברה נענע לימון שמן זית טחינה חומוס פלפל חריף
    מתוק ירוק אדום פטריות חציל קישוא גזר כרוב חסה רוקט אבוקדו זיתים צנוברים
    שקדים אגוזים רוטב שמנת חמאה יוגורט לחם פיתה לאפה באגט אורז פסטה תפוחי
    אדמה צ'יפס פירה קינואה בורגול עדשים שעועית תירס סלק בטטה צלוי מטוגן אפוי
    על הגריל ברוטב עם בלי תוספת קטן גדול זוגי משפחתי ביתי טרי חם קר מנה
    ראשונה עיקרית קינוח שתייה קפה תה מיץ סודה לימונדה עוגה שוקולד וניל פירות
    קרם קציצות שניצל המבורגר קבב סטייק אנטריקוט פרגית כבד שווארמה פלאפל
    """.split()
)
"""Generic Hebrew food words the generator draws from; none is training text."""

_DISHES_PER_CATEGORY: Final = (4, 16)


def sample_quantiles(rng: random.Random, values: Sequence[float]) -> int:
    """One draw from the distribution whose value at each of
    :data:`PERCENTILES` is ``values``: the inverse of a piecewise-linear
    cumulative distribution, rounded to an integer."""
    if len(values) != len(PERCENTILES):
        raise ValueError(f"{len(values)} values for {len(PERCENTILES)} percentiles")
    u = rng.random() * 100
    for i in range(1, len(PERCENTILES)):
        low, high = PERCENTILES[i - 1], PERCENTILES[i]
        if u <= high:
            share = (u - low) / (high - low)
            return round(values[i - 1] + share * (values[i] - values[i - 1]))
    return round(values[-1])


def _words(rng: random.Random, count: int) -> str:
    return " ".join(rng.choice(WORDS) for _ in range(count))


def _option(rng: random.Random) -> DishOption:
    count = max(1, sample_quantiles(rng, SHAPE["values"]))
    paid = rng.random() < PAID_SHARE
    return DishOption(
        name=_words(rng, max(1, sample_quantiles(rng, SHAPE["label_words"]))),
        values=[
            _words(rng, max(1, sample_quantiles(rng, SHAPE["value_words"])))
            for _ in range(count)
        ],
        required=rng.random() < REQUIRED_SHARE,
        paid=[paid] * count,
    )


def _dish(rng: random.Random, number: int) -> Dish:
    groups = sample_quantiles(rng, SHAPE["groups"])
    return Dish(
        id=f"d{number}",
        name=_words(rng, max(1, sample_quantiles(rng, SHAPE["name_words"]))),
        description=_words(rng, sample_quantiles(rng, SHAPE["description_words"])),
        price=float(rng.randrange(12, 140)),
        options=[_option(rng) for _ in range(groups)],
    )


def generate_menu(dishes: int, seed: int) -> Menu:
    """A Hebrew Wolt menu of exactly ``dishes`` dishes, in categories of 4
    to 16, shaped by :data:`SHAPE`. The same ``(dishes, seed)`` gives the
    same menu."""
    if dishes < 1:
        raise ValueError(f"dishes is {dishes}, must be at least 1")
    rng = random.Random(seed * 1_000_003 + dishes)
    categories: list[MenuCategory] = []
    made = 0
    while made < dishes:
        size = min(dishes - made, rng.randint(*_DISHES_PER_CATEGORY))
        name = _words(rng, max(1, sample_quantiles(rng, SHAPE["category_words"])))
        categories.append(
            MenuCategory(
                id=f"c{len(categories)}",
                name=name,
                dishes=[_dish(rng, made + i) for i in range(size)],
            )
        )
        made += size
    return Menu(
        venue_ref=VenueRef(source="wolt", platform_id=f"bench-{dishes}-{seed}"),
        currency="ILS",
        fetched_at="2026-12-02T00:00:00.000",
        categories=categories,
    )


def fixture_menu(path: Path) -> Menu:
    """The committed Wolt fixture at ``path`` through ``map_wolt_menu``."""
    menu = map_wolt_menu(
        json.loads(path.read_text(encoding="utf-8")),
        ref=VenueRef(source="wolt", platform_id="bench-fixture"),
        fetched_at="2026-12-02T00:00:00.000",
    )
    if menu is None:
        raise ValueError(f"{path} is not a Wolt menu the mapper reads")
    return menu


def dish_inputs(menu: Menu) -> list[KetonDishInput]:
    """Every dish of ``menu`` as a Keton dish input, through the Wolt
    converter; :class:`ValueError` when one does not validate."""
    out: list[KetonDishInput] = []
    for dish_id, dish_input in wolt.dish_inputs(menu):
        if not isinstance(dish_input, KetonDishInput):
            raise ValueError(f"dish {dish_id} did not validate: {dish_input}")
        out.append(dish_input)
    return out


# --- the arithmetic -----------------------------------------------------------


def percentile(samples: Sequence[float], q: float) -> float:
    """The ``q``-th percentile of ``samples`` (0 to 100), interpolated
    linearly between the two nearest ranks (numpy's default method)."""
    if not samples:
        raise ValueError("no samples")
    if not 0 <= q <= 100:
        raise ValueError(f"q is {q}, not within 0 and 100")
    ordered = sorted(samples)
    rank = (len(ordered) - 1) * q / 100
    low = math.floor(rank)
    high = math.ceil(rank)
    return ordered[low] + (ordered[high] - ordered[low]) * (rank - low)


@dataclass(frozen=True)
class Timing:
    """Repeated runs of one menu, in seconds."""

    runs: int
    p50: float
    p95: float
    low: float
    high: float

    @classmethod
    def of(cls, samples: Sequence[float]) -> "Timing":
        """The summary of ``samples``."""
        return cls(
            runs=len(samples),
            p50=percentile(samples, 50),
            p95=percentile(samples, 95),
            low=min(samples),
            high=max(samples),
        )


def time_runs(run: Callable[[], object], *, warmup: int, runs: int) -> list[float]:
    """``run`` called ``warmup`` times untimed, then ``runs`` times, each
    timed with ``perf_counter``."""
    for _ in range(warmup):
        run()
    out: list[float] = []
    for _ in range(runs):
        started = time.perf_counter()
        run()
        out.append(time.perf_counter() - started)
    return out


# --- the Keton path -------------------------------------------------------------


def classify_menu(runtime: KetonRuntime, menu: Menu) -> MenuAnalysed:
    """Keton's CPU path for ``menu``, as ``keton_classify`` runs it:
    convert, write the texts, infer, decide and compose. A dish whose input
    does not validate is left undecided, as the server leaves it to the
    rule engine."""
    inputs = [d for _, d in wolt.dish_inputs(menu)]
    valid = [i for i, d in enumerate(inputs) if isinstance(d, KetonDishInput)]
    texts = [dish_text(inputs[i]) for i in valid]  # type: ignore[arg-type]
    decisions: list[Decision | None] = [None] * len(inputs)
    decided = decide(runtime.infer(texts), runtime.card_settings)
    for i, decision in zip(valid, decided, strict=True):
        decisions[i] = decision
    return compose_menu(
        menu,
        decisions,
        engine=ModelEngine(model=KETON_MODEL, version=runtime.version),
        options=None,
        analysed_at="2026-12-02T00:00:00.000Z",
    )


def with_max_length(runtime: KetonRuntime, bundle: Path, length: int) -> KetonRuntime:
    """``runtime``'s session with a tokenizer that truncates at ``length``
    instead of the card's ``max_length``: how this tool compares lengths
    without editing the bundle. The server reads the card only."""
    from tokenizers import Tokenizer

    card = json.loads((bundle / "model_card.json").read_text(encoding="utf-8"))
    tokenizer = Tokenizer.from_file(str(bundle / "tokenizer.json"))
    tokenizer.no_padding()
    tokenizer.enable_truncation(length, direction=card["tokenizer"]["truncation_side"])
    return KetonRuntime(
        session=runtime._session,
        tokenizer=tokenizer,
        card_settings=runtime.card_settings,
        name=runtime.name,
        version=runtime.version,
        max_length=length,
        pad_token_id=runtime.pad_token_id,
        batch_size=runtime.batch_size,
    )


def token_counts(bundle: Path, texts: Sequence[str]) -> list[int]:
    """Each text's token count with the bundle's tokenizer, untruncated."""
    from tokenizers import Tokenizer

    tokenizer = Tokenizer.from_file(str(bundle / "tokenizer.json"))
    tokenizer.no_padding()
    tokenizer.no_truncation()
    return [len(e.ids) for e in tokenizer.encode_batch(list(texts))]


def bench_menus(fixture: Path, extra: Sequence[Path] = ()) -> dict[str, Menu]:
    """The three menus every configuration times, by label, then each raw
    Wolt menu of ``extra`` labelled ``real<i>_<dishes>`` (never its name:
    a private menu's slug stays out of the output)."""
    menus = {
        "gen60": generate_menu(60, seed=532),
        "gen150": generate_menu(150, seed=532),
        "inventa56": fixture_menu(fixture),
    }
    for i, path in enumerate(extra):
        menu = fixture_menu(path)
        menus[f"real{i}_{len(menu.all_dishes())}"] = menu
    return menus


def dish_latencies(
    runtime: KetonRuntime, texts: Sequence[str], *, warmup: int
) -> list[float]:
    """Each text classified alone, as one dish arrives (#508's phone
    simulation): tokenise, infer one row and decide, timed with
    ``perf_counter``. The first ``warmup`` texts run untimed first."""
    for text in texts[:warmup]:
        decide(runtime.infer([text]), runtime.card_settings)
    out: list[float] = []
    for text in texts:
        started = time.perf_counter()
        decide(runtime.infer([text]), runtime.card_settings)
        out.append(time.perf_counter() - started)
    return out


# --- the cores ----------------------------------------------------------------


def pinned_cpus(count: int, *, logical: int, physical: int) -> list[int]:
    """``count`` logical CPUs on ``count`` distinct physical cores, for a
    phone-like run that the OS cannot spread over the whole machine.

    With two hardware threads per core (Windows numbers a core's siblings
    next to each other) this takes every second CPU, so no two of the
    chosen share a core; otherwise the first ``count``."""
    if count < 1:
        raise ValueError(f"count is {count}, must be at least 1")
    if physical < 1 or logical < physical:
        raise ValueError(f"{logical} logical CPUs on {physical} physical cores")
    if count > physical:
        raise ValueError(f"{count} cores asked for, {physical} exist")
    step = logical // physical if logical % physical == 0 else 1
    return [i * step for i in range(count)]


def pin_cores(count: int) -> list[int]:
    """Pin this process (and the ONNX Runtime threads it starts) to
    :func:`pinned_cpus`; the CPUs chosen."""
    import psutil

    cpus = pinned_cpus(
        count,
        logical=psutil.cpu_count(logical=True) or 1,
        physical=psutil.cpu_count(logical=False) or 1,
    )
    psutil.Process().cpu_affinity(cpus)
    return cpus


# --- memory -------------------------------------------------------------------


def memory_now() -> dict[str, int]:
    """This process's resident set now and its peaks so far, in bytes.

    On Windows: ``rss`` (working set), ``peak_rss`` (peak working set) and
    ``peak_private`` (peak private bytes, the commit charge). Elsewhere
    ``peak_rss`` is ``ru_maxrss``.
    """
    import psutil

    info = psutil.Process().memory_info()
    out = {"rss": int(info.rss)}
    if sys.platform == "win32":
        out["peak_rss"] = int(info.peak_wset)
        out["peak_private"] = int(info.peak_pagefile)
    else:
        import resource

        out["peak_rss"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss * 1024
    return out


# --- the commands ---------------------------------------------------------------

_DEFAULT_FIXTURE: Final = (
    Path(__file__).resolve().parents[2] / "test" / "fixtures" / "wolt_inventa_menu.json"
)


def measure(
    bundle: Path,
    *,
    threads: int,
    batch_size: int,
    max_length: int,
    runs: int,
    warmup: int,
    fixture: Path,
    extra: Sequence[Path] = (),
    cores: int | None = None,
    per_dish: bool = False,
) -> dict[str, Any]:
    """One configuration in this process: load, the first request, then
    each menu's runs, and the memory peaks.

    ``cores`` pins the process to that many physical cores first
    (:func:`pin_cores`). ``per_dish`` also times each of the 150-dish
    menu's dishes alone (:func:`dish_latencies`)."""
    from app.model.runtime import load_bundle

    pinned = pin_cores(cores) if cores is not None else None
    menus = bench_menus(fixture, extra)
    started = time.perf_counter()
    # The int8 graph of #508 is timed too; its card says so.
    loaded = load_bundle(
        bundle, batch_size=batch_size, threads=threads, precisions=("fp32", "int8")
    )
    load_s = time.perf_counter() - started
    after_load = memory_now()
    runtime = (
        loaded
        if max_length == loaded.max_length
        else with_max_length(loaded, bundle, max_length)
    )
    started = time.perf_counter()
    classify_menu(runtime, menus["gen60"])
    first_s = time.perf_counter() - started
    timings: dict[str, Any] = {}
    for label, menu in menus.items():
        samples = time_runs(
            lambda m=menu: classify_menu(runtime, m),  # type: ignore[misc]
            warmup=warmup,
            runs=runs,
        )
        timings[label] = vars(Timing.of(samples)) | {
            "dishes": len(menu.all_dishes()),
            "stdev": statistics.stdev(samples) if len(samples) > 1 else 0.0,
        }
    result: dict[str, Any] = {
        "threads": threads,
        "batch_size": batch_size,
        "max_length": max_length,
        "cpus": pinned,
        "load_s": load_s,
        "first_request_s": first_s,
        "rss_after_load": after_load["rss"],
        # Its peaks tell the load's own peak (the tokenizer's JSON parse)
        # from the menus'.
        "memory_after_load": after_load,
        "memory": memory_now(),
        "menus": timings,
    }
    if per_dish:
        texts = [dish_text(d) for d in dish_inputs(menus["gen150"])]
        samples = dish_latencies(runtime, texts, warmup=warmup)
        result["per_dish"] = vars(Timing.of(samples))
        result["memory"] = memory_now()
    return result


def _mb(value: int) -> str:
    return f"{value / 2**20:,.0f}"


def table_lines(results: Sequence[Mapping[str, Any]]) -> list[str]:
    """One Markdown table of ``measure`` results: a row per configuration,
    p50 / p95 in seconds per menu."""
    labels = list(results[0]["menus"]) if results else []
    head = (
        "| threads | batch | max len | load s | first s | "
        + " | ".join(f"{label} p50 / p95 s" for label in labels)
        + " | RSS after load MB | peak RSS MB | peak private MB |"
    )
    lines = [head, "|" + "---|" * (head.count("|") - 1)]
    for r in results:
        memory = r["memory"]
        cells = [
            str(r["threads"]),
            str(r["batch_size"]),
            str(r["max_length"]),
            f"{r['load_s']:.2f}",
            f"{r['first_request_s']:.2f}",
            *(
                f"{r['menus'][label]['p50']:.2f} / {r['menus'][label]['p95']:.2f}"
                for label in labels
            ),
            _mb(r["rss_after_load"]),
            _mb(memory["peak_rss"]),
            _mb(memory["peak_private"]) if "peak_private" in memory else "-",
        ]
        lines.append("| " + " | ".join(cells) + " |")
    return lines


def table(a: argparse.Namespace, out: TextIO) -> int:
    """Every configuration in a fresh process, then one table."""
    results: list[dict[str, Any]] = []
    for threads in a.threads:
        for batch_size in a.batch_sizes:
            for max_length in a.max_lengths:
                command = [
                    sys.executable,
                    str(Path(__file__).resolve()),
                    "measure",
                    "--bundle",
                    str(a.bundle),
                    "--threads",
                    str(threads),
                    "--batch-size",
                    str(batch_size),
                    "--max-length",
                    str(max_length),
                    "--runs",
                    str(a.runs),
                    "--warmup",
                    str(a.warmup),
                    "--fixture",
                    str(a.fixture),
                    *(f"--menu={path}" for path in a.menu),
                    *(["--cores", str(max(1, threads))] if a.pin else []),
                    *(["--per-dish"] if a.per_dish else []),
                ]
                done = subprocess.run(
                    command, capture_output=True, text=True, check=False
                )
                if done.returncode != 0:
                    print(done.stderr, file=out)
                    return 1
                result = json.loads(done.stdout.strip().splitlines()[-1])
                results.append(result)
                print(json.dumps(result), file=out, flush=True)
    for line in table_lines(results):
        print(line, file=out)
    if a.json_out is not None:
        a.json_out.write_text(json.dumps(results, indent=1), encoding="utf-8")
    return 0


def gold(a: argparse.Namespace, out: TextIO) -> int:
    """Dishes over 512 tokens, and Keton's verdicts at 512 against 1024 on
    the gold dishes. Prints counts only, never a text."""
    from app.model.runtime import load_bundle

    say: Callable[[str], None] = lambda line: print(line, file=out, flush=True)  # noqa: E731
    for label, menu in bench_menus(a.fixture).items():
        counts = token_counts(a.bundle, [dish_text(d) for d in dish_inputs(menu)])
        say(
            f"{label}: {len(counts)} dishes, over 512: "
            f"{sum(c > 512 for c in counts)}, over 1024: "
            f"{sum(c > 1024 for c in counts)}, tokens p50 "
            f"{percentile(counts, 50):.0f} p90 {percentile(counts, 90):.0f} "
            f"max {max(counts)}"
        )
    if a.menus is not None:
        texts: list[str] = []
        for path in sorted(a.menus.glob("*.json")):
            real = map_wolt_menu(
                json.loads(path.read_text(encoding="utf-8")),
                ref=VenueRef(source="wolt", platform_id="bench-real"),
                fetched_at="2026-12-02T00:00:00.000",
            )
            if real is not None:
                texts += [
                    dish_text(d)
                    for _, d in wolt.dish_inputs(real)
                    if isinstance(d, KetonDishInput)
                ]
        counts = token_counts(a.bundle, texts)
        say(
            f"real menus: {len(counts)} dishes, over 512: "
            f"{sum(c > 512 for c in counts)}, over 1024: "
            f"{sum(c > 1024 for c in counts)}"
        )
    if a.data is None or a.approved is None:
        return 0
    approved = json.loads(a.approved.read_text(encoding="utf-8"))
    gold_ids = {str(d["dish_id"]) for d in approved if d.get("role") == "gold"}
    rows = [
        json.loads(line)
        for line in a.data.read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    texts = [
        str(r["text"]) for r in rows if r["split"] == "gold" and r["id"] in gold_ids
    ]
    counts = token_counts(a.bundle, texts)
    full = load_bundle(a.bundle, batch_size=8, threads=0)
    short = with_max_length(full, a.bundle, 512)
    verdicts = {}
    for name, runtime in (("1024", full), ("512", short)):
        verdicts[name] = [
            (d.colour, d.unsure)
            for d in decide(runtime.infer(texts), runtime.card_settings)
        ]
    changed = sum(
        x != y for x, y in zip(verdicts["512"], verdicts["1024"], strict=True)
    )
    say(
        f"gold: {len(texts)} dishes, over 512 tokens: "
        f"{sum(c > 512 for c in counts)}, longest {max(counts)}; verdicts "
        f"(colour and unsure) that change between 512 and 1024: {changed}"
    )
    return 0


def _free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port: int = s.getsockname()[1]
        return port


def backend_env(bundle: Path, database: Path, **settings: str) -> dict[str, str]:
    """The environment a bench backend starts with: this process's, then
    Keton on for Wolt with the bundle at ``bundle``, no prediction log, a
    database of its own at ``database`` and buckets no bench run empties;
    ``settings`` (setting name to value) last."""
    return {
        **os.environ,
        "MODEL_BUNDLE_PATH": str(bundle.resolve()),
        "CLASSIFIER_ENGINE": "keton",
        "KETON_SOURCES": "wolt",
        "PREDICTION_LOG_ENABLED": "false",
        "DATABASE_URL": f"sqlite:///{database}",
        "KETON_RATE_LIMIT_PER_MINUTE": "1000",
        "KETON_RATE_LIMIT_PER_DAY": "1000",
        **settings,
    }


def _start_backend(
    env: Mapping[str, str], log: Any
) -> tuple["subprocess.Popen[bytes]", str]:
    """The backend started on a free port of 127.0.0.1 with ``env``, its
    output to ``log``; the process and its base URL."""
    port = _free_port()
    server = subprocess.Popen(
        [
            sys.executable,
            "-m",
            "uvicorn",
            "app.main:app",
            "--host",
            "127.0.0.1",
            "--port",
            str(port),
            "--log-level",
            "warning",
        ],
        cwd=Path(__file__).resolve().parents[1],
        env=dict(env),
        stdout=log,
        stderr=subprocess.STDOUT,
    )
    return server, f"http://127.0.0.1:{port}"


def _wait_ready(base: str, httpx: Any, seconds: float = 120) -> bool:
    """Whether the backend at ``base`` reported Keton loaded within
    ``seconds``."""
    deadline = time.monotonic() + seconds
    while True:
        try:
            ready = httpx.get(f"{base}/v1/health", timeout=2).json()
            if ready.get("model_configured"):
                return True
        except (httpx.HTTPError, ValueError):
            # Not up yet, or not answering JSON yet (or ever: a server that
            # failed to start leaves the port to whatever answers it).
            pass
        if time.monotonic() > deadline:
            return False
        time.sleep(0.5)


def health(a: argparse.Namespace, out: TextIO) -> int:
    """Start the backend on 127.0.0.1 with Keton on, classify a 5-dish
    warm-up menu and then a 150-dish menu ``--requests`` times, and poll
    ``GET /v1/health`` all the while. Exits 1 when a health answer during
    a 150-dish classify took 100 ms or more. The warm-up's answers are
    reported apart: the first classify after start pays one-time costs.
    Also reports the server process's memory at the end (peak on
    Windows only)."""
    import httpx

    say: Callable[[str], None] = lambda line: print(line, file=out, flush=True)  # noqa: E731
    with (
        tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder,
        open(a.server_log or os.devnull, "wb") as log,
    ):
        env = backend_env(
            a.bundle,
            Path(folder) / "bench.db",
            MODEL_THREADS=str(a.threads),
            MODEL_BATCH_SIZE=str(a.batch_size),
        )
        server, base = _start_backend(env, log)
        try:
            if not _wait_ready(base, httpx):
                say("the backend did not report Keton ready within 120 s")
                return 1
            result = _health_run(a, base, say, httpx)
            say(f"server memory: {_tree_memory(server)}")
            return result
        finally:
            _stop_tree(server)


def _tree_memory(process: "subprocess.Popen[bytes]") -> str:
    """The largest resident set and peak of ``process`` and its children
    (the server's real interpreter), in MiB: the whole app, the model
    loaded, after every classify."""
    import psutil

    try:
        root = psutil.Process(process.pid)
        members = [root, *root.children(recursive=True)]
        infos = [m.memory_info() for m in members]
    except psutil.Error as error:
        return f"unreadable ({type(error).__name__})"
    rss = max(int(i.rss) for i in infos)
    peak = max(int(getattr(i, "peak_wset", i.rss)) for i in infos)
    private = max(int(getattr(i, "peak_pagefile", 0)) for i in infos)
    return (
        f"RSS now {_mb(rss)} MiB, peak RSS {_mb(peak)} MiB, "
        f"peak private {_mb(private)} MiB"
    )


def _stop_tree(process: "subprocess.Popen[bytes]") -> None:
    """Stop ``process`` and every process it started: on Windows a venv's
    ``python.exe`` is a launcher whose child is the real interpreter."""
    import psutil

    try:
        children = psutil.Process(process.pid).children(recursive=True)
    except psutil.NoSuchProcess:
        children = []
    for child in children:
        child.kill()
    process.kill()
    process.wait(timeout=30)
    psutil.wait_procs(children, timeout=30)


def _health_run(
    a: argparse.Namespace, base: str, say: Callable[[str], None], httpx: Any
) -> int:
    idle: list[float] = []
    warmup: list[float] = []
    busy: list[float] = []
    # Each slow answer: (its latency, its request, seconds into it).
    slow: list[tuple[float, int, float]] = []
    stop = threading.Event()
    busy_now = threading.Event()
    current = [0, 0.0]  # the request running, and when it started

    def poll() -> None:
        with httpx.Client(base_url=base, timeout=10) as client:
            while not stop.is_set():
                started = time.perf_counter()
                client.get("/v1/health").raise_for_status()
                elapsed = time.perf_counter() - started
                if busy_now.is_set():
                    index = int(current[0])
                    (warmup if index == 0 else busy).append(elapsed)
                    if elapsed >= 0.1:
                        slow.append((elapsed, index, started - current[1]))
                else:
                    idle.append(elapsed)
                time.sleep(0.02)

    poller = threading.Thread(target=poll)
    poller.start()
    request_s: list[float] = []
    engines: set[str] = set()
    try:
        time.sleep(1)
        with httpx.Client(base_url=base, timeout=120) as client:
            # Request 0 is a warm-up of 5 dishes: the first classify after
            # start pays one-time costs (imports, first queries) on both
            # sides. Its health answers are reported apart and not judged.
            for i in range(a.requests + 1):
                # A new seed per request: never an analysis cache hit.
                menu = generate_menu(5 if i == 0 else 150, seed=10_000 + i)
                # Encoded before the clock starts: encoding holds this
                # process's GIL, which would delay the poller, not the server.
                body = json.dumps(
                    {
                        "menu": to_json(menu),
                        "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
                    }
                ).encode()
                started = time.perf_counter()
                current[:] = [i, started]
                busy_now.set()
                response = client.post(
                    "/v1/classify",
                    content=body,
                    headers={
                        "X-KetoClub-Install-Id": "0" * 32,
                        "Content-Type": "application/json",
                    },
                )
                if i > 0:
                    request_s.append(time.perf_counter() - started)
                busy_now.clear()
                response.raise_for_status()
                engines.add(json.dumps(response.json()["analysis"]["engine"]))
    finally:
        stop.set()
        poller.join()
    say(f"classify engines: {sorted(engines)}")
    say(
        "classify 150 dishes over HTTP: "
        + ", ".join(f"{s:.2f}" for s in request_s)
        + " s"
    )
    for name, samples in (
        ("idle", idle),
        ("during the 5-dish warm-up (not judged)", warmup),
        ("during the 150-dish classifies", busy),
    ):
        if samples:
            say(
                f"health {name}: {len(samples)} answers, p50 "
                f"{percentile(samples, 50) * 1000:.1f} ms, p95 "
                f"{percentile(samples, 95) * 1000:.1f} ms, max "
                f"{max(samples) * 1000:.1f} ms"
            )
    for latency, index, offset in slow:
        say(f"  slow: {latency * 1000:.0f} ms, request {index}, {offset:.2f} s into it")
    if not busy:
        say("FAIL: no health answer was timed during a classify")
        return 1
    if max(busy) >= 0.1:
        say("FAIL: a health answer took 100 ms or more during a classify")
        return 1
    say("PASS: every health answer during a classify took under 100 ms")
    return 0


# --- concurrent requests (#552) -------------------------------------------------


def round_seeds(dishes: int, round_number: int, clients: int) -> list[int]:
    """The menu seeds of one round: one per client, never repeated within a
    run, and the same in every configuration, so each configuration times
    the same menus (each in a backend of its own, so never a cache hit)."""
    return [
        30_000 + dishes * 1_000 + round_number * clients + i for i in range(clients)
    ]


def answer_name(status: int, body: Mapping[str, Any] | None) -> str:
    """What answered one request: ``keton``, ``rules:<reason>`` or
    ``http <status>``."""
    if status != 200 or body is None:
        return f"http {status}"
    engine = body.get("analysis", {}).get("engine", {})
    if engine.get("kind") == "model":
        return "keton"
    if engine.get("kind") == "rules":
        return f"rules:{engine.get('reason')}"
    return f"http {status}"


def concurrent_row(
    *,
    slots: int,
    threads: int,
    cpus: int | None,
    dishes: int,
    clients: int,
    seconds: Sequence[float],
    walls: Sequence[float],
    answers: Sequence[str],
) -> dict[str, Any]:
    """One configuration's summary: every request's whole time (queue wait
    included) as p50, p95 and max; the rounds' wall time (first request sent
    to last answer) as menus per minute; and what answered, counted."""
    counted: dict[str, int] = {}
    for name in answers:
        counted[name] = counted.get(name, 0) + 1
    return {
        "slots": slots,
        "threads": threads,
        "cpus": cpus,
        "dishes": dishes,
        "clients": clients,
        "requests": len(seconds),
        "p50": percentile(seconds, 50),
        "p95": percentile(seconds, 95),
        "max": max(seconds),
        "menus_per_minute": 60 * clients * len(walls) / sum(walls),
        "answers": dict(sorted(counted.items())),
    }


def concurrent_table_lines(rows: Sequence[Mapping[str, Any]]) -> list[str]:
    """One Markdown table of :func:`concurrent_row` results."""
    lines = [
        "| Slots | Threads | CPUs | Dishes | At once | Requests | p50 s | p95 s "
        "| Max s | Menus per minute | Answers |",
        "|---|---|---|---|---|---|---|---|---|---|---|",
    ]
    for r in rows:
        answers = ", ".join(f"{name} {n}" for name, n in r["answers"].items())
        cells = [
            str(r["slots"]),
            str(r["threads"]),
            "all" if r["cpus"] is None else str(r["cpus"]),
            str(r["dishes"]),
            str(r["clients"]),
            str(r["requests"]),
            f"{r['p50']:.2f}",
            f"{r['p95']:.2f}",
            f"{r['max']:.2f}",
            f"{r['menus_per_minute']:.2f}",
            answers,
        ]
        lines.append("| " + " | ".join(cells) + " |")
    return lines


def _classify_body(menu: Menu) -> bytes:
    return json.dumps(
        {
            "menu": to_json(menu),
            "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
        }
    ).encode()


_HEADERS: Final = {
    "X-KetoClub-Install-Id": "0" * 32,
    "Content-Type": "application/json",
}


def _simultaneous(
    httpx: Any, base: str, bodies: Sequence[bytes], timeout: float
) -> tuple[list[float], list[str], float]:
    """``bodies`` posted to ``/v1/classify`` at once, one thread and client
    each, released together: each request's seconds and answer, and the
    wall time until the last answer."""
    count = len(bodies)
    gate = threading.Barrier(count + 1)
    seconds = [0.0] * count
    answers = [""] * count

    def one(i: int) -> None:
        with httpx.Client(base_url=base, timeout=timeout) as client:
            gate.wait()
            started = time.perf_counter()
            try:
                response = client.post(
                    "/v1/classify", content=bodies[i], headers=_HEADERS
                )
                status, body = response.status_code, response.json()
            except httpx.HTTPError as error:
                status, body = 0, None
                answers[i] = type(error).__name__
            seconds[i] = time.perf_counter() - started
            answers[i] = answers[i] or answer_name(status, body)

    workers = [threading.Thread(target=one, args=(i,)) for i in range(count)]
    for worker in workers:
        worker.start()
    gate.wait()
    began = time.perf_counter()
    for worker in workers:
        worker.join()
    return seconds, answers, time.perf_counter() - began


def _pin(process: "subprocess.Popen[bytes]", cpus: int) -> list[int]:
    """Pin ``process`` and its children (the real interpreter) to the last
    ``cpus`` logical processors: a small host, played on this machine."""
    import psutil

    total = psutil.cpu_count() or cpus
    chosen = list(range(total - cpus, total))
    root = psutil.Process(process.pid)
    for member in (root, *root.children(recursive=True)):
        member.cpu_affinity(chosen)
    return chosen


def concurrent(a: argparse.Namespace, out: TextIO) -> int:
    """For each slot count and thread count, in a backend of its own on
    127.0.0.1: one 5-dish warm-up, then per menu size ``--rounds`` rounds of
    ``--clients`` simultaneous ``POST /v1/classify``, each a menu of a new
    seed. Times every request whole, the wait for an inference slot
    included. The deadline and the dish cap are set out of the way unless
    given. Prints one JSON line per row, then one table."""
    import httpx

    say: Callable[[str], None] = lambda line: print(line, file=out, flush=True)  # noqa: E731
    rows: list[dict[str, Any]] = []
    for slots in a.slots:
        for threads in a.threads:
            with (
                tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder,
                open(a.server_log or os.devnull, "ab") as log,
            ):
                env = backend_env(
                    a.bundle,
                    Path(folder) / "bench.db",
                    MODEL_THREADS=str(threads),
                    MODEL_BATCH_SIZE="1",
                    MODEL_MAX_CONCURRENT_INFERENCES=str(slots),
                    KETON_DEADLINE_SECONDS=str(a.deadline),
                    KETON_MAX_DISHES=str(a.max_dishes),
                )
                server, base = _start_backend(env, log)
                try:
                    if not _wait_ready(base, httpx):
                        say("the backend did not report Keton ready within 120 s")
                        return 1
                    if a.cpus is not None:
                        say(f"server pinned to processors {_pin(server, a.cpus)}")
                    _simultaneous(
                        httpx, base, [_classify_body(generate_menu(5, 29_999))], 120
                    )
                    for dishes in a.dishes:
                        seconds: list[float] = []
                        walls: list[float] = []
                        answers: list[str] = []
                        for number in range(a.rounds):
                            bodies = [
                                _classify_body(generate_menu(dishes, seed))
                                for seed in round_seeds(dishes, number, a.clients)
                            ]
                            took, said, wall = _simultaneous(
                                httpx, base, bodies, a.timeout
                            )
                            seconds += took
                            answers += said
                            walls.append(wall)
                        row = concurrent_row(
                            slots=slots,
                            threads=threads,
                            cpus=a.cpus,
                            dishes=dishes,
                            clients=a.clients,
                            seconds=seconds,
                            walls=walls,
                            answers=answers,
                        )
                        rows.append(row)
                        say(json.dumps(row | {"seconds": seconds}))
                    say(f"server memory: {_tree_memory(server)}")
                finally:
                    _stop_tree(server)
    for line in concurrent_table_lines(rows):
        say(line)
    if a.json_out is not None:
        a.json_out.write_text(json.dumps(rows, indent=1), encoding="utf-8")
    return 0


# --- the first pass at a dish cap (D59) -------------------------------------------

_HEBREW: Final = re.compile(r"[֐-׿]")

_GOLDEN: Final = Path(__file__).resolve().parents[1] / "tests" / "fixtures" / "golden"

POOL_GOLDENS: Final[tuple[str, ...]] = ("text_menu.json", "fingerprint.json")
"""The golden documents whose cases' menus add Hebrew dishes to the pool."""

POOL_SEED: Final = 1216
"""The seed :func:`hebrew_dish_pool` shuffles with: one order, every run."""


def hebrew_dish_pool(
    fixtures: Path = _DEFAULT_FIXTURE.parent, golden: Path = _GOLDEN
) -> list[tuple[str, Dish]]:
    """Every committed Hebrew dish, with its category's name, once each.

    From the Wolt and 10bis fixtures (``wolt_inventa_menu.json`` through
    ``map_wolt_menu``, ``tenbis_inventa_menu.json`` through
    ``map_tenbis_menu``) and the menus of the :data:`POOL_GOLDENS` cases,
    in that order: a dish whose name has a Hebrew letter, the first of
    each (name, description, options) kept, then shuffled with
    :data:`POOL_SEED`, so a menu of any size mixes the fixtures' long
    dishes (many option groups) with the goldens' short ones. Dish text a
    real menu would carry, unlike :func:`generate_menu`'s word lists, and
    all of it already in git."""
    from app.platforms.tenbis_menu import map_tenbis_menu

    menus: list[Menu] = []
    for name, mapper in (
        ("wolt_inventa_menu.json", map_wolt_menu),
        ("tenbis_inventa_menu.json", map_tenbis_menu),
    ):
        mapped = mapper(
            json.loads((fixtures / name).read_text(encoding="utf-8")),
            ref=VenueRef(source="wolt", platform_id="bench-pool"),
            fetched_at="2026-12-16T00:00:00.000",
        )
        if mapped is None:
            raise ValueError(f"{name} is not a menu its mapper reads")
        menus.append(mapped)
    for name in POOL_GOLDENS:
        document = json.loads((golden / name).read_text(encoding="utf-8"))
        cases = document if isinstance(document, list) else []
        menus += [
            Menu.model_validate(case["menu"])
            for case in cases
            if isinstance(case, dict) and isinstance(case.get("menu"), dict)
        ]
    seen: set[str] = set()
    pool: list[tuple[str, Dish]] = []
    for menu in menus:
        for category in menu.categories:
            for dish in category.dishes:
                key = json.dumps(
                    [dish.name, dish.description, to_json(dish)["options"]],
                    ensure_ascii=False,
                )
                if _HEBREW.search(dish.name) and key not in seen:
                    seen.add(key)
                    pool.append((category.name, dish))
    random.Random(POOL_SEED).shuffle(pool)
    return pool


def pool_menu(pool: Sequence[tuple[str, Dish]], dishes: int, repeat: int) -> Menu:
    """A Wolt menu of exactly ``dishes`` dishes from ``pool``, in pool order
    (from the start again past its end), each in its own category's name.

    ``repeat`` is written into every dish id only: the classifier never
    reads an id, so repeats of one size run exactly the same Keton work,
    but the analysis cache keys on ids (``menu_digest``), so a repeat is
    never a cache hit, on this machine or on a deployed backend."""
    if dishes < 1:
        raise ValueError(f"dishes is {dishes}, must be at least 1")
    if not pool:
        raise ValueError("the pool is empty")
    categories: list[MenuCategory] = []
    for i in range(dishes):
        name, dish = pool[i % len(pool)]
        copy = dish.model_copy(update={"id": f"r{repeat}d{i}"})
        if categories and categories[-1].name == name and i % len(pool) != 0:
            categories[-1].dishes.append(copy)
        else:
            categories.append(
                MenuCategory(id=f"c{len(categories)}", name=name, dishes=[copy])
            )
    return Menu(
        venue_ref=VenueRef(source="wolt", platform_id=f"bench-pool-{dishes}"),
        currency="ILS",
        fetched_at="2026-12-16T00:00:00.000",
        categories=categories,
    )


def keton_dishes(body: Mapping[str, Any] | None) -> int:
    """How many dishes of a ``/v1/classify`` answer Keton judged: those
    whose verdict carries a confidence (the rule engine's never does)."""
    if body is None:
        return 0
    dishes = body.get("analysis", {}).get("dishes", [])
    return sum(1 for d in dishes if d.get("confidence") is not None)


def first_pass_row(
    *, dishes: int, menus: str, seconds: Sequence[float], judged: Sequence[int]
) -> dict[str, Any]:
    """One menu size's summary: the requests' median, lowest and highest
    seconds, and the fewest dishes Keton judged in any of them."""
    return {
        "dishes": dishes,
        "menus": menus,
        "requests": len(seconds),
        "median": statistics.median(seconds),
        "low": min(seconds),
        "high": max(seconds),
        "keton_dishes": min(judged),
    }


def first_pass_table_lines(rows: Sequence[Mapping[str, Any]]) -> list[str]:
    """One Markdown table of :func:`first_pass_row` results."""
    lines = [
        "| Menus | Dishes | Requests | Median s | Low s | High s | Keton dishes |",
        "|---|---|---|---|---|---|---|",
    ]
    for r in rows:
        cells = [
            str(r["menus"]),
            str(r["dishes"]),
            str(r["requests"]),
            f"{r['median']:.2f}",
            f"{r['low']:.2f}",
            f"{r['high']:.2f}",
            str(r["keton_dishes"]),
        ]
        lines.append("| " + " | ".join(cells) + " |")
    return lines


def _start_pinned(
    env: Mapping[str, str], log: Any, cpus: int | None
) -> tuple["subprocess.Popen[bytes]", str, list[int] | None]:
    """:func:`_start_backend`, pinned from birth to the last ``cpus``
    logical processors: this process takes that affinity while it starts
    the server, which inherits it (and so does the interpreter a venv's
    launcher starts), then takes its own back. The bundle's load and its
    checksum run on the small host too, so the time to ready is a cold
    start's, less the container's own."""
    if cpus is None:
        server, base = _start_backend(env, log)
        return server, base, None
    import psutil

    me = psutil.Process()
    own = me.cpu_affinity()
    total = psutil.cpu_count() or cpus
    chosen = list(range(total - cpus, total))
    me.cpu_affinity(chosen)
    try:
        server, base = _start_backend(env, log)
    finally:
        me.cpu_affinity(own)
    return server, base, chosen


def _post_classify(
    httpx: Any, base: str, body: bytes, timeout: float
) -> tuple[float, str, int]:
    """One ``/v1/classify``: its seconds, what answered, and how many dishes
    Keton judged."""
    with httpx.Client(base_url=base, timeout=timeout) as client:
        started = time.perf_counter()
        try:
            response = client.post("/v1/classify", content=body, headers=_HEADERS)
            status, answer = response.status_code, response.json()
        except (httpx.HTTPError, ValueError) as error:
            return time.perf_counter() - started, type(error).__name__, 0
        took = time.perf_counter() - started
    return took, answer_name(status, answer), keton_dishes(answer)


def tagged_menu(menu: Menu, tag: str) -> Menu:
    """``menu`` with ``tag`` written in front of every dish id. Keton never
    reads an id, so the work is the same, but the analysis cache keys on
    them (``menu_digest``): a run with a tag of its own is never answered
    from an earlier run's cache entry, as a deployed backend keeps them for
    7 days."""
    return menu.model_copy(
        update={
            "categories": [
                category.model_copy(
                    update={
                        "dishes": [
                            dish.model_copy(update={"id": f"{tag}{dish.id}"})
                            for dish in category.dishes
                        ]
                    }
                )
                for category in menu.categories
            ]
        }
    )


def _menus_for(
    kind: str, pool: Sequence[tuple[str, Dish]], dishes: int, repeat: int, tag: str
) -> Menu:
    """A menu of ``kind`` ("pool" or "generated") of ``dishes`` dishes, its
    ``repeat``-th, its dish ids tagged with ``tag``: :func:`pool_menu`, or
    :func:`generate_menu` with a seed of its own (the same text every run)."""
    if kind == "generated":
        menu = generate_menu(dishes, seed=40_000 + dishes * 1_000 + repeat)
    else:
        menu = pool_menu(pool, dishes, repeat)
    return tagged_menu(menu, tag)


def first_pass(a: argparse.Namespace, out: TextIO) -> int:
    """The first pass (D38) of one menu at a time, at each ``--dishes``:
    ``--repeats`` ``POST /v1/classify`` of that size, each timed whole, the
    median reported.

    With ``--bundle``: per size, a backend of its own on 127.0.0.1 with
    ``KETON_MAX_DISHES`` at that size (every dish goes to Keton), the
    second pass off as on Cloud Run, ``MODEL_THREADS`` from ``--threads``
    and, with ``--cpus``, pinned from birth to that many logical
    processors; its time to ready (bundle loaded, and checked when
    ``MODEL_BUNDLE_SHA256`` and ``MODEL_BUNDLE_VERSION`` are in the
    environment) is reported too. With ``--url``: a running backend, such
    as the deployed one, whose own cap and threads apply; requests start
    ``--interval`` seconds apart so its per-install Keton bucket (3 a
    minute) is never emptied. Either way one 5-dish warm-up first, and
    every dish id carries this run's tag (:func:`tagged_menu`), so no
    request is a cache hit, a rerun on the same backend included."""
    import httpx

    say: Callable[[str], None] = lambda line: print(line, file=out, flush=True)  # noqa: E731
    rows: list[dict[str, Any]] = []
    tag = f"t{time.strftime('%Y%m%d%H%M%S')}-"
    say(f"dish ids tagged {tag!r}")
    warmup = _classify_body(tagged_menu(generate_menu(5, 39_999), tag))
    pool = hebrew_dish_pool() if a.menus == "pool" else []
    for dishes in a.dishes:
        bodies = [
            _classify_body(_menus_for(a.menus, pool, dishes, repeat, tag))
            for repeat in range(a.repeats)
        ]
        seconds: list[float] = []
        judged: list[int] = []
        with (
            tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder,
            open(a.server_log or os.devnull, "ab") as log,
        ):
            server = None
            base = a.url
            try:
                if a.url is None:
                    env = backend_env(
                        a.bundle,
                        Path(folder) / "bench.db",
                        MODEL_THREADS=str(a.threads),
                        MODEL_BATCH_SIZE="1",
                        MODEL_MAX_CONCURRENT_INFERENCES="1",
                        KETON_MAX_DISHES=str(dishes),
                        KETON_BACKGROUND_TAIL="false",
                        KETON_DEADLINE_SECONDS="3600",
                    )
                    started = time.perf_counter()
                    server, base, pinned = _start_pinned(env, log, a.cpus)
                    if not _wait_ready(base, httpx, seconds=300):
                        say("the backend did not report Keton ready within 300 s")
                        return 1
                    ready = time.perf_counter() - started
                    say(
                        f"{dishes} dishes: backend ready in {ready:.2f} s"
                        + (f", pinned to processors {pinned}" if pinned else "")
                    )
                _post_classify(httpx, base, warmup, a.timeout)
                for body in bodies:
                    time.sleep(a.interval)
                    took, answer, keton = _post_classify(httpx, base, body, a.timeout)
                    seconds.append(took)
                    judged.append(keton)
                    say(
                        json.dumps(
                            {
                                "dishes": dishes,
                                "seconds": round(took, 3),
                                "answer": answer,
                                "keton_dishes": keton,
                                "at": time.strftime("%H:%M:%S"),
                            }
                        )
                    )
                if server is not None:
                    say(f"server memory: {_tree_memory(server)}")
            finally:
                if server is not None:
                    _stop_tree(server)
        rows.append(
            first_pass_row(dishes=dishes, menus=a.menus, seconds=seconds, judged=judged)
        )
    for line in first_pass_table_lines(rows):
        say(line)
    if a.json_out is not None:
        a.json_out.write_text(json.dumps(rows, indent=1), encoding="utf-8")
    return 0


def _arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Time Keton on the CPU (#532).")
    sub = p.add_subparsers(dest="command", required=True)

    def common(q: argparse.ArgumentParser) -> None:
        q.add_argument("--bundle", type=Path, required=True, help="bundle folder")
        q.add_argument("--fixture", type=Path, default=_DEFAULT_FIXTURE)
        q.add_argument(
            "--menu",
            type=Path,
            action="append",
            default=[],
            help="a raw Wolt menu to time too (repeatable; named by index)",
        )

    m = sub.add_parser("measure", help="one configuration, as JSON")
    common(m)
    m.add_argument("--threads", type=int, required=True)
    m.add_argument("--batch-size", type=int, required=True)
    m.add_argument("--max-length", type=int, required=True)
    m.add_argument("--runs", type=int, default=20)
    m.add_argument("--warmup", type=int, default=2)
    m.add_argument(
        "--cores",
        type=int,
        help="pin the process to this many physical cores first (#508)",
    )
    m.add_argument(
        "--per-dish",
        action="store_true",
        help="also time each 150-menu dish alone (#508)",
    )

    t = sub.add_parser("table", help="every configuration, one table")
    common(t)
    t.add_argument("--threads", type=int, nargs="+", default=[1, 2, 4])
    t.add_argument("--batch-sizes", type=int, nargs="+", default=[4, 8, 16])
    t.add_argument("--max-lengths", type=int, nargs="+", default=[512, 1024])
    t.add_argument("--runs", type=int, default=20)
    t.add_argument("--warmup", type=int, default=2)
    t.add_argument("--json-out", type=Path)
    t.add_argument(
        "--pin",
        action="store_true",
        help="pin each configuration to as many cores as its threads (#508)",
    )
    t.add_argument("--per-dish", action="store_true", help="as measure's")

    g = sub.add_parser("gold", help="tokens over 512, verdicts 512 vs 1024")
    common(g)
    g.add_argument("--data", type=Path, help="train_data.jsonl")
    g.add_argument("--approved", type=Path, help="APPROVED_170.json")
    g.add_argument("--menus", type=Path, help="raw Wolt menus, <slug>.json")

    h = sub.add_parser("health", help="GET /v1/health during a classify")
    common(h)
    h.add_argument("--threads", type=int, default=1)
    h.add_argument("--batch-size", type=int, default=8)
    h.add_argument("--requests", type=int, default=5)
    h.add_argument(
        "--server-log",
        type=Path,
        help="write the backend's own output here (default: discard it)",
    )

    c = sub.add_parser("concurrent", help="simultaneous /v1/classify requests")
    common(c)
    c.add_argument("--slots", type=int, nargs="+", default=[1, 2])
    c.add_argument("--threads", type=int, nargs="+", default=[1, 2])
    c.add_argument("--dishes", type=int, nargs="+", default=[60, 150])
    c.add_argument("--clients", type=int, default=3, help="requests sent at once")
    c.add_argument("--rounds", type=int, default=3)
    c.add_argument(
        "--cpus",
        type=int,
        help="pin the backend to this many logical processors (default: all)",
    )
    c.add_argument(
        "--deadline",
        type=float,
        default=3600.0,
        help="KETON_DEADLINE_SECONDS (default: long enough to cut nothing off)",
    )
    c.add_argument(
        "--max-dishes",
        type=int,
        default=100_000,
        help="KETON_MAX_DISHES (default: high enough to cap nothing)",
    )
    c.add_argument("--timeout", type=float, default=900.0, help="client seconds")
    c.add_argument("--json-out", type=Path)
    c.add_argument(
        "--server-log",
        type=Path,
        help="append the backends' own output here (default: discard it)",
    )

    f = sub.add_parser("first-pass", help="one menu at a time, at each dish count")
    where = f.add_mutually_exclusive_group(required=True)
    where.add_argument("--bundle", type=Path, help="start a backend with this bundle")
    where.add_argument("--url", help="time a running backend instead, e.g. Cloud Run")
    f.add_argument("--dishes", type=int, nargs="+", default=[100, 150, 200, 300])
    f.add_argument("--repeats", type=int, default=3)
    f.add_argument(
        "--menus",
        choices=("pool", "generated"),
        default="generated",
        help="generate_menu's, the shape of real dishes (default), or the "
        "committed Hebrew fixture dishes, whose text is shorter",
    )
    f.add_argument("--threads", type=int, default=1, help="MODEL_THREADS (--bundle)")
    f.add_argument(
        "--cpus",
        type=int,
        help="pin the backend to this many logical processors (--bundle)",
    )
    f.add_argument(
        "--interval",
        type=float,
        help="seconds to wait before each timed request "
        "(default: 0 with --bundle, 21 with --url)",
    )
    f.add_argument("--timeout", type=float, default=900.0, help="client seconds")
    f.add_argument("--json-out", type=Path)
    f.add_argument(
        "--server-log",
        type=Path,
        help="append the backends' own output here (default: discard it)",
    )
    a = p.parse_args(argv)
    if a.command == "first-pass" and a.interval is None:
        a.interval = 0.0 if a.url is None else 21.0
    return a


def main(argv: Sequence[str] | None = None, out: TextIO = sys.stdout) -> int:
    """Run one command; its exit code."""
    a = _arguments(argv)
    if a.command == "measure":
        if a.runs < 2:
            print("--runs must be at least 2", file=out)
            return 2
        result = measure(
            a.bundle,
            threads=a.threads,
            batch_size=a.batch_size,
            max_length=a.max_length,
            runs=a.runs,
            warmup=a.warmup,
            fixture=a.fixture,
            extra=a.menu,
            cores=a.cores,
            per_dish=a.per_dish,
        )
        print(json.dumps(result), file=out)
        return 0
    if a.command == "table":
        return table(a, out)
    if a.command == "gold":
        return gold(a, out)
    if a.command == "concurrent":
        return concurrent(a, out)
    if a.command == "first-pass":
        return first_pass(a, out)
    return health(a, out)


if __name__ == "__main__":
    sys.exit(main())
