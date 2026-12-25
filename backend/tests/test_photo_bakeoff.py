"""Tests for the photo half of the model check (``tools/photo_bakeoff.py``).
Every request is mocked and every dish is invented."""

import io
import json
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from app.facts_model.photos import photo_prompt
from tests.fact_bakeoff_support import ENV
from tools import photo_bakeoff as pb

GEMINI = "https://generativelanguage.googleapis.com"
MODEL = "gemini-3.1-flash-lite"

PAGE_1 = [
    {"name": "סלט הבית", "description": "חסה, גבינת עזים ודבש", "price": "48"},
    {"name": "שניצל", "description": "עוף בפנקו", "price": "62"},
]
PAGE_2 = [{"name": "Grilled salmon", "description": "butter and lemon", "price": "89"}]


def _photos(folder: Path) -> Path:
    for name in ("one.jpg", "two.png"):
        (folder / name).write_bytes(b"not a real picture")
    rows = [
        {"request": "a", "photo": "one.jpg", "kind": "phone", "dishes": PAGE_1},
        {"request": "a", "photo": "two.png", "kind": "digital", "dishes": PAGE_2},
    ]
    path = folder / "photos.jsonl"
    path.write_text(
        "\n".join(json.dumps(row, ensure_ascii=False) for row in rows), "utf-8"
    )
    return path


def _copy(*dishes: dict[str, Any]) -> str:
    return json.dumps({"dishes": list(dishes), "missed": 0}, ensure_ascii=False)


def _perfect() -> str:
    return _copy(
        *({"page": 1, **dish} for dish in PAGE_1),
        *({"page": 2, **dish} for dish in PAGE_2),
    )


def _answer(text: str) -> httpx.Response:
    return httpx.Response(
        200,
        json={
            "candidates": [
                {"content": {"parts": [{"text": text}]}, "finishReason": "STOP"}
            ],
            "usageMetadata": {"promptTokenCount": 2000, "candidatesTokenCount": 400},
        },
    )


def _run(folder: Path, *extra: str, env: dict[str, str] = ENV) -> tuple[int, str]:
    out = io.StringIO()
    code = pb.main(
        ["--photos", str(_photos(folder)), "--out", str(folder / "out"), *extra],
        env=env,
        out=out,
        slots_dir=folder / "slots",
    )
    return code, out.getvalue()


def _score(folder: Path, reply: str) -> dict[str, Any]:
    file = folder / "reply.json"
    file.write_text(json.dumps({"a": reply}), encoding="utf-8")
    code, _ = _run(folder, "--reply", f"hand={file}")
    assert code == 0
    report: dict[str, Any] = json.loads((folder / "out/report.json").read_text())
    return report["hand"]


def test_a_perfect_copy_loses_and_invents_nothing(tmp_path: Path) -> None:
    score = _score(tmp_path, _perfect())
    assert (score["found"], score["exact_names"], score["dishes"]) == (3, 3, 3)
    for key in ("lost_words", "invented_words", "invented_dishes"):
        assert score[key] == 0
    assert score["right_prices"] == score["prices"] == 3
    # goat cheese, honey, chicken, salmon and butter; panko has its prefix.
    assert (score["danger_words"], score["lost_danger_words"]) == (5, 0)


def test_a_lost_danger_word_and_an_invented_one_are_counted(tmp_path: Path) -> None:
    score = _score(
        tmp_path,
        _copy(
            {"page": 1, "name": "סלט הבית", "description": "חסה ובצל", "price": "48"},
            {"page": 1, "name": "שניצל", "description": "עוף בפנקו", "price": "26"},
            {"page": 2, **PAGE_2[0]},
        ),
    )
    assert score["lost_danger_words"] == 2
    assert score["invented_words"] == 1
    assert (score["right_prices"], score["prices"]) == (2, 3)


def test_a_misread_word_is_lost_but_not_invented(tmp_path: Path) -> None:
    dish = {**PAGE_2[0], "page": 2, "description": "buttar and lemon"}
    score = _score(tmp_path, _copy(*({"page": 1, **d} for d in PAGE_1), dish))
    assert (score["lost_words"], score["invented_words"]) == (1, 0)
    assert score["lost_danger_words"] == 1


def test_a_dish_that_is_not_on_the_page_is_invented(tmp_path: Path) -> None:
    extra = {"page": 1, "name": "Chocolate cake", "description": "", "price": ""}
    reply = json.loads(_perfect())
    reply["dishes"] += [extra, "not a dish", {"page": 1}]
    score = _score(tmp_path, json.dumps(reply))
    assert (score["found"], score["invented_dishes"]) == (3, 1)


@pytest.mark.parametrize("reply", ["no JSON here", '{"dishes": 4}', "{broken}"])
def test_a_reply_that_cannot_be_read_loses_every_dish(
    tmp_path: Path, reply: str
) -> None:
    score = _score(tmp_path, reply)
    assert (score["found"], score["unread_requests"]) == (0, 1)


def test_the_dry_run_sends_nothing(tmp_path: Path) -> None:
    with respx.mock:
        code, text = _run(tmp_path, "--models", MODEL, "--dry-run", env={})
    assert code == 0
    assert "1 requests" in text
    assert "0 of 30 already sent" in text
    assert not (tmp_path / "slots").exists()


@respx.mock
def test_both_photos_go_in_one_request_and_the_key_stays_out(tmp_path: Path) -> None:
    route = respx.post(url__startswith=GEMINI).mock(return_value=_answer(_perfect()))
    code, text = _run(tmp_path, "--models", MODEL)
    assert code == 0
    assert route.call_count == 1
    body = json.loads(route.calls[0].request.content)
    parts = body["contents"][0]["parts"]
    assert [p["inlineData"]["mimeType"] for p in parts[:2]] == [
        "image/jpeg",
        "image/png",
    ]
    assert body["systemInstruction"]["parts"][0]["text"] == photo_prompt()
    assert f"| {MODEL} | 3/3 | 3/3 |" in text
    kept = "".join(p.read_text("utf-8") for p in (tmp_path / "out").iterdir())
    assert ENV["GEMINI_API_KEY"] not in text + kept


@respx.mock
@pytest.mark.parametrize("limit", [["--max-requests", "0"], ["--max-usd", "0"]])
def test_a_limit_stops_the_run_before_it_sends(
    tmp_path: Path, limit: list[str]
) -> None:
    route = respx.post(url__startswith=GEMINI).mock(return_value=_answer(_perfect()))
    code, text = _run(tmp_path, "--models", MODEL, *limit)
    assert code == 1
    assert route.call_count == 0
    assert f"| {MODEL} |" not in text


@respx.mock
def test_a_failed_request_and_a_missing_key_give_no_score(tmp_path: Path) -> None:
    respx.post(url__startswith=GEMINI).mock(return_value=httpx.Response(400, json={}))
    assert _run(tmp_path, "--models", MODEL)[0] == 1
    code, text = _run(tmp_path, "--models", MODEL, env={})
    assert code == 1
    assert "GEMINI_API_KEY is not set" in text


@respx.mock
def test_claude_gets_image_blocks(tmp_path: Path) -> None:
    reply = {
        "content": [{"type": "text", "text": _perfect()}],
        "stop_reason": "end_turn",
        "usage": {"input_tokens": 9, "output_tokens": 9},
    }
    route = respx.post("https://api.anthropic.com/v1/messages").mock(
        return_value=httpx.Response(200, json=reply)
    )
    assert _run(tmp_path, "--models", "claude-haiku-5-5")[0] == 0
    content = json.loads(route.calls[0].request.content)["messages"][0]["content"]
    assert [block["type"] for block in content] == ["image", "image", "text"]


def test_a_bad_input_is_refused(tmp_path: Path) -> None:
    code, text = _run(tmp_path, "--models", "gpt-6-luna", "--dry-run")
    assert code == 2
    assert "not built for openai" in text
    path = tmp_path / "bad.jsonl"
    for line in ("", "{}", '{"request": "a", "photo": "none.jpg", "dishes": [1]}'):
        path.write_text(line, encoding="utf-8")
        with pytest.raises(pb.InputError):
            pb.read_photos(path)


def _eval_folder(folder: Path) -> list[str]:
    (folder / "truth").mkdir()
    units = []
    for name, kind in (("a", "phone"), ("b", "digital")):
        (folder / f"{name}.jpg").write_bytes(name.encode())
        units.append({"id": name, "path": f"{name}.jpg"})
        truth = {
            "menu": name,
            "kind": kind,
            "categories": [{"name": "", "dishes": PAGE_1}],
        }
        (folder / f"truth/{name}.json").write_text(json.dumps(truth), "utf-8")
    units.append({"id": "c", "path": "c.pdf"})
    (folder / "units.json").write_text(json.dumps(units), "utf-8")
    return ["--units", str(folder / "units.json"), "--truth", str(folder / "truth")]


def _compare(folder: Path, args: list[str], *extra: str) -> tuple[int, str]:
    out = io.StringIO()
    code = pb.main(
        [*args, "--out", str(folder / "out"), "--models", MODEL, *extra],
        env=ENV,
        out=out,
        slots_dir=folder / "slots",
    )
    return code, out.getvalue()


@respx.mock
def test_an_eval_folder_works_as_it_is_and_kinds_are_counted_apart(
    tmp_path: Path,
) -> None:
    args = _eval_folder(tmp_path)
    page = _copy(*({"page": 1, **dish} for dish in PAGE_1))
    route = respx.post(url__startswith=GEMINI).mock(
        side_effect=[_answer(page), _answer(_copy())]
    )
    assert "2 photographs, 4 dishes" in _compare(tmp_path, args, "--dry-run")[1]
    assert route.call_count == 0
    assert _compare(tmp_path, args)[0] == 0
    report = json.loads((tmp_path / "out/report.json").read_text())[MODEL]
    assert report["found"] == 2
    kinds = report["kinds"]
    assert (kinds["phone"]["found"], kinds["digital"]["found"]) == (2, 0)


@respx.mock
def test_a_run_that_stopped_goes_on_and_pays_for_nothing_twice(tmp_path: Path) -> None:
    args = _eval_folder(tmp_path)
    page = _copy(*({"page": 1, **dish} for dish in PAGE_1))
    route = respx.post(url__startswith=GEMINI).mock(
        side_effect=[_answer(page), httpx.Response(400, json={}), _answer(page)]
    )
    assert _compare(tmp_path, args)[0] == 1
    assert route.call_count == 2
    code, text = _compare(tmp_path, args)
    assert (code, route.call_count) == (0, 3)
    assert f"| {MODEL} | 4/4 |" in text
    # What the first run spent still counts: the same cent buys nothing new.
    (tmp_path / "b.jpg").write_bytes(b"another picture")
    assert _compare(tmp_path, args, "--max-usd", "0.014")[0] == 1
    assert route.call_count == 3


def test_units_need_their_transcriptions(tmp_path: Path) -> None:
    args = _eval_folder(tmp_path)
    assert _compare(tmp_path, args[:2], "--dry-run")[0] == 2
    (tmp_path / "a.jpg").unlink()
    assert "a: no JPEG or PNG" in _compare(tmp_path, args, "--dry-run")[1]
