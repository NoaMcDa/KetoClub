"""Tests for fixing misread Hebrew words with the food lexicon (#570).

Every word here is invented (Hebrew letters that spell no food), and every
lexicon is built in the test, except the checks on the committed lexicon
file's shape."""

import json
from pathlib import Path

import pytest

from app.reading import lexicon_fix
from app.reading.lexicon_fix import (
    LEXICON_PATH,
    Lexicon,
    distance,
    fix_lines,
    fix_text,
    fix_words,
    hebrew_words,
    load_lexicon,
)
from app.reading.reader import PageReader
from app.reading.tesseract import Tesseract
from app.reading.words import Word
from tests.reading_support import FakeTesseract, ocr_line, png, tsv

# Invented food words: a frequent one, its look-alike neighbours, and a rare
# word one look-alike swap from the frequent one.
_LEXICON = Lexicon.of(
    {
        "גלבורת": 80,  # misread as גלכורת (ב/כ look alike)
        "פלומך": 40,  # misread as פלומכ (a final letter read medial)
        "שקדרון": 60,  # misread as שקררון (ד/ר)
        "טפזיל": 30,
        "גלכורש": 1,  # a rare word the lexicon knows: never rewritten
        "זפ'קין": 25,  # with a geresh
    },
    general=["טפזיד"],
)


def test_a_look_alike_misreading_is_fixed() -> None:
    assert fix_text("גלכורת", _LEXICON) == "גלבורת"
    assert fix_text("שקררון", _LEXICON) == "שקדרון"


def test_a_final_letter_read_as_medial_is_fixed() -> None:
    assert fix_text("פלומכ", _LEXICON) == "פלומך"


def test_a_dropped_soft_letter_is_put_back() -> None:
    assert fix_text("גלבורתי", _LEXICON) == "גלבורת"
    assert fix_text("שקדרן", _LEXICON) == "שקדרון"


def test_a_correct_rare_word_is_left_alone() -> None:
    assert fix_text("גלכורש", _LEXICON) == "גלכורש"


def test_a_known_word_is_left_alone() -> None:
    assert fix_text("גלבורת", _LEXICON) == "גלבורת"


def test_a_word_far_from_every_food_word_is_left_alone() -> None:
    assert fix_text("מנסקע", _LEXICON) == "מנסקע"


def test_a_short_word_is_left_alone() -> None:
    lexicon = Lexicon.of({"עגם": 90})
    assert fix_text("עג", lexicon) == "עג"


def test_prices_numbers_and_latin_words_are_left_alone() -> None:
    for text in ("45", "₪45", "45₪", "45.90", "29/48", "(45)", "Glbort", "GLBORT"):
        assert fix_text(text, _LEXICON) == text


def test_only_the_misread_word_of_a_line_changes() -> None:
    line = "גלכורת  ‏Glbort - 45₪, פלומכ!"

    assert fix_text(line, _LEXICON) == "גלבורת  ‏Glbort - 45₪, פלומך!"


def test_a_prefix_particle_is_kept_and_its_stem_fixed() -> None:
    lexicon = Lexicon.of({"גלבורת": 800})

    assert fix_text("והגלכורת", lexicon) == "והגלבורת"
    # A prefixed fix counts a third and costs a little more: a word seen
    # 80 times is not enough to move it.
    assert fix_text("והגלכורת", _LEXICON) == "והגלכורת"


def test_a_prefix_and_a_known_word_is_known() -> None:
    assert fix_text("בגלבורת", _LEXICON) == "בגלבורת"
    assert _LEXICON.knows("בגלבורת")
    assert _LEXICON.stem("בגלבורת") == "גלבורת"
    assert _LEXICON.stem("בגל") is None


def test_a_general_word_moves_only_one_look_alike_swap() -> None:
    # ר and ל do not look alike: one plain edit (cost 1) from a very
    # frequent food word is enough to move an unknown word...
    plain = Lexicon.of({"טפזיל": 1000})
    assert fix_text("טפזיר", plain) == "טפזיל"
    # ...but never a word of the general list.
    general = Lexicon.of({"טפזיל": 1000}, general=["טפזיר"])
    assert fix_text("טפזיר", general) == "טפזיר"
    assert fix_text("טפזיד", _LEXICON) == "טפזיד"


def test_a_general_word_one_swap_away_from_a_frequent_food_word_moves() -> None:
    lexicon = Lexicon.of({"גלבורת": 5000}, general=["גלכורת"])

    assert fix_text("גלכורת", lexicon) == "גלבורת"


def test_a_geresh_word_is_matched_in_either_spelling() -> None:
    assert fix_text("זפ׳קין", _LEXICON) == "זפ׳קין"
    assert fix_text("זפ'קיו", _LEXICON) == "זפ'קין"


def test_an_empty_text_is_returned_as_it_is() -> None:
    assert fix_text("", _LEXICON) == ""
    assert fix_lines([], _LEXICON) == []


def test_fix_lines_fixes_each_line_in_order() -> None:
    lines = ["גלכורת 45", "", "Glbort", "פלומכ"]

    assert fix_lines(lines, _LEXICON) == ["גלבורת 45", "", "Glbort", "פלומך"]


def test_fix_lines_reads_the_default_lexicon(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(lexicon_fix, "default_lexicon", lambda: _LEXICON)

    assert fix_lines(["גלכורת"]) == ["גלבורת"]


def test_fix_words_keeps_every_box() -> None:
    misread = Word("גלכורת,", 10.0, 20.0, 90.0, 40.0, 20.0, None, 3)
    price = Word("45", 100.0, 20.0, 120.0, 40.0, 20.0, None, 3)

    fixed = fix_words([misread, price], _LEXICON)

    assert fixed[0] == Word("גלבורת,", 10.0, 20.0, 90.0, 40.0, 20.0, None, 3)
    assert fixed[1] is price


def test_distance_prices_look_alikes_below_other_edits() -> None:
    assert distance("גלכורת", "גלבורת", 2.0) == pytest.approx(0.4)
    assert distance("פלומכ", "פלומך", 2.0) == pytest.approx(0.2)
    assert distance("גלמורת", "גלבורת", 2.0) == pytest.approx(1.0)
    assert distance("גלבורתי", "גלבורת", 2.0) == pytest.approx(0.4)
    assert distance("גלבורת", "גלבורתי", 2.0) == pytest.approx(0.4)


def test_distance_gives_up_past_the_limit() -> None:
    assert distance("א", "אבגדה", 1.0) == 2.0
    assert distance("מנסקע", "גלבורת", 1.0) == 2.0


def test_a_choice_is_remembered() -> None:
    lexicon = Lexicon.of({"גלבורת": 80})

    assert lexicon.choose("גלכורת") == "גלבורת"
    assert lexicon.choose("גלכורת") == "גלבורת"
    assert lexicon.choose("מנסקע") is None
    assert lexicon.choose("מנסקע") is None


def test_hebrew_words_are_counted_as_the_lexicon_holds_them() -> None:
    text = "‏גלבורת, זפ׳קין and Glbort 45 שָׁקדרון"

    assert hebrew_words(text) == ["גלבורת", "זפ'קין", "שקדרון"]


def test_a_missing_or_broken_lexicon_fixes_nothing(tmp_path: Path) -> None:
    broken = tmp_path / "broken.json"
    broken.write_text("{not json", encoding="utf-8")

    for path in (tmp_path / "missing.json", broken):
        lexicon = load_lexicon(path)
        assert lexicon.counts == {}
        assert fix_text("גלכורת", lexicon) == "גלכורת"


def test_a_lexicon_file_is_read(tmp_path: Path) -> None:
    path = tmp_path / "lexicon.json"
    path.write_text(
        json.dumps({"he": {"גלבורת": 80}, "general": ["טפזיד"]}), encoding="utf-8"
    )

    lexicon = load_lexicon(path)

    assert lexicon.counts == {"גלבורת": 80}
    assert lexicon.general == frozenset({"טפזיד"})
    assert fix_text("גלכורת", lexicon) == "גלבורת"


# --- the committed lexicon ------------------------------------------------------


def _committed() -> dict[str, object]:
    document = json.loads(LEXICON_PATH.read_text(encoding="utf-8"))
    assert isinstance(document, dict)
    return document


def test_the_lexicon_file_holds_single_words_only() -> None:
    document = _committed()
    counts = document["he"]
    general = document["general"]
    assert isinstance(counts, dict) and isinstance(general, list)
    assert counts and general
    entries = [*counts, *general]
    with_space = [entry for entry in entries if any(c.isspace() for c in entry)]
    assert with_space == []
    assert all(hebrew_words(entry) == [entry] for entry in entries)
    assert all(isinstance(n, int) and n >= 1 for n in counts.values())
    assert set(document) == {"about", "he", "general"}


def test_the_default_lexicon_is_the_committed_file() -> None:
    lexicon = lexicon_fix.default_lexicon()

    assert len(lexicon.counts) == len(_committed()["he"])  # type: ignore[arg-type]
    assert lexicon_fix.default_lexicon() is lexicon


# --- the served reader ----------------------------------------------------------


def _read(word_fix: bool, monkeypatch: pytest.MonkeyPatch) -> list[str]:
    monkeypatch.setattr(lexicon_fix, "default_lexicon", lambda: _LEXICON)
    fake = FakeTesseract([tsv(ocr_line("גלכורת 45 Glbort", 60, 120, 1))])
    reader = PageReader(
        tesseract=Tesseract("tesseract"), runner=fake, word_fix=word_fix
    )
    reading = reader.read([png(300, 420)])
    return [word.text for word in reading.pages[0].words]


def test_the_reader_leaves_words_as_read_by_default(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    assert PageReader(tesseract=None).word_fix is False
    assert _read(False, monkeypatch) == ["גלכורת", "45", "Glbort"]


def test_the_reader_fixes_tesseract_words_when_asked(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    assert _read(True, monkeypatch) == ["גלבורת", "45", "Glbort"]
