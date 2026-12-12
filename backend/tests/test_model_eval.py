"""Tests for ``tools/model_eval.py`` (#533): the row picker, the text
comparison, the logit parity, the scoring functions, the reference verdicts
and a whole run over the stand-in bundle. Every input is synthetic: no real
bundle and no file from ``ml/`` (beyond the committed example card the
stand-in bundle is built from)."""

import io
import json
import sys
from collections.abc import Iterator
from pathlib import Path
from types import ModuleType
from typing import Any

import numpy as np
import pytest

from app.model import decision as decision_module
from app.model.decision import HEADS, Decision, decide, read_card
from app.model.runtime import load_bundle
from tests.keton_bundle import build_bundle, example_card
from tools.model_eval import (
    ABLATIONS,
    Rate,
    ServedText,
    Verdict,
    ablate_text,
    align_saved,
    card_dev_reference,
    colour_scores,
    compare_reference,
    confusion,
    differing,
    dig,
    dish_of,
    field_difference,
    gold_ids,
    load_offline,
    logit_parity,
    macro_f1,
    main,
    pick_rows,
    r2_eval_ids,
    reference_verdicts,
    rule_dict,
    rule_lines,
    rule_scores,
    served_dishes,
    served_texts,
    served_verdicts,
    sha256_of,
    shape_problems,
    split_text,
    text_difference,
    wilson,
    wolt_location,
)


@pytest.fixture(autouse=True)
def _offline_modules() -> Iterator[None]:
    """``load_offline`` changes ``sys.path`` and the ``derive``/``decide``
    entries of ``sys.modules`` (``test_model_decision.py`` imports the real
    ones under those names): put both back after each test."""
    path = list(sys.path)
    saved = {n: sys.modules.get(n) for n in ("derive", "decide")}
    yield
    sys.path[:] = path
    for name, module in saved.items():
        if module is None:
            sys.modules.pop(name, None)
        else:
            sys.modules[name] = module


PAID = "[תוספת אופציונלית בתשלום] "
MUST = "[בחירת חובה] "


def _text(category: str, name: str, description: str, options: str) -> str:
    return (
        f"קטגוריה: {category}\nמנה: {name}\nתיאור: {description}\nאפשרויות: {options}"
    )


def _settings() -> Any:
    return read_card(example_card())


def _random_logits(n: int, seed: int) -> dict[str, np.ndarray]:
    rng = np.random.default_rng(seed)
    s = _settings()
    out = {h: rng.normal(0, 3, (n, len(s.head_labels(h)))) for h in HEADS}
    # Make greens common enough that every branch of the guard is reached.
    out["colour"][:, 0] += 4
    out["rule"][:, 0] += 2
    # Half the rows look like a plain keto dish to the soft tree, so it says
    # green there and the random flags decide the composer's rule.
    half = n // 2
    out["facts"][:half] -= 6
    out["facts"][:half, 0] += 12
    out["type"][:half, 0] += 6
    # In every fourth of those, check_binder sits at p = 0.40: over its 0.35
    # threshold, yet too unlikely to sway the soft tree.
    out["flags"][:half, :3] = -6
    out["flags"][:half:4, 0] = np.log(0.4 / 0.6)
    return out


# --- rows -------------------------------------------------------------------

ROWS = [
    {"id": "a", "split": "train"},
    {"id": "b", "split": "dev"},
    {"id": "c", "split": "test"},
    {"id": "d", "split": "gold"},
    {"id": "e", "split": "gold"},
    {"id": "f", "split": "test_thin"},
    {"id": "g", "split": "test"},
]


def test_gold_ids_keeps_only_the_gold_role() -> None:
    approved = [
        {"dish_id": "d", "role": "gold"},
        {"dish_id": "e", "role": "prompt_example"},
    ]
    assert gold_ids(approved) == {"d"}


def test_pick_rows_takes_a_split_and_only_gold_role_rows_of_gold() -> None:
    assert [r["id"] for r in pick_rows(ROWS, "test", set())] == ["c", "g"]
    assert [r["id"] for r in pick_rows(ROWS, "dev", set())] == ["b"]
    assert [r["id"] for r in pick_rows(ROWS, "gold", {"e"})] == ["e"]
    with pytest.raises(ValueError, match="split"):
        pick_rows(ROWS, "train", set())


def test_r2_eval_ids_follows_r2_eval_filter_and_file_order() -> None:
    assert r2_eval_ids(ROWS, {"d"}) == ["b", "c", "d", "f", "g"]


def test_align_saved_by_own_ids_and_by_a_given_order() -> None:
    colour = np.arange(12, dtype=np.float32).reshape(3, 4)
    with_ids = {"ids": np.array(["x", "y", "z"]), "colour": colour}
    got = align_saved(with_ids, None, ["z", "x"])
    assert set(got) == {"colour"}
    assert got["colour"].tolist() == [colour[2].tolist(), colour[0].tolist()]
    got = align_saved({"colour": colour}, ["p", "q", "r"], ["q"])
    assert got["colour"].tolist() == [colour[1].tolist()]


def test_align_saved_refuses_what_it_cannot_align() -> None:
    colour = np.zeros((2, 4))
    with pytest.raises(ValueError, match="no ids"):
        align_saved({"colour": colour}, None, ["a"])
    with pytest.raises(ValueError, match="rows for"):
        align_saved({"colour": colour}, ["a"], ["a"])
    with pytest.raises(ValueError, match="no saved logits"):
        align_saved({"colour": colour}, ["a", "b"], ["c"])


# --- text -------------------------------------------------------------------


def test_split_text_reads_the_four_lines_or_refuses() -> None:
    assert split_text(_text("c", "n", "", "o")) == ("c", "n", "", "o")
    assert split_text("one line") is None
    assert split_text("a\nb\nc\nd") is None


@pytest.mark.parametrize(
    ("name", "training", "served", "kind"),
    [
        ("name", "x", "x", "equal"),
        ("name", "‫x", "x", "invisible characters only"),
        ("name", "Steak", "steak", "letter case only"),
        ("name", "steak", "salad", "other"),
        ("options", "", "a: b", "options only in served"),
        ("options", "a: b", "", "options only in training"),
        ("options", PAID + "a: b", "a: b", "group marks only"),
        ("options", MUST + "a: b; c: d", "c: d; a: b", "group order"),
        ("options", "a: b", "a: b; c: d", "served has more groups"),
        ("options", "a: b; c: d", "c: d", "training has more groups"),
        ("options", "a: b", "c: d", "other"),
    ],
)
def test_field_difference_names_the_kind(
    name: str, training: str, served: str, kind: str
) -> None:
    assert field_difference(name, training, served) == kind


def test_ablate_text_empties_the_named_fields_only() -> None:
    text = _text("fish", "steak", "with fries", MUST + "side: rice, salad")
    assert ablate_text(text, ()) == text
    assert ablate_text(text, ABLATIONS["options"]) == _text(
        "fish", "steak", "with fries", ""
    )
    assert ablate_text(text, ABLATIONS["options-description"]) == _text(
        "fish", "steak", "", ""
    )
    # An emptied field is written as the text builder writes an empty one.
    assert ablate_text(text, ["options"]).endswith("\nאפשרויות: ")
    assert split_text(ablate_text(text, ["name"])) == (
        "fish",
        "",
        "with fries",
        MUST + "side: rice, salad",
    )


def test_ablate_text_refuses_a_bad_text_or_field() -> None:
    with pytest.raises(ValueError, match="four labelled lines"):
        ablate_text("one line", ["options"])
    with pytest.raises(ValueError, match="unknown fields"):
        ablate_text(_text("a", "b", "c", "d"), ["price"])


def test_text_difference_is_per_field() -> None:
    a = _text("c", "n", "d", "")
    b = _text("c", "n", "d", "g: v")
    assert text_difference(a, b) == {
        "category": "equal",
        "name": "equal",
        "description": "equal",
        "options": "options only in served",
    }
    assert text_difference(a, "x") == {"text": "unparsable"}


def test_wolt_location_reads_both_id_shapes() -> None:
    assert wolt_location("venue/item1") == ("venue", "item1")
    assert wolt_location("wolt/venue/item1") == ("venue", "item1")
    assert wolt_location("syn-1") is None
    assert wolt_location("a/b/c") is None


def _assortment() -> dict[str, Any]:
    return {
        "categories": [
            {"id": "c1", "name": "Mains", "item_ids": ["i1", "i2"]},
            {"id": "c2", "name": " ", "item_ids": ["i3"]},
        ],
        "items": [
            {
                "id": "i1",
                "name": "Steak",
                "description": "With  butter",
                "price": 9000,
                "options": [
                    {
                        "option_id": "o1",
                        "name": "Side",
                        "multi_choice_config": {"total_range": {"min": 1}},
                    }
                ],
            },
            {"id": "i2", "name": "Salad", "price": 4000},
            {"id": "i3", "name": "Water", "price": 1000},
            {"id": "i4", "name": "Orphan", "price": 1000},
        ],
        "options": [
            {
                "id": "o1",
                "name": "Side",
                "values": [{"name": "Fries", "price": 0}, {"name": "Rice"}],
            }
        ],
    }


def test_served_texts_builds_each_row_or_says_why_not() -> None:
    menus: dict[str, object | None] = {"v": _assortment(), "bad": {"x": 1}}
    loads: list[str] = []

    def load(slug: str) -> object | None:
        loads.append(slug)
        return menus.get(slug)

    got = served_texts(
        ["v/i1", "wolt/v/i2", "v/i3", "v/i4", "none/i1", "bad/i1", "syn"], load
    )
    assert [g.status for g in got] == [
        "built",
        "built",
        "invalid input",
        "item not in menu",
        "no raw file",
        "menu not mapped",
        "not a Wolt id",
    ]
    assert got[0].text == _text(
        "Mains", "Steak", "With butter", MUST + "Side: Fries, Rice"
    )
    assert got[0].category == "Mains"
    assert got[0].dish is not None and got[0].dish.id == "i1"
    assert got[1].text == _text("Mains", "Salad", "", "")
    assert isinstance(got[6], ServedText) and got[6].text is None


# --- logits and scores ------------------------------------------------------


def test_logit_parity_reports_the_largest_difference_and_changes() -> None:
    s = _settings()
    served = _random_logits(5, 1)
    saved = {h: x.copy() for h, x in served.items() if h != "type"}
    saved["colour"][0, :] += 0.25
    saved["rule"][1] = -saved["rule"][1]
    saved["facts"][2] = 50.0
    got = {p.head: p for p in logit_parity(served, saved, s)}
    assert list(got) == ["colour", "rule", "facts", "flags"]
    assert got["colour"].max_abs_diff == pytest.approx(0.25)
    assert got["colour"].argmax_changes == 0
    assert got["colour"].threshold_changes is None
    assert got["rule"].argmax_changes == 1
    assert got["facts"].threshold_changes is not None
    assert got["facts"].threshold_changes > 0
    assert got["flags"].max_abs_diff == 0
    assert got["flags"].threshold_changes == 0
    with pytest.raises(ValueError, match="served"):
        logit_parity(served, {"colour": np.zeros((2, 4))}, s)
    empty = {h: np.zeros((0, x.shape[1])) for h, x in served.items()}
    assert all(p.max_abs_diff == 0 for p in logit_parity(empty, empty, s))


def test_confusion_and_macro_f1_by_hand() -> None:
    truth, pred = [0, 0, 1, 2, 2, 2], [0, 1, 1, 2, 2, 0]
    m = confusion(truth, pred)
    assert m == [[1, 1, 0, 0], [0, 1, 0, 0], [1, 0, 2, 0], [0, 0, 0, 0]]
    # F1: green 2/4, yellow 2/3, red 4/5, notADish absent counts 0.
    assert macro_f1(m) == pytest.approx((0.5 + 2 / 3 + 0.8 + 0) / 4)


def test_colour_scores_and_the_reference_comparison() -> None:
    s = colour_scores([0, 0, 1, 2, 2, 2], [0, 1, 1, 2, 2, 0])
    assert (s.n, s.correct) == (6, 4)
    assert s.accuracy == pytest.approx(4 / 6)
    assert (s.green_verdicts, s.green_correct, s.red_called_green) == (2, 1, 1)
    same = s.as_dict()
    assert compare_reference(s, {**same, "f1_yellow": 0.1}) == []
    wrong = compare_reference(s, {"accuracy": 0.5, "correct": 3})
    assert [w[0] for w in wrong] == ["accuracy", "correct"]
    assert colour_scores([], []).accuracy == 0.0


def test_card_dev_reference_and_dig() -> None:
    card = {"dev_metrics": {"n": 3, "accuracy": 1.0, "ece_raw": 0.1}}
    assert card_dev_reference(card) == {"n": 3, "accuracy": 1.0}
    assert card_dev_reference({}) == {}
    document = {"runs": {"r1/v2/seed_1": {"full": {"test": {"n": 2}}}}}
    assert dig(document, ["runs", "r1/v2/seed_1", "full", "test"]) == {"n": 2}
    with pytest.raises(KeyError):
        dig(document, ["runs", "r2"])


def test_wilson_and_rate() -> None:
    assert wilson(0, 0) == (0.0, 1.0)
    low, high = wilson(16, 16)
    assert high == 1.0 and 0.80 < low < 0.81
    assert Rate(0, 0).value is None
    assert Rate(0, 0).text() == "n/a (0/0)"
    assert Rate(3, 4).text() == "0.750 (3/4, 95% CI 0.301-0.954)"


def test_rule_scores_counts_greens_reds_and_unsure() -> None:
    truth = [0, 0, 0, 1, 2, 2, 3]
    verdicts = [
        Verdict(0, False),
        Verdict(1, True),
        Verdict(0, False),
        Verdict(0, False),
        Verdict(0, False),
        Verdict(1, True),
        Verdict(3, False),
    ]
    s = rule_scores(truth, verdicts)
    assert s.n == 7
    assert (s.accuracy.hits, s.accuracy.total) == (3, 7)
    assert (s.green_precision.hits, s.green_precision.total) == (2, 4)
    assert (s.green_recall.hits, s.green_recall.total) == (2, 3)
    assert (s.red_called_green, s.yellow_called_green) == (1, 1)
    assert (s.unsure.hits, s.unsure.total) == (2, 7)
    assert (s.unsure_true_green, s.unsure_true_red) == (1, 1)
    lines = "\n".join(rule_lines(s))
    assert "green precision            0.500 (2/4" in lines
    d = rule_dict(s)
    assert d["green_precision"]["hits"] == 2
    assert d["unsure"]["ci95"][0] < 2 / 7 < d["unsure"]["ci95"][1]
    assert json.loads(json.dumps(d)) == d


# --- verdicts ---------------------------------------------------------------


def test_reference_verdicts_equal_the_served_path_on_random_logits() -> None:
    s = _settings()
    logits = _random_logits(400, 7)
    decisions = decide(logits, s)
    dishes = [dish_of(f"r{i}", _text("c", "steak", "", "")) for i in range(400)]
    analysed = served_dishes(dishes, decisions)
    mine = served_verdicts(analysed)
    ref = reference_verdicts(logits, s, decision_module, decision_module)
    assert differing(mine, ref) == []
    colours = {v.colour for v in mine}
    assert colours >= {0, 1, 2}
    assert any(v.unsure for v in mine)
    guard_only = reference_verdicts(
        logits, s, decision_module, decision_module, compose_rule=False
    )
    # Some green stood the guard but carried a check flag: the composer
    # turned it yellow, and that rule is what makes the two references differ.
    changed = differing(ref, guard_only)
    assert changed
    assert all(guard_only[i] == Verdict(0, False) for i in changed)
    assert all(ref[i] == Verdict(1, False) for i in changed)
    assert shape_problems(analysed, [d.colour for d in decisions]) == []


def test_reference_verdicts_with_no_rows_and_foreign_colours() -> None:
    s = _settings()
    empty = {h: np.zeros((0, len(s.head_labels(h)))) for h in HEADS}
    assert reference_verdicts(empty, s, decision_module, decision_module) == []
    other = ModuleType("decide")
    other.LABELS = ["a", "b", "c", "d"]  # type: ignore[attr-defined]
    with pytest.raises(ValueError, match="colours"):
        reference_verdicts(empty, s, decision_module, other)


def test_differing_and_its_length_check() -> None:
    a = [Verdict(0, False), Verdict(1, True)]
    assert differing(a, [Verdict(0, False), Verdict(1, False)]) == [1]
    with pytest.raises(ValueError):
        differing(a, a[:1])


def _decision(colour: str) -> Decision:
    return Decision(
        colour_probabilities={},
        facts=(),
        flags=(),
        item_type="dish",
        rule_code="G1",
        head_colour=colour,
        colour=colour,
        confidence=0.9,
        unsure=False,
    )


def test_served_dishes_drop_a_not_a_dish_and_shape_problems_see_it() -> None:
    dishes = [dish_of("x", _text("c", "", "", "")), dish_of("y", "bad")]
    assert dishes[0].name == "-" and dishes[1].name == "-"
    analysed = served_dishes(dishes, [_decision("orderAsIs"), _decision("notADish")])
    assert analysed[1] is None
    assert served_verdicts(analysed) == [Verdict(0, False), Verdict(3, False)]
    first = analysed[0]
    assert first is not None
    broken = first.model_copy(update={"verdict": "modifiable", "modification": " "})
    problems = shape_problems([broken, first], ["modifiable", "notADish"])
    assert problems == [
        "row 0: modifiable with no modification",
        "row 1: a notADish item is in dishes",
    ]


def test_sha256_and_load_offline(tmp_path: Path) -> None:
    (tmp_path / "f.bin").write_bytes(b"abc")
    assert sha256_of(tmp_path / "f.bin") == (
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    )
    tags = tmp_path / "tags"
    tags.mkdir()
    (tags / "derive.py").write_text("FLAGS = ('x',)\n", encoding="utf-8")
    (tags / "decide.py").write_text("LABELS = ['y']\n", encoding="utf-8")
    sys.modules["derive"] = ModuleType("derive")  # another test's, say
    derive, decide_module = load_offline(tags)
    assert derive.FLAGS == ("x",)
    assert decide_module.LABELS == ["y"]
    load_offline(tags)
    assert sys.path.count(str(tags.resolve())) == 1


# --- a whole run ------------------------------------------------------------

_WORDS = ["steak", "salad", "fries", "pasta", "soup", "fish", "cheese", "rice"]


@pytest.fixture
def run_files(tmp_path: Path) -> dict[str, Path]:
    """A bundle whose card holds its real checksums, an assortment, data
    rows that match it, saved logits from the same graph and offline
    ``derive``/``decide`` stand-ins re-exporting the served module."""
    bundle = build_bundle(tmp_path / "bundle")
    card = json.loads((bundle / "model_card.json").read_text(encoding="utf-8"))
    card["onnx"]["sha256"] = sha256_of(bundle / "model.onnx")
    card["tokenizer"]["sha256"] = sha256_of(bundle / "tokenizer.json")
    (bundle / "model_card.json").write_text(json.dumps(card), encoding="utf-8")

    items = [
        {"id": f"i{k}", "name": f"{w} {_WORDS[-k - 1]}", "price": 100}
        for k, w in enumerate(_WORDS)
    ]
    assortment = {
        "categories": [
            {"id": "c", "name": "fish", "item_ids": [i["id"] for i in items]}
        ],
        "items": items,
        "options": [],
    }
    menus = tmp_path / "menus"
    menus.mkdir()
    (menus / "v.json").write_text(json.dumps(assortment), encoding="utf-8")
    rows = [
        {
            "id": f"v/{item['id']}",
            "split": "test",
            "text": _text("fish", str(item["name"]), "", ""),
            "v2": [["orderAsIs", "modifiable", "nonKeto"][k % 3], "G1"],
        }
        for k, item in enumerate(items)
    ]
    rows.append({"id": "x", "split": "train", "text": "", "v2": ["nonKeto", "R1"]})
    data = tmp_path / "train_data.jsonl"
    data.write_text("\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8")

    runtime = load_bundle(bundle, batch_size=4, threads=1)
    test_rows = rows[:-1]
    logits = runtime.infer([str(r["text"]) for r in test_rows])
    outputs = tmp_path / "outputs_test.npz"
    np.savez(outputs, ids=np.array([r["id"] for r in test_rows]), **logits)
    truth = [
        ["orderAsIs", "modifiable", "nonKeto"].index(r["v2"][0]) for r in test_rows
    ]
    expected = colour_scores(truth, list(np.asarray(logits["colour"]).argmax(1)))
    expect = tmp_path / "expect.json"
    expect.write_text(
        json.dumps({"runs": {"r/v2/s": {"test": expected.as_dict()}}}),
        encoding="utf-8",
    )
    tags = tmp_path / "tags"
    tags.mkdir()
    source = "from app.model.decision import CHECKS, FLAGS, LABELS, soft_tree\n"
    (tags / "derive.py").write_text(source, encoding="utf-8")
    (tags / "decide.py").write_text(source, encoding="utf-8")
    return {
        "bundle": bundle,
        "data": data,
        "outputs": outputs,
        "menus": menus,
        "expect": expect,
        "tags": tags,
        "json": tmp_path / "out.json",
    }


def _run(files: dict[str, Path], *extra: str) -> tuple[int, str]:
    out = io.StringIO()
    argv = [
        "--bundle",
        str(files["bundle"]),
        "--data",
        str(files["data"]),
        "--split",
        "test",
        "--outputs",
        str(files["outputs"]),
        "--ml-tags",
        str(files["tags"]),
        "--menus",
        str(files["menus"]),
        "--expect",
        str(files["expect"]),
        "--expect-key",
        "runs",
        "r/v2/s",
        "test",
        "--json-out",
        str(files["json"]),
        *extra,
    ]
    return main(argv, out), out.getvalue()


def test_main_passes_when_the_served_path_matches(run_files: dict[str, Path]) -> None:
    code, text = _run(run_files)
    assert code == 0, text
    assert text.rstrip().endswith("PASS")
    assert "differing rows             0 of 8" in text
    assert "differing dishes           0 of 8" in text
    result = json.loads(run_files["json"].read_text(encoding="utf-8"))
    assert result["rows"] == 8
    assert result["failures"] == []
    assert result["verdicts"]["differing"] == 0
    assert result["logits"]["heads_not_saved"] == []
    assert result["served_rule"]["n"] == 8


def test_main_fails_on_a_text_difference_and_reruns_it_end_to_end(
    run_files: dict[str, Path],
) -> None:
    rows = [
        json.loads(line)
        for line in run_files["data"].read_text(encoding="utf-8").splitlines()
    ]
    rows[0]["text"] = rows[0]["text"].replace("קטגוריה: fish", "קטגוריה: soup")
    run_files["data"].write_text(
        "\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8"
    )
    code, text = _run(run_files, "--show-text", "1")
    assert code == 1
    assert "category: other" in text
    assert "training: " in text
    assert "8. end to end: 1 rows run again on the served text" in text
    result = json.loads(run_files["json"].read_text(encoding="utf-8"))
    assert result["text"]["differing"] == 1
    assert result["end_to_end"]["rows_rerun"] == 1
    assert any(f.startswith("text:") for f in result["failures"])


def test_main_fails_on_logits_checksums_and_the_reference(
    run_files: dict[str, Path],
) -> None:
    with np.load(run_files["outputs"]) as npz:
        saved = {k: npz[k] for k in npz.files}
    saved["colour"] = -saved["colour"]
    np.savez(run_files["outputs"], **saved)
    card_path = run_files["bundle"] / "model_card.json"
    card = json.loads(card_path.read_text(encoding="utf-8"))
    card["onnx"]["sha256"] = "0" * 64
    card_path.write_text(json.dumps(card), encoding="utf-8")
    code, text = _run(run_files)
    assert code == 1
    result = json.loads(run_files["json"].read_text(encoding="utf-8"))
    failures = " | ".join(result["failures"])
    assert "checksum" in failures
    assert "colour argmax changes" in failures
    assert "reproduction" in failures


def test_main_refuses_bad_usage(run_files: dict[str, Path]) -> None:
    out = io.StringIO()
    base = ["--bundle", "b", "--data", "d", "--outputs", "o", "--ml-tags", "t"]
    assert main([*base, "--split", "gold"], out) == 2
    assert "--approved" in out.getvalue()
    out = io.StringIO()
    assert main([*base, "--split", "test", "--expect", "e"], out) == 2
    assert "go together" in out.getvalue()


def test_main_ablates_without_saved_outputs(run_files: dict[str, Path]) -> None:
    out = io.StringIO()
    argv = [
        "--bundle",
        str(run_files["bundle"]),
        "--data",
        str(run_files["data"]),
        "--split",
        "test",
        "--ml-tags",
        str(run_files["tags"]),
        "--menus",
        str(run_files["menus"]),
        "--ablate",
        "options-description",
        "--json-out",
        str(run_files["json"]),
    ]
    code, text = main(argv, out), out.getvalue()
    assert code == 0, text
    assert "ablation options-description" in text
    assert "1. text" not in text
    assert "3. reproduction" not in text
    assert "(text ablated: options-description)" in text
    result = json.loads(run_files["json"].read_text(encoding="utf-8"))
    assert result["ablate"] == "options-description"
    assert "logits" not in result
    assert "reproduction" not in result
    assert "differing_against_saved_logits" not in result["verdicts"]
    assert result["served_rule"]["n"] == 8


def test_main_wants_outputs_unless_it_ablates(run_files: dict[str, Path]) -> None:
    out = io.StringIO()
    argv = ["--bundle", "b", "--data", "d", "--split", "test", "--ml-tags", "t"]
    assert main(argv, out) == 2
    assert "--outputs is required unless --ablate" in out.getvalue()
