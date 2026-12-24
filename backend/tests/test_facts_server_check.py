"""The tool that reads dishes through the server's own code: it starts only
with both maximums, keeps to them, and saves what was paid for. No real request."""

import json
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from tests.facts_support import KEY, MODEL, URL, FakeModel, asked
from tests.test_facts_google_cloud import HAIKU, HAIKU_URL, METADATA
from tools.facts_server_check import REPOSITORY, main

ENV = {"ANTHROPIC_API_KEY": KEY}


@pytest.fixture
def upstream() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        yield router


@pytest.fixture
def dishes(tmp_path: Path) -> Path:
    path = tmp_path / "dishes.json"
    rows = [
        {
            "id": f"s{n}",
            "category": "",
            "name": f"סטייק {n}",
            "description": "",
            "options": [{"name": "תוספת", "values": ["סלט", "אורז"]}],
        }
        for n in range(70)
    ]
    path.write_text(json.dumps(rows, ensure_ascii=False), encoding="utf-8")
    return path


def _args(dishes: Path, *more: str, model: str = MODEL) -> list[str]:
    return ["--dishes", str(dishes), "--model", model, *more]


def _real(dishes: Path, out: Path, usd: str = "1", requests: str = "50") -> list[str]:
    limits = ("--max-usd", usd, "--max-requests", requests)
    return _args(dishes, "--out", str(out), *limits)


def _json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def test_a_dry_run_sends_nothing_and_says_the_most(
    dishes: Path, upstream: respx.MockRouter, capsys: pytest.CaptureFixture[str]
) -> None:
    assert main(_args(dishes, "--dry-run"), {}) == 0
    said = capsys.readouterr().out
    # Menus of 60 and 10 dishes, 25 in a request.
    assert "70 dishes, 2 menus: 4 requests, at most 6 with retries" in said
    assert "Nothing was sent" in said


@pytest.mark.parametrize(
    ("drop", "message"),
    [("--max-usd", "owner's yes"), ("--max-requests", "owner's yes")],
)
def test_it_does_not_start_without_both_maximums(
    dishes: Path,
    tmp_path: Path,
    upstream: respx.MockRouter,
    capsys: pytest.CaptureFixture[str],
    drop: str,
    message: str,
) -> None:
    args = _real(dishes, tmp_path / "out")
    at = args.index(drop)
    del args[at : at + 2]
    assert main(args, ENV) == 2
    assert message in capsys.readouterr().err
    assert not (tmp_path / "out").exists()


@pytest.mark.parametrize("usd", ["0", "-1", "inf", "nan"])
def test_a_maximum_is_a_real_amount(dishes: Path, tmp_path: Path, usd: str) -> None:
    with pytest.raises(SystemExit):
        main(_real(dishes, tmp_path / "out", usd=usd), ENV)


def test_other_reasons_not_to_start(
    dishes: Path, tmp_path: Path, upstream: respx.MockRouter
) -> None:
    out = tmp_path / "out"
    assert main(_real(dishes, REPOSITORY / "check"), ENV) == 2
    assert main(_real(dishes, tmp_path), ENV) == 2  # not empty
    assert main(_real(dishes, out, usd="0.001"), ENV) == 2
    assert main(_real(dishes, out, requests="3"), ENV) == 2
    assert main(_real(dishes, out), {}) == 2  # no key
    assert main(_args(dishes, "--dry-run", model="nobody"), ENV) == 2
    assert main(_args(dishes, "--dry-run", "--cache", model="gpt-6-luna"), ENV) == 2
    assert not out.exists()


def test_what_it_reads_is_kept_as_the_scorer_reads_it(
    dishes: Path, tmp_path: Path, upstream: respx.MockRouter
) -> None:
    model = FakeModel()
    upstream.post(URL).mock(side_effect=model)
    out = tmp_path / "out"

    assert main(_real(dishes, out), ENV) == 0

    assert sorted(len(asked(r)) for r in model.requests) == [10, 10, 25, 25]
    maps = _json(out / "in/map.json")
    assert sorted(i for ids in maps.values() for i in ids.values()) == sorted(
        f"s{n}" for n in range(70)
    )
    for name, ids in maps.items():
        reply = json.loads(_json(out / f"out/r1_{name}.json")["text"])
        assert [d["id"] for d in reply["dishes"]] == list(ids)
    assert len(_json(out / "records.json")["dishes"]) == 70
    assert len(list((out / "raw").iterdir())) == 4
    summary = _json(out / "summary.json")
    assert (summary["read"], summary["requests"], summary["stopped"]) == (70, 4, None)
    # 4 requests of 1,000 tokens in and 200 out.
    assert summary["billed_usd"] == pytest.approx(0.0008)
    assert KEY not in "".join(p.read_text() for p in out.rglob("*.json"))


def test_the_maximums_hold_when_every_answer_is_bad(
    dishes: Path, tmp_path: Path, upstream: respx.MockRouter
) -> None:
    model = FakeModel(lambda _id, _text: None)
    upstream.post(URL).mock(side_effect=model)
    out = tmp_path / "out"

    assert main(_real(dishes, out, requests="4"), ENV) == 1

    # Three batches and one retry; the second menu is never begun.
    assert len(model.requests) == 4
    assert _json(out / "summary.json")["stopped"] == "badResponse"
    known = {i for ids in _json(out / "in/map.json").values() for i in ids.values()}
    assert len(known) == 70  # the dishes nobody asked about are there too


def test_the_money_stops_it(
    dishes: Path, tmp_path: Path, upstream: respx.MockRouter
) -> None:
    model = FakeModel(tokens_in=9000, tokens_out=15_000)
    upstream.post(URL).mock(side_effect=model)
    out = tmp_path / "out"

    main(_real(dishes, out, usd="0.03"), ENV)

    summary = _json(out / "summary.json")
    assert len(model.requests) < 4
    assert summary["billed_usd"] + summary["bill_unknown_usd"] <= 0.03


def test_a_run_cut_short_keeps_what_it_paid_for(
    dishes: Path, tmp_path: Path, upstream: respx.MockRouter
) -> None:
    model = FakeModel()

    def answer(request: httpx.Request) -> httpx.Response:
        if len(model.requests) == 2:
            raise KeyboardInterrupt
        return model(request)

    upstream.post(URL).mock(side_effect=answer)
    out = tmp_path / "out"

    with pytest.raises(KeyboardInterrupt):
        main(_real(dishes, out), ENV)

    summary = _json(out / "summary.json")
    records = _json(out / "records.json")["dishes"]
    assert summary["stopped"] == "interrupted"
    assert summary["read"] == len(records) >= 25
    assert summary["billed_usd"] >= len(records) / 25 * 0.0002
    # The third request was sent, and nobody learned its bill.
    assert summary["bill_unknown_usd"] > 0
    known = {i for ids in _json(out / "in/map.json").values() for i in ids.values()}
    assert len(known) == 70


def test_a_refused_request_costs_nothing_and_ends_the_run(
    dishes: Path, tmp_path: Path, upstream: respx.MockRouter
) -> None:
    route = upstream.post(URL).respond(400, json={"error": {"message": "schema"}})
    out = tmp_path / "out"

    assert main([*_real(dishes, out), "--cache"], ENV) == 1

    summary = _json(out / "summary.json")
    assert len(route.calls) == 4  # the warm-up and the first menu's three
    assert (summary["billed_usd"], summary["bill_unknown_usd"]) == (0, 0)
    assert _json(out / "records.json")["dishes"] == {}
    assert "schema" in _json(out / "raw/001.json")["body"]


def test_a_laptop_can_lend_its_identity(
    dishes: Path, tmp_path: Path, upstream: respx.MockRouter
) -> None:
    model = FakeModel()
    route = upstream.post(HAIKU_URL).mock(side_effect=model)
    metadata = upstream.route(url__startswith=METADATA).respond(500)
    env = {
        "FACTS_CHECK_PROJECT": "stand-in-project",
        "FACTS_CHECK_TOKEN": "lent-token",
    }
    args = _real(dishes, tmp_path / "out")
    args[args.index(MODEL)] = HAIKU

    assert main(args, {"FACTS_CHECK_TOKEN": "lent-token"}) == 2
    assert main(args, env) == 0
    assert route.calls[0].request.headers["authorization"] == "Bearer lent-token"
    assert not metadata.called


@pytest.mark.parametrize(
    "text",
    [
        "",
        "{",
        "[]",
        '[{"name": "x"}]',
        '[{"id": "a", "name": ""}]',
        '[{"id": "a", "name": "x"}, {"id": "a", "name": "y"}]',
        '[{"id": "a", "name": "x", "options": [{"label": "z"}]}]',
    ],
)
def test_a_broken_file_is_refused(tmp_path: Path, text: str) -> None:
    path = tmp_path / "dishes.json"
    path.write_text(text, encoding="utf-8")
    assert main(_args(path, "--dry-run"), {}) == 2


def test_menus_are_kept_whole_when_the_file_names_them(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    path = tmp_path / "dishes.jsonl"
    rows = [{"id": f"a{n}", "menu_id": f"m{n % 3}", "name": "סלט"} for n in range(6)]
    path.write_text("\n".join(map(json.dumps, rows)), encoding="utf-8")
    assert main(_args(path, "--dry-run"), {}) == 0
    assert "6 dishes, 3 menus: 3 requests" in capsys.readouterr().out


def test_the_kept_instructions_are_in_the_plan(
    dishes: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    args = _args(dishes, "--dry-run", "--cache", "--batch-dishes", "10")
    assert main(args, {}) == 0
    assert "8 requests, at most 10 with retries" in capsys.readouterr().out
    assert httpx.URL(URL).host not in capsys.readouterr().out
