"""Tests for running Tesseract and reading its TSV (#506). Tesseract itself
is a stand-in (``tests/reading_support.FakeTesseract``); the one test that
runs the real one is skipped unless ``TESSERACT_CMD`` names it."""

import logging
import os
import subprocess
import sys
from pathlib import Path

import pytest

from app.reading import pdf
from app.reading import tesseract as tesseract_module
from app.reading.tessdata import BEST_MODELS, DEFAULT_DIR
from app.reading.tesseract import (
    MIN_CONFIDENCE,
    Tesseract,
    configured,
    models_folder,
    parse_tsv,
    read_words,
)
from tests.reading_support import FakeTesseract, OcrWord, TextLine, text_pdf, tsv


def test_the_command_reads_standard_input_and_writes_tsv() -> None:
    assert Tesseract("tesseract").arguments() == [
        "tesseract",
        "stdin",
        "stdout",
        "-l",
        "heb+eng",
        "--psm",
        "3",
        "-c",
        "tessedit_create_tsv=1",
        "-c",
        "tessedit_create_txt=0",
    ]
    with_models = Tesseract("tesseract", "/models").arguments()
    assert with_models[3:5] == ["--tessdata-dir", "/models"]


def test_the_tsv_is_read_as_words_on_their_lines() -> None:
    text = tsv(
        [
            OcrWord("‏סלט", 300, 10, 60, 30, line=1),
            OcrWord("ירוק", 220, 12, 70, 28, line=1),
            OcrWord("48", 20, 11, 40, 30, line=1),
            OcrWord("עגבניות", 250, 60, 110, 30, line=2),
        ]
    )

    words = parse_tsv(text)

    assert [(w.text, w.line) for w in words] == [
        ("סלט", 0),
        ("ירוק", 0),
        ("48", 0),
        ("עגבניות", 1),
    ]
    first = words[0]
    assert (first.x0, first.y0, first.x1, first.y1) == (300, 10, 360, 40)
    assert first.size == 30
    assert first.bold is None


def test_rows_that_are_no_word_are_dropped() -> None:
    rows = [
        tsv([OcrWord("kept", 0, 0, 40, 20)]).rstrip("\n"),
        "4\t1\t1\t1\t1\t0\t0\t0\t100\t20\t-1\t",
        f"5\t1\t1\t1\t1\t2\t50\t0\t40\t20\t{MIN_CONFIDENCE - 1}\tunsure",
        "5\t1\t1\t1\t1\t3\t90\t0\t40\t20\t96\t   ",
        "5\t1\t1\t1\t1\t4\tx\t0\t40\t20\t96\tbroken",
        "5\t1\t1\t1\t1\t5\t130\t0\t0\t20\t96\tflat",
        "5\t1\t1",
    ]

    words = parse_tsv("\r\n".join(rows))

    assert [word.text for word in words] == ["kept"]


def test_a_word_with_a_tab_in_its_text_is_kept_whole() -> None:
    row = "5\t1\t1\t1\t1\t1\t0\t0\t40\t20\t96\ta\tb"

    assert [word.text for word in parse_tsv(row)] == ["a\tb"]


def test_lines_are_numbered_by_block_paragraph_and_line() -> None:
    rows = [
        "5\t1\t1\t1\t1\t1\t0\t0\t40\t20\t96\tone",
        "5\t1\t2\t1\t1\t1\t0\t30\t40\t20\t96\ttwo",
        "5\t1\t1\t1\t1\t2\t50\t0\t40\t20\t96\tthree",
        "5\t1\t1\t2\t1\t1\t0\t60\t40\t20\t96\tfour",
    ]

    assert [word.line for word in parse_tsv("\n".join(rows))] == [0, 1, 0, 2]


def test_tesseract_gets_the_image_on_standard_input_and_one_thread() -> None:
    fake = FakeTesseract([tsv([OcrWord("salmon", 0, 0, 90, 30)])])

    words = read_words(b"P5 image", Tesseract("tesseract", "", 12.5), runner=fake)

    assert words is not None and [word.text for word in words] == ["salmon"]
    call = fake.calls[0]
    assert call["input"] == b"P5 image"
    assert call["timeout"] == 12.5
    assert call["capture_output"] is True
    assert call["check"] is False
    assert call["env"]["OMP_THREAD_LIMIT"] == "1"


@pytest.mark.parametrize(
    "answer",
    [
        None,
        subprocess.TimeoutExpired("tesseract", 1),
        OSError("not found"),
        ValueError(),
    ],
    ids=["failed", "timeout", "not_started", "bad_arguments"],
)
def test_a_failed_run_is_no_words(
    answer: BaseException | None, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.WARNING)

    words = read_words(b"image", Tesseract("tesseract"), runner=FakeTesseract([answer]))

    assert words is None
    assert "tesseract outcome=" in caplog.text


def test_no_command_is_no_tesseract() -> None:
    assert configured("", "", 30) is None
    assert configured("   ", "/models", 30) is None


def test_a_command_that_names_nothing_is_no_tesseract(
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.WARNING)

    assert configured("no-such-tesseract-506", "", 30) is None
    assert "tesseract not found" in caplog.text
    assert "no-such-tesseract-506" not in caplog.text


def test_a_command_that_runs_is_resolved_to_its_path() -> None:
    tesseract = configured(sys.executable, " /models ", 9)

    assert tesseract is not None
    assert Path(tesseract.command).samefile(sys.executable)
    assert tesseract.tessdata_dir == "/models"
    assert tesseract.timeout_seconds == 9


# --- which models: tessdata_best by default (#571) ------------------------------


def _best_folder(folder: Path, names: tuple[str, ...] = tuple(BEST_MODELS)) -> Path:
    folder.mkdir(parents=True, exist_ok=True)
    for name in names:
        (folder / name).write_bytes(b"a stand-in model")
    return folder


def test_the_default_folder_is_tessdata_best_beside_app() -> None:
    assert DEFAULT_DIR.name == "tessdata_best"
    assert (DEFAULT_DIR.parent / "app" / "reading" / "tessdata.py").is_file()
    assert set(BEST_MODELS) == {"heb.traineddata", "eng.traineddata"}


def test_with_no_tessdata_dir_the_tessdata_best_folder_is_read(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.WARNING)
    best = _best_folder(tmp_path / "tessdata_best")

    assert models_folder("", best) == str(best)
    assert models_folder("  ", best) == str(best)
    assert "tesseract models" not in caplog.text


def test_a_tessdata_dir_that_is_set_wins_over_the_default(tmp_path: Path) -> None:
    best = _best_folder(tmp_path / "tessdata_best")

    assert models_folder(" /models ", best) == "/models"
    assert models_folder("/models", tmp_path / "missing") == "/models"


@pytest.mark.parametrize("present", [(), ("heb.traineddata",), ("eng.traineddata",)])
def test_without_both_best_models_tesseract_reads_its_own_with_a_warning(
    tmp_path: Path, caplog: pytest.LogCaptureFixture, present: tuple[str, ...]
) -> None:
    caplog.set_level(logging.WARNING)
    folder = _best_folder(tmp_path / "user-name-in-path" / "tessdata_best", present)

    assert models_folder("", folder) == ""
    assert "tesseract models=installed" in caplog.text
    assert "tools/fetch_tessdata.py" in caplog.text
    # The line names no folder: a path may hold a user's name.
    assert "user-name-in-path" not in caplog.text


def test_a_folder_that_cannot_be_looked_into_falls_back_and_never_raises(
    tmp_path: Path,
    caplog: pytest.LogCaptureFixture,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # As in an image whose model folder lacks the execute bit: stat raises.
    caplog.set_level(logging.WARNING)
    best = _best_folder(tmp_path / "tessdata_best")

    def refused(self: Path) -> bool:
        raise PermissionError(13, "Permission denied", str(self))

    monkeypatch.setattr(Path, "is_file", refused)

    assert models_folder("", best) == ""
    assert "tesseract models=installed" in caplog.text


def test_configured_reads_the_default_folder_when_tessdata_dir_is_empty(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    best = _best_folder(tmp_path / "tessdata_best")
    monkeypatch.setattr(tesseract_module, "DEFAULT_DIR", best)

    tesseract = configured(sys.executable, "", 9)

    assert tesseract is not None
    assert tesseract.tessdata_dir == str(best)
    assert tesseract.arguments()[3:5] == ["--tessdata-dir", str(best)]


def test_configured_falls_back_to_tesseracts_own_models(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(tesseract_module, "DEFAULT_DIR", tmp_path / "absent")

    tesseract = configured(sys.executable, "", 9)

    assert tesseract is not None
    assert tesseract.tessdata_dir == ""
    assert "--tessdata-dir" not in tesseract.arguments()


# --- the real Tesseract, when this machine has one ------------------------------

_REAL = configured(
    os.environ.get("TESSERACT_CMD", ""), os.environ.get("TESSDATA_DIR", ""), 60
)


@pytest.mark.skipif(_REAL is None, reason="TESSERACT_CMD names no Tesseract here")
def test_the_real_tesseract_reads_a_rendered_page() -> None:
    """A synthetic page (a hand-built PDF rendered at 300 dpi), read by the
    Tesseract ``TESSERACT_CMD`` names: no real menu is involved."""
    assert _REAL is not None
    data = text_pdf(
        [
            [
                TextLine("Grilled salmon", 72, 100, size=20, bold=True),
                TextLine("Lemon butter and green beans", 72, 130, size=16),
            ]
        ]
    )
    with pdf.open_pdf(data) as document:
        assert document is not None
        grey = pdf.render_grey(document, 0, pdf.ocr_scale(595, 842))
    assert grey is not None

    words = read_words(grey.pgm, _REAL)

    assert words is not None
    texts = {word.text.lower().strip(",.") for word in words}
    assert {"grilled", "salmon", "lemon", "butter"} <= texts
