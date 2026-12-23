"""Tests for ``tools/model_bench.py`` (#532): the menu generator, the
percentile arithmetic and the summary, with no bundle. The one test that
runs the Keton path uses the stand-in bundle of ``keton_bundle.py``."""

import json
import random
import re
from pathlib import Path

import numpy as np
import pytest

from app.keto.models import Menu, to_json
from app.model.dish_input import KetonDishInput
from app.model.dish_text import MANDATORY_MARK, PAID_MARK, dish_text
from app.model.runtime import load_bundle
from app.model.sources import website
from app.services.analysis_cache import menu_digest
from tests.keton_bundle import build_bundle
from tools.model_bench import (
    PERCENTILES,
    SHAPE,
    WORDS,
    Timing,
    answer_name,
    backend_env,
    bench_menus,
    classify_menu,
    concurrent_row,
    concurrent_table_lines,
    dish_inputs,
    dish_latencies,
    first_pass_row,
    first_pass_table_lines,
    fixture_menu,
    generate_menu,
    hebrew_dish_pool,
    keton_dishes,
    main,
    measure,
    percentile,
    pinned_cpus,
    pool_menu,
    round_seeds,
    sample_quantiles,
    table_lines,
    tagged_menu,
    time_runs,
)

_FIXTURE = Path(__file__).resolve().parents[2] / "test" / "fixtures" / "menus"


@pytest.mark.parametrize("dishes", [1, 60, 150])
def test_the_generator_gives_that_many_valid_keton_inputs(dishes: int) -> None:
    menu = generate_menu(dishes, seed=1)
    assert len(menu.all_dishes()) == dishes
    inputs = website.dish_inputs(menu)
    assert len(inputs) == dishes
    assert all(isinstance(d, KetonDishInput) for _, d in inputs)
    assert len(dish_inputs(menu)) == dishes
    assert len({d.id for d in menu.all_dishes()}) == dishes


def test_the_same_seed_gives_the_same_menu_and_another_seed_another() -> None:
    first = to_json(generate_menu(150, seed=532))
    assert first == to_json(generate_menu(150, seed=532))
    assert first != to_json(generate_menu(150, seed=533))
    assert first != to_json(generate_menu(149, seed=532))


def test_a_generated_menu_is_a_wire_menu() -> None:
    menu = generate_menu(60, seed=7)
    assert Menu.model_validate(to_json(menu)) == menu
    assert menu.venue_ref.source == "website"


def test_the_menu_is_hebrew_from_the_word_list() -> None:
    menus = [generate_menu(150, seed=s) for s in range(3)]
    words = set(WORDS)
    texts = []
    for menu in menus:
        for dish in menu.all_dishes():
            assert set(dish.name.split()) <= words
            assert set(dish.description.split()) <= words
            for option in dish.options:
                assert set(option.name.split()) <= words
                assert all(set(v.split()) <= words for v in option.values)
        texts += [dish_text(d) for d in dish_inputs(menu)]
    joined = "\n".join(texts)
    # The website converter does not know which group is mandatory or paid.
    assert MANDATORY_MARK not in joined
    assert PAID_MARK not in joined


def test_the_shape_follows_the_measured_quantiles() -> None:
    dishes = [d for s in range(10) for d in generate_menu(150, seed=s).all_dishes()]
    groups = [len(d.options) for d in dishes]
    # About half the real dishes have no option group (median 1, p40 0).
    assert 0.3 < sum(g == 0 for g in groups) / len(groups) < 0.6
    assert percentile(groups, 90) == pytest.approx(5, abs=2)
    described = [len(d.description.split()) for d in dishes]
    assert percentile(described, 50) == pytest.approx(6, abs=2)


def test_a_draw_stays_within_the_table_and_follows_it() -> None:
    rng = random.Random(0)
    values = SHAPE["values"]
    draws = [sample_quantiles(rng, values) for _ in range(5000)]
    assert min(draws) >= values[0] and max(draws) <= values[-1]
    assert percentile(draws, 50) == pytest.approx(values[PERCENTILES.index(50)], 1)
    assert percentile(draws, 90) == pytest.approx(values[PERCENTILES.index(90)], 1)


def test_a_draw_needs_a_value_per_percentile() -> None:
    with pytest.raises(ValueError):
        sample_quantiles(random.Random(0), (1, 2, 3))


def test_no_dishes_is_refused() -> None:
    with pytest.raises(ValueError):
        generate_menu(0, seed=1)


@pytest.mark.parametrize("q", [0, 5, 25, 50, 90, 95, 99, 100])
def test_the_percentile_matches_numpys_linear_method(q: float) -> None:
    samples = [3.0, 1.0, 4.0, 1.5, 9.0, 2.6, 5.0, 3.5, 8.9, 7.0, 0.1]
    assert percentile(samples, q) == pytest.approx(float(np.percentile(samples, q)))


def test_the_percentile_by_hand() -> None:
    assert percentile([1, 2, 3, 4], 50) == 2.5
    assert percentile([10, 20], 95) == pytest.approx(19.5)
    assert percentile([7], 95) == 7
    assert percentile([5, 1, 3], 0) == 1
    assert percentile([5, 1, 3], 100) == 5


@pytest.mark.parametrize("q", [-1, 100.5])
def test_a_percentile_outside_the_range_is_refused(q: float) -> None:
    with pytest.raises(ValueError):
        percentile([1, 2], q)


def test_no_samples_have_no_percentile() -> None:
    with pytest.raises(ValueError):
        percentile([], 50)


def test_a_timing_summarises_its_samples() -> None:
    timing = Timing.of([0.4, 0.1, 0.3, 0.2, 1.0])
    assert timing.runs == 5
    assert timing.p50 == 0.3
    assert timing.p95 == pytest.approx(0.88)
    assert (timing.low, timing.high) == (0.1, 1.0)


def test_the_loop_warms_up_untimed_then_times_each_run() -> None:
    calls: list[int] = []
    samples = time_runs(lambda: calls.append(1), warmup=2, runs=5)
    assert len(calls) == 7
    assert len(samples) == 5
    assert all(s >= 0 for s in samples)


def test_the_committed_wolt_fixture_maps_to_56_valid_dishes() -> None:
    menu = fixture_menu(_FIXTURE / "inventa_with_options.json")
    assert len(dish_inputs(menu)) == 56


def test_a_file_the_mapper_refuses_is_an_error(tmp_path: Path) -> None:
    path = tmp_path / "menu.json"
    path.write_text("[]", encoding="utf-8")
    with pytest.raises(ValueError):
        fixture_menu(path)


def test_the_bench_menus_are_60_150_and_the_fixture() -> None:
    menus = bench_menus(_FIXTURE / "inventa_with_options.json")
    assert {k: len(m.all_dishes()) for k, m in menus.items()} == {
        "gen60": 60,
        "gen150": 150,
        "inventa56": 56,
    }


def test_the_keton_path_answers_every_dish(tmp_path: Path) -> None:
    runtime = load_bundle(build_bundle(tmp_path / "b"), batch_size=8, threads=1)
    menu = generate_menu(60, seed=2)
    analysis = classify_menu(runtime, menu)
    decided = len(analysis.dishes) + len(analysis.unclassified)
    assert 0 < len(analysis.dishes) <= decided <= 60


def test_the_table_has_a_row_per_configuration() -> None:
    result = {
        "threads": 2,
        "batch_size": 8,
        "max_length": 1024,
        "load_s": 2.5,
        "first_request_s": 1.25,
        "rss_after_load": 900 * 2**20,
        "memory": {"rss": 1, "peak_rss": 1200 * 2**20, "peak_private": 2**30},
        "menus": {"gen60": {"p50": 1.0, "p95": 1.5}},
    }
    lines = table_lines([result, result | {"threads": 4}])
    assert len(lines) == 4
    assert lines[2] == (
        "| 2 | 8 | 1024 | 2.50 | 1.25 | 1.00 / 1.50 | 900 | 1,200 | 1,024 |"
    )
    assert lines[0].count("|") == lines[2].count("|")


# --- concurrent requests (#552) ---------------------------------------------


def test_round_seeds_are_new_in_every_round_and_size() -> None:
    seeds = [
        seed
        for dishes in (60, 150)
        for number in range(5)
        for seed in round_seeds(dishes, number, 3)
    ]
    assert len(seeds) == len(set(seeds)) == 30
    assert round_seeds(60, 2, 3) == round_seeds(60, 2, 3)
    menus = {to_json(generate_menu(60, s))["venueRef"]["platformId"] for s in seeds}
    assert len(menus) == 30


@pytest.mark.parametrize(
    ("status", "body", "name"),
    [
        (200, {"analysis": {"engine": {"kind": "model"}}}, "keton"),
        (
            200,
            {"analysis": {"engine": {"kind": "rules", "reason": "timeout"}}},
            "rules:timeout",
        ),
        (200, {"analysis": {"engine": {"kind": "unknown"}}}, "http 200"),
        (429, {"reason": "rateLimited"}, "http 429"),
        (502, None, "http 502"),
    ],
)
def test_an_answer_is_named_by_its_engine(
    status: int, body: dict[str, object] | None, name: str
) -> None:
    assert answer_name(status, body) == name


def test_a_concurrent_row_summarises_whole_requests_and_rounds() -> None:
    row = concurrent_row(
        slots=1,
        threads=2,
        cpus=None,
        dishes=60,
        clients=3,
        seconds=[4.0, 8.0, 12.0, 4.0, 8.0, 12.0],
        walls=[12.0, 12.0],
        answers=["keton"] * 5 + ["rules:timeout"],
    )
    assert row["requests"] == 6
    assert (row["p50"], row["max"]) == (8.0, 12.0)
    assert row["p95"] == pytest.approx(12.0)
    assert row["menus_per_minute"] == pytest.approx(15.0)
    assert row["answers"] == {"keton": 5, "rules:timeout": 1}
    lines = concurrent_table_lines([row, row | {"cpus": 1}])
    assert len(lines) == 4
    assert lines[2] == (
        "| 1 | 2 | all | 60 | 3 | 6 | 8.00 | 12.00 | 12.00 | 15.00 "
        "| keton 5, rules:timeout 1 |"
    )
    assert lines[3].split(" | ")[2] == "1"
    assert lines[0].count("|") == lines[2].count("|")


def test_a_bench_backend_runs_keton_alone_with_the_settings_given(
    tmp_path: Path,
) -> None:
    env = backend_env(
        tmp_path / "bundle", tmp_path / "b.db", MODEL_MAX_CONCURRENT_INFERENCES="2"
    )
    assert env["CLASSIFIER_ENGINE"] == "keton"
    assert env["PREDICTION_LOG_ENABLED"] == "false"
    assert env["MODEL_BUNDLE_PATH"] == str((tmp_path / "bundle").resolve())
    assert env["DATABASE_URL"] == f"sqlite:///{tmp_path / 'b.db'}"
    assert env["MODEL_MAX_CONCURRENT_INFERENCES"] == "2"


def test_the_concurrent_command_parses_with_its_defaults(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    import tools.model_bench as bench

    seen: list[object] = []
    monkeypatch.setattr(bench, "concurrent", lambda a, out: seen.append(a) or 0)

    assert main(["concurrent", "--bundle", "b"]) == 0
    [a] = seen
    assert (a.slots, a.threads, a.dishes) == ([1, 2], [1, 2], [60, 150])
    assert (a.clients, a.rounds, a.cpus) == (3, 3, None)
    assert a.deadline >= 3600 and a.max_dishes >= 100_000


def test_each_dish_is_timed_alone_after_an_untimed_warmup(tmp_path: Path) -> None:
    runtime = load_bundle(build_bundle(tmp_path / "b"), batch_size=8, threads=1)
    texts = [dish_text(d) for d in dish_inputs(generate_menu(6, seed=3))]
    batches: list[int] = []
    infer = runtime.infer

    def counting(rows: list[str]) -> object:
        batches.append(len(rows))
        return infer(rows)

    runtime.infer = counting  # type: ignore[method-assign]
    samples = dish_latencies(runtime, texts, warmup=2)
    assert len(samples) == 6
    assert batches == [1] * 8
    assert all(s >= 0 for s in samples)


@pytest.mark.parametrize(
    ("count", "logical", "physical", "expected"),
    [
        (1, 16, 8, [0]),
        (4, 16, 8, [0, 2, 4, 6]),
        (2, 8, 8, [0, 1]),
        (3, 12, 6, [0, 2, 4]),
        (2, 6, 4, [0, 1]),
    ],
)
def test_pinned_cpus_take_one_per_physical_core(
    count: int, logical: int, physical: int, expected: list[int]
) -> None:
    assert pinned_cpus(count, logical=logical, physical=physical) == expected


@pytest.mark.parametrize(
    ("count", "logical", "physical"),
    [(0, 16, 8), (9, 16, 8), (1, 4, 8), (1, 1, 0)],
)
def test_pinned_cpus_refuse_what_the_machine_lacks(
    count: int, logical: int, physical: int
) -> None:
    with pytest.raises(ValueError):
        pinned_cpus(count, logical=logical, physical=physical)


def test_a_measure_reports_the_load_the_menus_and_each_dish(tmp_path: Path) -> None:
    result = measure(
        build_bundle(tmp_path / "b"),
        threads=1,
        batch_size=1,
        max_length=64,
        runs=2,
        warmup=0,
        fixture=_FIXTURE / "inventa_with_options.json",
        per_dish=True,
    )
    assert result["cpus"] is None
    assert set(result["menus"]) == {"gen60", "gen150", "inventa56"}
    assert result["per_dish"]["runs"] == 150
    after_load = result["memory_after_load"]
    assert result["rss_after_load"] == after_load["rss"]
    assert result["memory"]["peak_rss"] >= after_load["peak_rss"]


# --- first-pass (D59) -----------------------------------------------------------

_HEBREW_LETTER = re.compile(r"[\u0590-\u05ff]")


def test_the_pool_is_the_committed_hebrew_dishes_once_each() -> None:
    pool = hebrew_dish_pool()
    assert len(pool) >= 200
    assert all(_HEBREW_LETTER.search(dish.name) for _, dish in pool)
    keys = {
        json.dumps([d.name, d.description, to_json(d)["options"]], ensure_ascii=False)
        for _, d in pool
    }
    assert len(keys) == len(pool)
    assert any(dish.options for _, dish in pool)
    assert [d.name for _, d in pool] == [d.name for _, d in hebrew_dish_pool()]


@pytest.mark.parametrize("dishes", [1, 100, 300])
def test_a_pool_menu_has_that_many_valid_dishes_with_unique_ids(dishes: int) -> None:
    pool = hebrew_dish_pool()
    menu = pool_menu(pool, dishes, repeat=0)

    assert len(menu.all_dishes()) == dishes
    assert len({d.id for d in menu.all_dishes()}) == dishes
    assert len({c.id for c in menu.categories}) == len(menu.categories)
    assert all(isinstance(d, KetonDishInput) for _, d in website.dish_inputs(menu))
    assert [d.name for d in menu.all_dishes()][: min(dishes, len(pool))] == [
        d.name for _, d in pool[:dishes]
    ]


def test_repeats_read_the_same_text_but_are_never_a_cache_hit() -> None:
    pool = hebrew_dish_pool()
    first, second = pool_menu(pool, 150, repeat=0), pool_menu(pool, 150, repeat=1)

    def texts(menu: Menu) -> list[str]:
        return [dish_text(d) for _, d in website.dish_inputs(menu)]  # type: ignore[arg-type]

    assert texts(first) == texts(second)
    assert menu_digest(first) != menu_digest(second)


def test_a_tag_keeps_the_text_and_moves_the_cache_key() -> None:
    # A rerun on a deployed backend (step 11) must not be a cache hit.
    for menu in (pool_menu(hebrew_dish_pool(), 120, repeat=0), generate_menu(60, 7)):
        once, again = tagged_menu(menu, "t1-"), tagged_menu(menu, "t2-")

        def texts(m: Menu) -> list[str]:
            return [dish_text(d) for _, d in website.dish_inputs(m)]  # type: ignore[arg-type]

        assert texts(once) == texts(again) == texts(menu)
        assert len({menu_digest(menu), menu_digest(once), menu_digest(again)}) == 3
        ids = [dish.id for dish in once.all_dishes()]
        assert len(set(ids)) == len(ids)
        assert all(dish_id.startswith("t1-") for dish_id in ids)


def test_a_pool_menu_refuses_nothing_to_draw_from() -> None:
    with pytest.raises(ValueError):
        pool_menu(hebrew_dish_pool(), 0, repeat=0)
    with pytest.raises(ValueError):
        pool_menu([], 5, repeat=0)


def test_keton_dishes_counts_the_verdicts_with_a_confidence() -> None:
    body = {
        "analysis": {
            "dishes": [{"confidence": 0.9}, {"confidence": None}, {}, {"confidence": 0}]
        }
    }
    assert keton_dishes(body) == 2
    assert keton_dishes(None) == 0
    assert keton_dishes({}) == 0


def test_a_first_pass_row_and_its_table() -> None:
    row = first_pass_row(
        dishes=150, menus="pool", seconds=[20.0, 18.0, 25.0], judged=[147, 147, 146]
    )
    assert (row["median"], row["low"], row["high"]) == (20.0, 18.0, 25.0)
    assert (row["requests"], row["keton_dishes"]) == (3, 146)
    lines = first_pass_table_lines([row])
    assert lines[2] == "| pool | 150 | 3 | 20.00 | 18.00 | 25.00 | 146 |"
    assert lines[0].count("|") == lines[2].count("|")


def test_the_first_pass_command_parses_with_its_defaults(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    import tools.model_bench as bench

    seen: list[object] = []
    monkeypatch.setattr(bench, "first_pass", lambda a, out: seen.append(a) or 0)

    assert main(["first-pass", "--bundle", "b"]) == 0
    assert main(["first-pass", "--url", "https://example.test", "--dishes", "120"]) == 0
    local, remote = seen
    assert (local.dishes, local.repeats, local.menus) == (
        [100, 150, 200, 300],
        3,
        "generated",
    )
    assert (local.threads, local.cpus, local.interval) == (1, None, 0.0)
    assert (remote.url, remote.dishes, remote.interval) == (
        "https://example.test",
        [120],
        21.0,
    )
    with pytest.raises(SystemExit):
        main(["first-pass", "--bundle", "b", "--url", "https://example.test"])
