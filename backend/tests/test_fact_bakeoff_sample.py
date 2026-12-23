"""Tests for picking the bake-off's dishes from Keton's training rows. Every
row here is invented."""

import json
from collections import Counter
from pathlib import Path
from typing import Any

import pytest

from app.facts_bakeoff.dishes import read_dishes
from app.facts_bakeoff.sample import (
    MAX_PER_VENUE,
    MAX_TEXT_LENGTH,
    dish_of_text,
    pick,
    trait_counts,
    usable,
    written,
)
from tools.sample_dishes import main

ROWS_FIXTURE = Path(__file__).parent / "fixtures" / "model" / "dish_text_rows.json"


def text(name: str, description: str = "", options: str = "") -> str:
    return (
        f"קטגוריה: עיקריות\nמנה: {name}\nתיאור: {description}\nאפשרויות: {options}"
    ).replace("אפשרויות: \n", "אפשרויות: ")


def row(row_id: str, name: str, **changes: Any) -> dict[str, Any]:
    """One training row, as ``ml/tags/step8_data.py`` writes it."""
    base: dict[str, Any] = {
        "id": row_id,
        "split": "test",
        "text": text(name, changes.pop("description", "")),
        "item_type": "dish",
        "facts": ["keto_core"],
        "flags": [],
        "venue": f"venue-{row_id}",
        "synthetic": False,
    }
    return {**base, **changes}


# --- reading a dish back from its text --------------------------------------------


def test_every_committed_dish_text_is_read_back_or_left_out() -> None:
    rows = json.loads(ROWS_FIXTURE.read_text(encoding="utf-8"))["rows"]

    read = [dish for dish in (dish_of_text(r["text"]) for r in rows) if dish]

    assert len(read) >= 0.9 * len(rows)


def test_the_marks_become_required_and_paid() -> None:
    options = (
        "[בחירת חובה] תוספת: אורז, סלט; "
        "[תוספת אופציונלית בתשלום] תוספות: ביצה; שינויים: בלי בצל"
    )

    dish = dish_of_text(text("פרגית", "על הגריל", options))

    assert dish is not None
    assert [(g["label"], g["required"]) for g in dish["options"]] == [
        ("תוספת", True),
        ("תוספות", None),
        ("שינויים", None),
    ]
    assert dish["options"][0]["values"][1] == {"name": "סלט", "paid": None}
    assert dish["options"][1]["values"] == [{"name": "ביצה", "paid": True}]


@pytest.mark.parametrize("broken", ["", "מנה: סטייק", text("")])
def test_a_text_that_is_not_a_dish_is_none(broken: str) -> None:
    assert dish_of_text(broken) is None


# --- which rows may be picked -----------------------------------------------------


def test_only_new_real_held_out_dishes_may_be_picked() -> None:
    rows = [
        row("a", "סטייק"),
        row("b", "דג", split="train"),
        row("c", "סלט", synthetic=True),
        row("d", "סטייק!"),
        row("e", "מרק"),
        row("f", "קבב", description="א" * MAX_TEXT_LENGTH),
        row("g", "לא נקרא", text="שורה אחת"),
    ]

    kept = usable(rows, exclude=frozenset({"e"}))

    assert [r.row_id for r in kept] == ["a"]
    assert kept[0].labels == {
        "item_type": "dish",
        "carb_facts": ["keto_core"],
        "carb_flags": [],
        "verdict": "orderAsIs",
    }


@pytest.mark.parametrize(
    ("name", "language"),
    [("סטייק", "Hebrew"), ("Steak", "English"), ("סטייק Ribeye", "both languages")],
)
def test_a_dish_is_told_by_its_language(name: str, language: str) -> None:
    rows = [row("a", name, text=text(name).replace("עיקריות", "-"))]

    assert language in usable(rows)[0].traits


# --- the choice -------------------------------------------------------------------


def _many() -> list[dict[str, Any]]:
    plain = [row(f"p{n:03d}", f"סטייק מספר {n}") for n in range(200)]
    rare = [
        row("x1", "שרימפס בחמאה"),
        row("x2", "Vegan burger", facts=["keto_core", "in_bread"]),
        row("x3", "פסטה", facts=["carb_body"]),
        row("x4", "עוגת גבינה", facts=["carb_body"]),
    ]
    return plain + rare


def test_the_rare_dishes_are_picked_before_more_of_the_same() -> None:
    picked = pick(usable(_many()), 10, seed=1)

    assert {"x1", "x2", "x3", "x4"} <= {r.row_id for r in picked}
    assert trait_counts(picked)["shellfish"] == 1


def test_the_same_seed_gives_the_same_sample_whatever_the_order() -> None:
    rows = usable(_many())

    first = [r.row_id for r in pick(rows, 20, seed=7)]

    assert [r.row_id for r in pick(rows[::-1], 20, seed=7)] == first
    assert [r.row_id for r in pick(rows, 20, seed=8)] != first


def test_one_restaurant_gives_two_dishes_at_most() -> None:
    rows = usable([row(f"r{n}", f"מנה {n}", venue="one") for n in range(9)])

    assert len(pick(rows, 5, seed=1)) == MAX_PER_VENUE


def test_the_dishes_file_names_no_restaurant_and_no_row() -> None:
    picked = pick(usable(_many()), 6, seed=1)

    dishes, key = written(picked, per_menu=4)

    assert [d["id"] for d in dishes] == [f"r00{n}" for n in range(1, 7)]
    assert Counter(d["menu_id"] for d in dishes) == {"m1": 4, "m2": 2}
    sent = json.dumps(dishes, ensure_ascii=False)
    assert "venue" not in sent
    assert all(r.row_id not in sent for r in picked)
    assert [k["row_id"] for k in key] == [r.row_id for r in picked]


# --- the tool ---------------------------------------------------------------------


def test_the_tool_writes_files_the_bake_off_reads_and_prints_no_dish(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    source = tmp_path / "train_data.jsonl"
    source.write_text(
        "\n".join(json.dumps(r, ensure_ascii=False) for r in _many()), encoding="utf-8"
    )
    first, second = tmp_path / "first", tmp_path / "second"
    size = ["--rows", str(source), "--count", "8", "--per-menu", "4"]

    assert main([*size, "--out", str(first)]) == 0
    retest = [*size, "--out", str(second), "--exclude", str(first / "key.jsonl")]
    assert main(retest) == 0

    assert len(read_dishes(first / "dishes.jsonl")) == 8
    ids = [
        {json.loads(line)["row_id"] for line in (out / "key.jsonl").open()}
        for out in (first, second)
    ]
    assert not ids[0] & ids[1], "a retest is on new dishes"
    printed = capsys.readouterr().out
    assert "סטייק" not in printed
    assert "never commit" in printed


def test_the_tool_says_when_there_are_too_few_dishes(tmp_path: Path) -> None:
    source = tmp_path / "train_data.jsonl"
    source.write_text(json.dumps(row("a", "סטייק")), encoding="utf-8")

    assert main(["--rows", str(source), "--out", str(tmp_path / "out")]) == 1
