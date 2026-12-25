"""The tool that reads photographs through the server's own code (D107): it
starts only with both maximums and saves what was paid for. No real request, no
real menu."""

import json
import sys
from collections.abc import Iterator
from functools import partial
from pathlib import Path
from typing import Any

import pytest
import respx

from app.reading.reader import PageReader
from tests.fact_bakeoff_support import ENV as KEYS
from tests.reading_support import FakeTesseract, png
from tests.test_scan_photos import COPY, DISHES, answered, copied, hard_page, row
from tools import photo_server_check as tool
from tools.facts_server_check import REPOSITORY

MODEL = "gemini-3.1-flash-lite"
URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"
KEY = KEYS["GEMINI_API_KEY"]
ENV = {"GEMINI_API_KEY": KEY, "TESSERACT_CMD": sys.executable}


@pytest.fixture
def upstream() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        yield router


@pytest.fixture
def photos(tmp_path: Path) -> Path:
    """One photograph big enough to send, and one that is not."""
    (tmp_path / "one.png").write_bytes(png(700, 900))
    (tmp_path / "small.png").write_bytes(png(300, 420))
    dishes = [{"name": name, "description": text} for name, text in DISHES]
    rows = [
        {"request": "a", "photo": "one.png", "dishes": dishes},
        {"request": "b", "photo": "small.png", "dishes": dishes},
    ]
    path = tmp_path / "photos.jsonl"
    path.write_text("\n".join(json.dumps(r) for r in rows), encoding="utf-8")
    return path


def _args(photos: Path, *more: str) -> list[str]:
    return ["--photos", str(photos), "--model", MODEL, *more]


def _real(photos: Path, out: Path) -> list[str]:
    limits = ("--max-usd", "0.05", "--max-requests", "5")
    return _args(photos, "--out", str(out), *limits)


def test_a_dry_run_sends_nothing_and_says_the_most(
    photos: Path, upstream: respx.MockRouter, capsys: pytest.CaptureFixture[str]
) -> None:
    assert tool.main(_args(photos, "--dry-run"), {}) == 0
    said = capsys.readouterr().out
    assert "2 photographs: 1 requests" in said
    assert "never more than $0.0137" in said
    assert "Nothing was sent" in said
    assert not upstream.calls


@pytest.mark.parametrize(
    ("change", "said"),
    [
        (["--max-requests", "5"], "owner's yes"),
        (["--max-usd", "1"], "owner's yes"),
        (["--max-usd", "0.001", "--max-requests", "5"], "--max-usd is less"),
        (["--max-usd", "1", "--max-requests", "5"], "needs --out"),
        (
            ["--max-usd", "1", "--max-requests", "5", "--out", str(REPOSITORY / "x")],
            "outside the repository",
        ),
        (["--model", "gpt-6-luna"], "--model must be one of: gemini-3.1-flash-lite,"),
    ],
)
def test_it_does_not_start_when_something_is_missing(
    photos: Path,
    upstream: respx.MockRouter,
    capsys: pytest.CaptureFixture[str],
    change: list[str],
    said: str,
) -> None:
    assert tool.main(_args(photos, *change), ENV) == 2
    assert said in capsys.readouterr().err
    assert not upstream.calls


def test_it_does_not_start_without_a_key(photos: Path, tmp_path: Path) -> None:
    assert tool.main(_real(photos, tmp_path / "out"), {}) == 2
    assert not (tmp_path / "out").exists()


def test_a_run_reads_as_the_server_does_and_keeps_what_it_paid_for(
    photos: Path,
    tmp_path: Path,
    upstream: respx.MockRouter,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    fake = FakeTesseract([hard_page(), hard_page()])
    monkeypatch.setattr(tool, "PageReader", partial(PageReader, runner=fake))
    route = upstream.post(URL).mock(
        return_value=answered(copied(*COPY, row("טירמיסו")))
    )
    out = tmp_path / "out"

    assert tool.main(_real(photos, out), ENV) == 0

    assert route.call_count == 1
    summary: dict[str, Any] = json.loads((out / "summary.json").read_text())
    assert summary["photos"] == 2
    assert (summary["requests"], summary["billed_usd"]) == (1, 0.003575)
    assert (summary["copied_by_the_model"], summary["of_them_doubtful"]) == (1, 0)
    assert summary["scores"][tool.SERVED]["found"] == 2 * len(DISHES)
    assert summary["scores"][tool.SERVED]["invented_dishes"] == 1
    assert "שניצל" not in json.dumps(summary, ensure_ascii=False)
    shown = json.loads((out / "dishes.json").read_text(encoding="utf-8"))
    assert [dish["name"] for dish in shown["a"] if not dish["unsure"]] == [
        name for name, _ in DISHES
    ]
    assert [d["name"] for d in shown["a"] if d["unsure"]] == ["טירמיסו"]
    raw = json.loads((out / "raw/001.json").read_text(encoding="utf-8"))
    assert "usage" in raw["body"]
    everything = "".join(p.read_text() for p in out.rglob("*") if p.is_file())
    assert KEY not in everything + capsys.readouterr().out
