"""Tests for ``tools/source_eval.py`` (#504): the labels reader, the menu
loader, the per-venue served path and rule engine, the scoring and a whole
run over the stand-in bundle. Every menu and label is synthetic."""

import io
import json
from pathlib import Path
from typing import Any

import pytest

from app.keto.models import Dish, DishOption, Menu, MenuCategory, VenueRef, to_json
from app.model.decision import LABELS
from app.model.runtime import load_bundle
from tests.keton_bundle import build_bundle
from tools.source_eval import (
    Labelled,
    VenueAnswers,
    load_menu,
    main,
    read_labels,
    score,
    venue_answers,
    verdict_rows,
)


def _menu(source: str, *, blank_category: bool = False) -> Menu:
    dishes = [
        Dish(id="d1", name="steak salad", description="butter", price=0, options=[]),
        Dish(
            id="d2",
            name="pasta cheese",
            description="",
            price=0,
            options=[DishOption(name="sauce", values=["cream", "tomato"])],
        ),
        Dish(id="d3", name="fries", description="", price=0, options=[]),
    ]
    return Menu(
        venue_ref=VenueRef(source=source, platform_id="v"),  # type: ignore[arg-type]
        currency="ILS",
        fetched_at="1970-01-01T00:00:00.000",
        categories=[
            MenuCategory(id="c1", name="fish", dishes=dishes[:2]),
            MenuCategory(
                id="c2", name=" " if blank_category else "soup", dishes=dishes[2:]
            ),
        ],
    )


def test_read_labels_takes_either_shape_and_refuses_bad_rows() -> None:
    rows = [
        {"venue": "a", "dish_id": "1", "v2": ["orderAsIs", "G1"]},
        {"venue": "a", "dish_id": 2, "label": "notADish"},
    ]
    assert read_labels(rows) == [
        Labelled("a", "1", LABELS.index("orderAsIs")),
        Labelled("a", "2", LABELS.index("notADish")),
    ]
    with pytest.raises(ValueError, match="row 1: colour 'green'"):
        read_labels([{"venue": "a", "dish_id": "1", "label": "green"}])
    with pytest.raises(ValueError, match="row 2: dish"):
        read_labels([rows[0], rows[0]])


def test_load_menu_reads_a_bare_or_wrapped_menu() -> None:
    menu = _menu("tenbis")
    assert load_menu(to_json(menu)) == menu
    assert load_menu({"url": "u", "menu": to_json(menu)}) == menu


@pytest.fixture(scope="module")
def bundle(tmp_path_factory: pytest.TempPathFactory) -> Path:
    return build_bundle(tmp_path_factory.mktemp("bundle") / "b")


def _card(bundle: Path) -> dict[str, Any]:
    card: dict[str, Any] = json.loads(
        (bundle / "model_card.json").read_text(encoding="utf-8")
    )
    return card


@pytest.mark.parametrize("source", ["tenbis", "website"])
def test_venue_answers_runs_the_served_path_and_the_rule_engine(
    bundle: Path, source: str
) -> None:
    runtime = load_bundle(bundle, batch_size=2, threads=1)
    seen: list[str] = []

    def infer(texts: Any) -> Any:
        seen.extend(texts)
        return runtime.infer(texts)

    menu = _menu(source)
    answers = venue_answers(menu, infer, runtime.card_settings, _card(bundle))
    assert set(answers.keton) == set(answers.rules) == {"d1", "d2", "d3"}
    assert answers.invalid == frozenset()
    # The source's converter wrote the text: the option group is in it.
    assert (
        seen[1]
        == "קטגוריה: fish\nמנה: pasta cheese\nתיאור: \nאפשרויות: sauce: cream, tomato"
    )
    assert all(not v.unsure for v in answers.rules.values())
    assert all(v.colour != LABELS.index("notADish") for v in answers.rules.values())


def test_venue_answers_gives_an_invalid_input_to_the_rule_engine(
    bundle: Path,
) -> None:
    runtime = load_bundle(bundle, batch_size=2, threads=1)
    answers = venue_answers(
        _menu("tenbis", blank_category=True),
        runtime.infer,
        runtime.card_settings,
        _card(bundle),
    )
    assert answers.invalid == frozenset({"d3"})
    assert answers.keton["d3"] == answers.rules["d3"]


def test_venue_answers_refuses_a_source_with_no_converter(bundle: Path) -> None:
    runtime = load_bundle(bundle, batch_size=2, threads=1)
    with pytest.raises(ValueError, match="'tabit' has no Keton converter"):
        venue_answers(
            _menu("tabit"), runtime.infer, runtime.card_settings, _card(bundle)
        )


def test_score_counts_both_engines_and_names_missing_dishes() -> None:
    from model_eval import Verdict

    green, yellow, red = (LABELS.index(c) for c in LABELS[:3])
    answers = {
        "a": VenueAnswers(
            keton={"1": Verdict(green, False), "2": Verdict(yellow, True)},
            rules={"1": Verdict(green, False), "2": Verdict(green, False)},
            invalid=frozenset({"2"}),
        )
    }
    labelled = [Labelled("a", "1", green), Labelled("a", "2", red)]
    s = score(labelled, answers)
    assert (s.keton.accuracy.hits, s.keton.n) == (1, 2)
    assert s.keton.unsure.hits == 1
    assert s.keton.red_called_green == 0
    assert s.rules.red_called_green == 1
    assert (s.rules.green_precision.hits, s.rules.green_precision.total) == (1, 2)
    assert s.invalid_inputs == 1
    assert s.venues == 1
    assert s.labels == {"orderAsIs": 1, "nonKeto": 1}
    with pytest.raises(KeyError, match="no menu for venue 'b'"):
        score([Labelled("b", "1", green)], answers)
    with pytest.raises(KeyError, match="has no dish '9'"):
        score([Labelled("a", "9", green)], answers)


def _write_run(tmp_path: Path, bundle: Path, labels: list[dict[str, Any]]) -> list[str]:
    menus = tmp_path / "menus"
    menus.mkdir(exist_ok=True)
    (menus / "v1.json").write_text(
        json.dumps({"menu": to_json(_menu("tenbis"))}), encoding="utf-8"
    )
    (menus / "v2.json").write_text(
        json.dumps(to_json(_menu("website"))), encoding="utf-8"
    )
    path = tmp_path / "labels.jsonl"
    path.write_text("\n".join(json.dumps(r) for r in labels) + "\n", encoding="utf-8")
    return [
        "--bundle",
        str(bundle),
        "--menus",
        str(menus),
        "--labels",
        str(path),
        "--json-out",
        str(tmp_path / "out.json"),
    ]


def test_main_scores_a_labelled_set(tmp_path: Path, bundle: Path) -> None:
    labels = [
        {"venue": "v1", "dish_id": "d1", "label": "orderAsIs"},
        {"venue": "v1", "dish_id": "d2", "label": "nonKeto"},
        {"venue": "v2", "dish_id": "d3", "v2": ["nonKeto", "R1"]},
    ]
    out = io.StringIO()
    argv = _write_run(tmp_path, bundle, labels)
    argv += ["--verdicts-out", str(tmp_path / "verdicts.jsonl")]
    assert main(argv, out) == 0
    text = out.getvalue()
    assert "2 venues, 3 labelled dishes" in text
    assert "Keton, the served rule" in text
    assert "the rule engine (classify_heuristic)" in text
    assert "steak" not in text  # no dish text is printed
    result = json.loads((tmp_path / "out.json").read_text(encoding="utf-8"))
    assert result["sources"] == {"tenbis": 1, "website": 1}
    rows = [
        json.loads(line)
        for line in (tmp_path / "verdicts.jsonl").read_text("utf-8").splitlines()
    ]
    assert [(r["venue"], r["dish_id"], r["label"]) for r in rows] == [
        ("v1", "d1", "orderAsIs"),
        ("v1", "d2", "nonKeto"),
        ("v2", "d3", "nonKeto"),
    ]
    assert set(rows[0]) == {
        "venue",
        "dish_id",
        "label",
        "keton",
        "keton_unsure",
        "rules",
        "invalid_input",
    }
    assert result["labels"] == {"orderAsIs": 1, "nonKeto": 2}
    assert result["keton"]["n"] == result["rules"]["n"] == 3


def test_main_refuses_what_it_cannot_score(tmp_path: Path, bundle: Path) -> None:
    out = io.StringIO()
    bad = [{"venue": "v1", "dish_id": "d1", "label": "green"}]
    assert main(_write_run(tmp_path, bundle, bad), out) == 2
    assert "labels: row 1" in out.getvalue()
    out = io.StringIO()
    missing = [{"venue": "nowhere", "dish_id": "d1", "label": "nonKeto"}]
    assert main(_write_run(tmp_path, bundle, missing), out) == 2
    assert "no menu file for venue 'nowhere'" in out.getvalue()
    out = io.StringIO()
    unknown = [{"venue": "v1", "dish_id": "d9", "label": "nonKeto"}]
    assert main(_write_run(tmp_path, bundle, unknown), out) == 2
    assert "has no dish 'd9'" in out.getvalue()


def test_verdict_rows_hold_ids_and_colours_only() -> None:
    from model_eval import Verdict

    answers = {
        "a": VenueAnswers(
            keton={"1": Verdict(1, True)},
            rules={"1": Verdict(0, False)},
            invalid=frozenset(),
        )
    }
    assert verdict_rows([Labelled("a", "1", 2)], answers) == [
        {
            "venue": "a",
            "dish_id": "1",
            "label": "nonKeto",
            "keton": "modifiable",
            "keton_unsure": True,
            "rules": "orderAsIs",
            "invalid_input": False,
        }
    ]
