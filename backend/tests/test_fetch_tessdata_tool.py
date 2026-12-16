"""Tests for the tool that fetches the tessdata_best models (#571). Nothing
is downloaded: the fetch is a fake serving stand-in bytes, pinned here by
their own sha256 in place of the real models'."""

import hashlib
import io
import re
from pathlib import Path

import httpx

from app.reading.tessdata import BEST_MODELS, SOURCE_COMMIT, model_url
from tools.fetch_tessdata import ensure_models, main

_FILES = {"heb.traineddata": b"hebrew stand-in", "eng.traineddata": b"english stand-in"}
_PINS = {name: hashlib.sha256(data).hexdigest() for name, data in _FILES.items()}


class _Site:
    """Serves each model's address from ``files``; records what was asked."""

    def __init__(self, files: dict[str, bytes]) -> None:
        self.files = files
        self.asked: list[str] = []

    def __call__(self, url: str) -> bytes:
        self.asked.append(url)
        for name, data in self.files.items():
            if url == model_url(name):
                return data
        raise httpx.ConnectError("no such address")


def test_the_pins_are_two_sha256_at_one_commit() -> None:
    assert set(BEST_MODELS) == {"heb.traineddata", "eng.traineddata"}
    for name, pin in BEST_MODELS.items():
        assert re.fullmatch(r"[0-9a-f]{64}", pin)
        assert model_url(name) == (
            "https://raw.githubusercontent.com/tesseract-ocr/tessdata_best/"
            f"{SOURCE_COMMIT}/{name}"
        )
    assert re.fullmatch(r"[0-9a-f]{40}", SOURCE_COMMIT)


def test_both_models_are_fetched_checked_and_written(tmp_path: Path) -> None:
    site = _Site(_FILES)
    dest = tmp_path / "tessdata_best"

    results = ensure_models(dest, models=_PINS, fetch=site)

    assert results == [
        (True, "ready: heb.traineddata downloaded and verified"),
        (True, "ready: eng.traineddata downloaded and verified"),
    ]
    assert {path.name: path.read_bytes() for path in dest.iterdir()} == _FILES
    assert site.asked == [model_url(name) for name in _FILES]


def test_a_download_that_is_not_the_pin_is_never_written(tmp_path: Path) -> None:
    site = _Site({**_FILES, "heb.traineddata": b"other bytes"})
    dest = tmp_path / "tessdata_best"

    results = ensure_models(dest, models=_PINS, fetch=site)

    actual = hashlib.sha256(b"other bytes").hexdigest()
    assert results[0] == (
        False,
        "checksumMismatch: heb.traineddata was not written "
        f"(expected sha256 {_PINS['heb.traineddata']}, actual {actual})",
    )
    assert results[1][0] is True
    assert sorted(path.name for path in dest.iterdir()) == ["eng.traineddata"]


def test_a_file_already_in_place_is_kept_and_not_downloaded(tmp_path: Path) -> None:
    dest = tmp_path / "tessdata_best"
    dest.mkdir()
    (dest / "heb.traineddata").write_bytes(_FILES["heb.traineddata"])
    site = _Site(_FILES)

    results = ensure_models(dest, models=_PINS, fetch=site)

    assert results[0] == (True, "ready: heb.traineddata is already in place")
    assert site.asked == [model_url("eng.traineddata")]


def test_a_wrong_file_in_place_is_replaced(tmp_path: Path) -> None:
    dest = tmp_path / "tessdata_best"
    dest.mkdir()
    (dest / "heb.traineddata").write_bytes(b"tessdata_fast, say")

    results = ensure_models(dest, models=_PINS, fetch=_Site(_FILES))

    assert all(ready for ready, _ in results)
    assert (dest / "heb.traineddata").read_bytes() == _FILES["heb.traineddata"]
    assert not list(dest.glob(".*.part"))


def test_a_failed_download_names_the_file(tmp_path: Path) -> None:
    results = ensure_models(tmp_path, models=_PINS, fetch=_Site({}))

    assert results == [
        (False, "downloadFailed: heb.traineddata: ConnectError"),
        (False, "downloadFailed: eng.traineddata: ConnectError"),
    ]
    assert not list(tmp_path.iterdir())


def test_the_tool_exits_0_only_when_both_are_in_place(tmp_path: Path) -> None:
    out = io.StringIO()
    status = main(
        ["--dest", str(tmp_path / "models")],
        fetch=_Site(_FILES),
        models=_PINS,
        stdout=out,
    )

    assert status == 0
    lines = out.getvalue().splitlines()
    assert lines[:2] == [
        "ready: heb.traineddata downloaded and verified",
        "ready: eng.traineddata downloaded and verified",
    ]
    assert lines[2].startswith("set TESSDATA_DIR=")

    out = io.StringIO()
    status = main(
        ["--dest", str(tmp_path / "other")],
        fetch=_Site({"heb.traineddata": _FILES["heb.traineddata"]}),
        models=_PINS,
        stdout=out,
    )

    assert status == 1
    assert out.getvalue().splitlines()[-1] == (
        "downloadFailed: eng.traineddata: ConnectError"
    )
