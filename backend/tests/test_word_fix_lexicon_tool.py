"""Tests for the tool that writes the word fix's lexicon (#570). Every dish
and word is invented; the real dish files are not in git."""

import json
from pathlib import Path

from app.reading.lexicon_fix import Lexicon
from tools.word_fix_lexicon import (
    build,
    count_dishes,
    general_words,
    main,
    strings,
    vocabulary_words,
)


def _dish(venue: str, name: str, description: str = "", **extra: object) -> dict:
    return {"venue": venue, "name": name, "description": description, **extra}


def test_a_word_must_appear_at_enough_venues() -> None:
    rows = [
        _dish("a", "גלבורת פלומך"),
        _dish("b", "גלבורת"),
        _dish("a", "פלומך שקדרון"),
    ]

    assert count_dishes(rows, 2) == {"גלבורת": 2}
    assert count_dishes(rows, 1) == {"גלבורת": 2, "פלומך": 2, "שקדרון": 1}


def test_a_dish_is_counted_once_per_venue() -> None:
    rows = [
        _dish("a", "גלבורת", "פלומך"),
        _dish("a", "גלבורת", "פלומך"),
        _dish("b", "גלבורת", "פלומך", category="שקדרון"),
        _dish("c", "Glbort 45", synthetic=True),
    ]

    assert count_dishes(rows, 1) == {"גלבורת": 2, "פלומך": 2, "שקדרון": 1}


def test_option_words_count_once_per_venue() -> None:
    rows = [
        _dish("a", "גלבורת", options_flat="טפזיל טפזיל"),
        _dish("a", "פלומך", options_flat="טפזיל"),
        _dish("b", "פלומך", options="טפזיל"),
    ]

    assert count_dishes(rows, 1)["טפזיל"] == 2


def test_every_string_of_the_vocabulary_is_read() -> None:
    document = {"a": ["גלבורת", {"key": "פלומך x"}], "b": 3, "c": "Glbort"}

    assert sorted(strings(document)) == ["Glbort", "גלבורת", "פלומך x"]
    assert vocabulary_words(document) == {"גלבורת", "פלומך"}


def test_only_general_words_with_a_food_word_near_are_kept() -> None:
    lexicon = Lexicon.of({"גלבורת": 50})
    lines = ["גלכורת", "מנסקע", "גלבורת", "גל", "two words", "גלכורת x", ""]

    assert general_words(lines, lexicon) == ["גלכורת"]


def test_the_document_holds_counts_and_general_words() -> None:
    items = [_dish("a", "גלבורת"), _dish("b", "גלבורת גלבורת")]

    document = build(items, {"x": ["גלבורת", "פלומך"]}, ["גלכורת"], 2)

    assert document["he"] == {"גלבורת": 4, "פלומך": 1}
    assert document["general"] == ["גלכורת"]
    assert set(document) == {"about", "he", "general"}


def test_the_tool_writes_the_file(tmp_path: Path) -> None:
    items = tmp_path / "items.jsonl"
    items.write_text(
        "\n".join(
            json.dumps(_dish(v, "גלבורת"), ensure_ascii=False) for v in ("a", "b", "c")
        )
        + "\n\n",
        encoding="utf-8",
    )
    general = tmp_path / "heb.words.txt"
    general.write_text("גלכורת\n", encoding="utf-8")
    out = tmp_path / "lexicon.json"

    assert (
        main(["--items", str(items), "--general", str(general), "--out", str(out)]) == 0
    )
    document = json.loads(out.read_text(encoding="utf-8"))
    assert document["he"]["גלבורת"] >= 2
    assert document["general"] == ["גלכורת"]

    assert main(["--items", str(items), "--out", str(out)]) == 0
    assert json.loads(out.read_text(encoding="utf-8"))["general"] == []
