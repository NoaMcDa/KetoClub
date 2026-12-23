"""Tests for ``tools/model_eval_labelled.py`` (#550): the input readers, the
two engines over saved menus, the pair comparison and a whole run over the
stand-in bundle. Every menu and label is synthetic: no real bundle and no
file from ``ml/``."""

import io
import json
from pathlib import Path
from typing import Any

import numpy as np
import pytest

from app.keto.models import Dish, DishOption, Menu, MenuCategory, VenueRef, to_json
from app.model.compose import compose_dish
from app.model.decision import LABELS, decide
from app.model.dish_input import KetonDishInput
from app.model.dish_text import dish_text
from app.model.runtime import KetonRuntime, load_bundle
from app.model.sources import website
from tests.keton_bundle import build_bundle
from tools.model_eval_labelled import (
    Answer,
    Label,
    Pair,
    Verdict,
    first_dishes,
    keton_answers,
    main,
    pair_changes,
    pair_lines,
    read_labels,
    read_menus,
    read_pairs,
    rule_answers,
    sections,
    split_key,
)

G, Y, R, N = (
    LABELS.index(c) for c in ("orderAsIs", "modifiable", "nonKeto", "notADish")
)


def _dish(dish_id: str, name: str, description: str = "", **extra: Any) -> Dish:
    extra.setdefault("options", [])
    return Dish(id=dish_id, name=name, description=description, price=0, **extra)


def _menu(source: str, *categories: tuple[str, list[Dish]]) -> Menu:
    return Menu(
        venue_ref=VenueRef(source=source, platform_id="v"),  # type: ignore[arg-type]
        currency="ILS",
        fetched_at="2026-12-02T00:00:00.000",
        categories=[
            MenuCategory(id=f"c{k}", name=name, dishes=dishes)
            for k, (name, dishes) in enumerate(categories)
        ],
    )


def _lines(*rows: object) -> list[str]:
    return [json.dumps(r) for r in rows]


# --- inputs -----------------------------------------------------------------


def test_split_key() -> None:
    assert split_key("wolt.v/abc") == ("wolt.v", "abc")
    assert split_key("site/p1/x") == ("site", "p1/x")
    for bad in ("nokey", "/d", "m/"):
        with pytest.raises(ValueError, match="is not <menu stem>/<dish id>"):
            split_key(bad)


def test_read_labels_keeps_order_and_groups() -> None:
    labels = read_labels(
        [
            *_lines(
                {"key": "m/1", "verdict": "orderAsIs", "group": "food"},
                {"key": "m/2", "verdict": "notADish"},
            ),
            "",
        ]
    )
    assert labels == [Label("m/1", G, "food"), Label("m/2", N, None)]


@pytest.mark.parametrize(
    ("line", "message"),
    [
        ("{", "line 1 is not JSON"),
        ("[1]", "line 1 is not an object"),
        (json.dumps({"key": "m/1", "verdict": "green"}), "needs a key and a verdict"),
        (json.dumps({"verdict": "nonKeto"}), "needs a key and a verdict"),
        (
            json.dumps({"key": "m/1", "verdict": "nonKeto", "group": 3}),
            "group must be a string",
        ),
        (json.dumps({"key": "m", "verdict": "nonKeto"}), "is not <menu stem>"),
    ],
)
def test_read_labels_refuses_bad_lines(line: str, message: str) -> None:
    with pytest.raises(ValueError, match=message):
        read_labels([line])


def test_read_labels_refuses_a_repeated_key() -> None:
    row = {"key": "m/1", "verdict": "nonKeto"}
    with pytest.raises(ValueError, match="line 2: repeats a key"):
        read_labels(_lines(row, row))


def test_read_pairs() -> None:
    pairs = read_pairs(_lines({"key": "he/1", "of": "en/1", "tag": "he"}), ["en/1"])
    assert pairs == [Pair("he/1", "en/1", "he")]
    with pytest.raises(ValueError, match="'of' is not a labelled key"):
        read_pairs(_lines({"key": "he/1", "of": "en/9", "tag": "he"}), ["en/1"])
    with pytest.raises(ValueError, match="needs key, of and tag"):
        read_pairs(_lines({"key": "he/1", "of": "en/1"}), ["en/1"])


def test_read_menus_reads_each_stem_once(tmp_path: Path) -> None:
    menu = _menu("scan", ("Mains", [_dish("1", "Steak")]))
    (tmp_path / "a.json").write_text(json.dumps(to_json(menu)), encoding="utf-8")
    assert read_menus(tmp_path, ["a", "a"]) == {"a": menu}


# --- the two engines --------------------------------------------------------


def test_first_dishes_keeps_the_first_of_a_repeated_id() -> None:
    first, again = _dish("1", "Steak"), _dish("1", "Steak again")
    menu = _menu("scan", ("A", [first]), ("B", [again, _dish("2", "Soup")]))
    assert first_dishes(menu) == {"1": first, "2": menu.categories[1].dishes[1]}


def test_rule_answers_reads_the_rule_engine() -> None:
    menu = _menu(
        "website",
        ("Mains", [_dish("s", "Entrecote steak"), _dish("p", "Pasta bolognese")]),
    )
    answers = rule_answers(menu)
    assert answers["s"].verdict.colour == G
    assert answers["p"].verdict.colour == R
    assert all(a.decision is None and not a.verdict.unsure for a in answers.values())


@pytest.fixture(scope="module")
def runtime(tmp_path_factory: pytest.TempPathFactory) -> KetonRuntime:
    """The stand-in bundle's runtime."""
    bundle = build_bundle(tmp_path_factory.mktemp("bundle"))
    return load_bundle(bundle, batch_size=4, threads=1)


def test_keton_answers_runs_the_served_path(runtime: KetonRuntime) -> None:
    menu = _menu(
        "scan",
        (
            "Mains",
            [
                _dish(
                    "1",
                    "Steak",
                    "with fries",
                    options=[
                        DishOption(
                            name="Side", values=["Fries", "Salad"], required=True
                        )
                    ],
                ),
                _dish("2", "Fish soup"),
                _dish("3", "Rice"),
            ],
        ),
    )
    rules = rule_answers(menu)
    answers = keton_answers(
        menu, ["2", "1", "2"], runtime.infer, runtime.card_settings, rules
    )
    assert list(answers) == ["2", "1"]
    # Each answer is the composer's verdict on the runtime's decision for
    # the converted text, as the server serves it (one batch, in order).
    inputs = dict(website.dish_inputs(menu))
    texts = []
    for dish_id in answers:
        dish_input = inputs[dish_id]
        assert isinstance(dish_input, KetonDishInput)
        texts.append(dish_text(dish_input))
    direct = decide(runtime.infer(texts), runtime.card_settings)
    dishes = first_dishes(menu)
    for (dish_id, answer), decision in zip(answers.items(), direct, strict=True):
        assert answer.decision == decision
        analysed = compose_dish(dishes[dish_id], decision)
        assert analysed is not None
        assert answer.verdict.colour == LABELS.index(analysed.verdict)
        assert answer.verdict.unsure == analysed.unsure


def test_keton_answers_falls_back_to_the_rules_as_the_server_does(
    runtime: KetonRuntime,
) -> None:
    # A blank category does not validate as a dish input.
    menu = _menu(
        "website", (" ", [_dish("1", "Steak")]), ("Mains", [_dish("2", "Soup")])
    )
    rules = {"1": Answer(rule_answers(menu)["1"].verdict), "2": rule_answers(menu)["2"]}
    answers = keton_answers(
        menu, ["1", "2"], runtime.infer, runtime.card_settings, rules
    )
    assert answers["1"] is rules["1"]
    assert answers["2"].decision is not None

    no_converter = _menu("tabit", ("Mains", [_dish("1", "Steak")]))
    rules = rule_answers(no_converter)

    def never(texts: object) -> dict[str, np.ndarray]:
        raise AssertionError("no inference for a source with no converter")

    answers = keton_answers(no_converter, ["1"], never, runtime.card_settings, rules)
    assert answers == {"1": rules["1"]}


def test_keton_answers_maps_not_a_dish_to_its_verdict(
    runtime: KetonRuntime, monkeypatch: pytest.MonkeyPatch
) -> None:
    import tools.model_eval_labelled as tool

    menu = _menu("website", ("Extras", [_dish("1", "Cutlery")]))
    real = tool.decide

    def as_not_a_dish(logits: Any, settings: Any) -> list[Any]:
        from dataclasses import replace

        return [replace(d, colour="notADish") for d in real(logits, settings)]

    monkeypatch.setattr(tool, "decide", as_not_a_dish)
    answers = keton_answers(
        menu, ["1"], runtime.infer, runtime.card_settings, rule_answers(menu)
    )
    assert answers["1"].verdict.colour == N
    assert answers["1"].decision is not None


# --- scores -----------------------------------------------------------------


def test_pair_changes_counts_each_kind_of_change() -> None:
    truth = [G, G, R, Y, Y]
    original = [
        Verdict(G, False),
        Verdict(Y, True),
        Verdict(R, False),
        Verdict(Y, False),
        Verdict(G, False),
    ]
    other = [
        Verdict(R, False),
        Verdict(G, False),
        Verdict(R, False),
        Verdict(Y, True),
        Verdict(G, False),
    ]
    p = pair_changes("he", truth, original, other)
    assert (p.n, p.changed, p.right_to_wrong, p.wrong_to_right, p.unsure_changed) == (
        5,
        2,
        1,
        1,
        1,
    )
    assert (p.original.hits, p.other.hits) == (3, 3)
    assert any("colour changes             2" in line for line in pair_lines(p))
    with pytest.raises(ValueError, match="differ in length"):
        pair_changes("he", truth, original, other[:2])


def test_sections_are_all_then_sources_then_groups() -> None:
    labels = [Label("a/1", G, "food"), Label("b/1", R, None), Label("a/2", Y, "drink")]
    source_of = {"a/1": "scan", "a/2": "scan", "b/1": "website"}
    assert sections(labels, source_of) == [
        ("all", [0, 1, 2]),
        ("source scan", [0, 2]),
        ("source website", [1]),
        ("group drink", [2]),
        ("group food", [0]),
    ]


# --- a whole run ------------------------------------------------------------


@pytest.fixture
def run_files(tmp_path: Path) -> dict[str, Path]:
    """A stand-in bundle, two English menus and a Hebrew version of one,
    labels with groups and the pairs between them."""
    bundle = build_bundle(tmp_path / "bundle")
    menus = tmp_path / "menus"
    menus.mkdir()
    en = _menu(
        "scan",
        ("Mains", [_dish("1", "Steak"), _dish("2", "Pasta"), _dish("3", "Fish soup")]),
    )
    he = _menu("scan", ("עיקריות", [_dish("1", "סטייק"), _dish("2", "פסטה")]))
    site = _menu("website", ("Drinks", [_dish("p1", "Cola")]))
    # A source with no Keton converter: the rule engine answers it.
    pos = _menu("tabit", ("Mains", [_dish("1", "Steak")]))
    for stem, menu in (
        ("wolt.v.en", en),
        ("wolt.v.he", he),
        ("site", site),
        ("pos", pos),
    ):
        (menus / f"{stem}.json").write_text(json.dumps(to_json(menu)), encoding="utf-8")
    labels = tmp_path / "labels.jsonl"
    labels.write_text(
        "\n".join(
            _lines(
                {"key": "wolt.v.en/1", "verdict": "orderAsIs", "group": "food"},
                {"key": "wolt.v.en/2", "verdict": "nonKeto", "group": "food"},
                {"key": "wolt.v.en/3", "verdict": "modifiable", "group": "food"},
                {"key": "site/p1", "verdict": "nonKeto", "group": "drink"},
                {"key": "pos/1", "verdict": "orderAsIs"},
            )
        ),
        encoding="utf-8",
    )
    pairs = tmp_path / "pairs.jsonl"
    pairs.write_text(
        "\n".join(
            _lines(
                {"key": "wolt.v.he/1", "of": "wolt.v.en/1", "tag": "he"},
                {"key": "wolt.v.he/2", "of": "wolt.v.en/2", "tag": "he"},
            )
        ),
        encoding="utf-8",
    )
    return {
        "bundle": bundle,
        "menus": menus,
        "labels": labels,
        "pairs": pairs,
        "json": tmp_path / "out.json",
    }


def _run(files: dict[str, Path], *extra: str) -> tuple[int, str]:
    out = io.StringIO()
    argv = [
        "--bundle",
        str(files["bundle"]),
        "--menus",
        str(files["menus"]),
        "--labels",
        str(files["labels"]),
        "--threads",
        "1",
        *extra,
    ]
    return main(argv, out), out.getvalue()


def test_main_scores_both_engines_and_the_pairs(run_files: dict[str, Path]) -> None:
    code, text = _run(
        run_files,
        "--pairs",
        str(run_files["pairs"]),
        "--json-out",
        str(run_files["json"]),
    )
    assert code == 0, text
    assert "dishes answered by the rule engine inside Keton's path: 1" in text
    for title in (
        "all",
        "source tabit",
        "source website",
        "source scan",
        "group drink",
        "group food",
    ):
        assert f"== {title}: Keton (served rule)" in text
        assert f"== {title}: rule engine" in text
    assert "== pairs he: keton" in text and "== pairs he: rules" in text
    assert "== pairs he: keton, the other versions scored alone" in text
    # Numbers only: no dish name reaches the output.
    for name in ("Steak", "Pasta", "סטייק", "Cola"):
        assert name not in text
    result = json.loads(run_files["json"].read_text(encoding="utf-8"))
    assert result["sections"]["all"]["keton"]["n"] == 5
    assert result["sections"]["all"]["rules"]["accuracy"]["total"] == 5
    assert result["pairs"]["he"]["keton"]["n"] == 2
    assert result["pairs"]["he"]["rules"]["other_scores"]["n"] == 2
    rows = {r["key"]: r for r in result["dishes"]}
    assert rows["wolt.v.he/2"]["label"] == "nonKeto"
    assert rows["wolt.v.he/2"]["pair_of"] == "wolt.v.en/2"
    assert rows["site/p1"]["group"] == "drink"
    assert rows["wolt.v.en/1"]["keton_decision"]["rule_code"]
    assert rows["pos/1"]["keton_decision"] is None
    assert rows["pos/1"]["keton"] == rows["pos/1"]["rules"]
    assert result["counts"] == {"scan": 5, "website": 1, "tabit": 1}


def test_main_runs_without_pairs_or_json(run_files: dict[str, Path]) -> None:
    code, text = _run(run_files)
    assert code == 0, text
    assert "pairs" not in text.split("\n", 1)[1]


def test_main_names_input_errors_without_text(
    run_files: dict[str, Path], tmp_path: Path
) -> None:
    bad = tmp_path / "bad.jsonl"
    bad.write_text(
        json.dumps({"key": "wolt.v.en/9", "verdict": "nonKeto"}), encoding="utf-8"
    )
    code, text = _run({**run_files, "labels": bad})
    assert code == 2
    assert "input error: no dish '9' in menu 'wolt.v.en'" in text

    bad.write_text(
        json.dumps({"key": "nomenu/1", "verdict": "nonKeto"}), encoding="utf-8"
    )
    code, text = _run({**run_files, "labels": bad})
    assert code == 2 and text.startswith("input error:")

    bad.write_text("{", encoding="utf-8")
    code, text = _run({**run_files, "labels": bad})
    assert (code, text) == (2, "input error: labels line 1 is not JSON\n")
