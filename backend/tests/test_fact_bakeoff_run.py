"""Tests for a whole run of the fact bake-off (D64, proposed), through its
command line: the report's numbers, the predictions files, ``--max-usd``,
``--dry-run``, early stops, and that no key reaches anything it writes or
prints. Every provider is respx; every dish is invented."""

import io
import json
import re
from collections.abc import Callable
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from app.facts_bakeoff import cli
from app.facts_bakeoff.cli import main, parser
from app.facts_bakeoff.dishes import plan_requests, read_dishes
from app.facts_bakeoff.request_cap import SLOTS_DIR
from app.facts_bakeoff.run import RunOptions, body_for, guard_usd
from app.facts_model.prompt import system_prompt
from tests.fact_bakeoff_support import (
    ANTHROPIC_URL,
    ENV,
    OPENAI_URL,
    SCHEMA,
    SECRETS,
    answer_text,
    anthropic_reply,
    dish_row,
    entry,
    facts,
    gemini_reply,
    gemini_url,
    openai_reply,
    write_jsonl,
)

GEMINI_URL = gemini_url("gemini-3.1-flash-lite")
DISH_NAMES = ("Aubergine-Zebra", "חציל-זברה", "Quince-Walrus")
"""Invented names no report may repeat."""

TRUTH = {
    "m1-a": facts(dairy="core", protein_level="high", carb_facts=["keto_core"]),
    "m1-b": facts(gluten="core", carb_facts=["carb_body"]),
    "m2-a": facts(meat="removable"),
}


@pytest.fixture
def files(tmp_path: Path) -> dict[str, Path]:
    """A dishes file of two menus (two dishes, then one) and its truth."""
    dishes = write_jsonl(
        tmp_path / "dishes.jsonl",
        [
            dish_row("m1-a", "m1", DISH_NAMES[0]),
            dish_row("m1-b", "m1", DISH_NAMES[1]),
            dish_row("m2-a", "m2", DISH_NAMES[2]),
        ],
    )
    truth = write_jsonl(
        tmp_path / "truth.jsonl", [{"id": i, "facts": f} for i, f in TRUTH.items()]
    )
    return {"dishes": dishes, "truth": truth, "out": tmp_path / "bakeoff_work"}


def _user_text(request: httpx.Request) -> str:
    body = json.loads(request.content)
    if "contents" in body:
        return str(body["contents"][0]["parts"][0]["text"])
    return str(body["messages"][-1]["content"])


def answering(
    shape: Callable[..., dict[str, Any]],
    record: Callable[[str], Any] = lambda local: facts(),
    **tokens: int,
) -> Callable[[httpx.Request], httpx.Response]:
    """A provider that answers every dish of a request with ``record``."""

    def respond(request: httpx.Request) -> httpx.Response:
        ids = re.findall(r"^\[(d\d+)\]$", _user_text(request), flags=re.MULTILINE)
        text = answer_text({local: record(local) for local in ids})
        return httpx.Response(200, json=shape(text, **tokens))

    return respond


def run(
    args: list[str], files: dict[str, Path], env: dict[str, str] | None = None
) -> tuple[int, str]:
    """Runs the command line; returns its exit code and what it printed."""
    out = io.StringIO()
    ticks = iter(range(0, 100000, 2))
    code = main(
        ["--dishes", str(files["dishes"]), "--out", str(files["out"]), *args],
        env=ENV if env is None else env,
        out=out,
        sleep=lambda seconds: None,
        clock=lambda: float(next(ticks)),
        now=lambda: datetime(2026, 12, 22, 9, 30, tzinfo=UTC),
        slots_dir=files["out"].parent / "request_slots",
    )
    return code, out.getvalue()


def everything_written(files: dict[str, Path]) -> str:
    """Every file of the work folder, joined."""
    return "\n".join(
        path.read_text(encoding="utf-8") for path in sorted(files["out"].iterdir())
    )


# --- a whole run -----------------------------------------------------------------


def test_a_run_with_truth_writes_predictions_and_a_scored_costed_report(
    files: dict[str, Path],
) -> None:
    def claude(local: str) -> Any:
        # The first dish of each request gets m1-a's record: right for m1-a,
        # wrong for m2-a (dairy, meat, protein and one carb fact too many);
        # m1-b gets an empty record (its gluten and its carb fact are missed).
        return TRUTH["m1-a"] if local == "d1" else facts()

    with respx.mock() as router:
        anthropic = router.post(ANTHROPIC_URL).mock(
            side_effect=answering(
                anthropic_reply, claude, tokens_in=1000, tokens_out=200
            )
        )
        google = router.post(GEMINI_URL).mock(
            side_effect=answering(
                gemini_reply, tokens_in=2000, tokens_out=300, thoughts=100
            )
        )
        code, printed = run(
            [
                "--truth",
                str(files["truth"]),
                "--models",
                "claude-haiku-5-5,gemini-3.1-flash-lite",
            ],
            files,
        )

    assert code == 0
    assert (anthropic.call_count, google.call_count) == (2, 2)
    assert sorted(p.name for p in files["out"].iterdir()) == [
        "predictions_claude-haiku-5-5.jsonl",
        "predictions_gemini-3.1-flash-lite.jsonl",
        "report.json",
        "report.md",
    ]
    report = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))
    assert report["run_at"] == "2026-12-22 09:30 UTC"
    assert (report["dishes"], report["menus"], report["requests"]) == (3, 2, 2)
    assert report["has_truth"] is True and report["truth_dishes"] == 3
    haiku, flash = report["models"]

    assert haiku["effort"] == "low" and haiku["json_mode"] == "schema"
    assert haiku["dishes"] == {"answered": 3, "invalid": 0, "missing": 0, "not_sent": 0}
    assert haiku["tokens"] == {"input": 2000, "output": 400, "thinking": None}
    assert haiku["cost"]["usd_spent"] == pytest.approx(0.0004)
    assert haiku["cost"]["menus_measured"] == 2
    assert haiku["cost"]["usd_per_menu"] == pytest.approx(0.0002)
    assert haiku["cost"]["usd_per_1000_menus"] == pytest.approx(0.2)
    assert haiku["cost"]["batch_usd_per_1000_menus"] == pytest.approx(0.1)
    assert haiku["cost"]["usd_per_dish"] == pytest.approx(0.0004 / 3)
    assert haiku["cost"]["median_seconds_per_menu"] == 2.0
    assert haiku["scores"]["scored_dishes"] == 3
    assert haiku["scores"]["groups"]["dairy"]["exact"] == 2
    assert haiku["scores"]["groups"]["gluten"]["core_called_none"] == 1
    assert haiku["scores"]["all_groups"]["exact"] == 39
    assert haiku["scores"]["protein_level"]["correct"] == 2
    assert haiku["scores"]["carb_facts"]["micro_f1"] == pytest.approx(0.5)

    assert flash["effort"] == "minimal"
    assert flash["tokens"] == {"input": 4000, "output": 800, "thinking": 200}
    assert flash["cost"]["usd_spent"] == pytest.approx(
        (4000 * 0.25 + 800 * 1.50) / 1_000_000
    )
    assert flash["scores"]["all_groups"]["core_called_none"] == 2
    assert report["usd_spent"] == pytest.approx(0.0004 + 0.0022)
    assert report["agreement"][0]["roles_alike"] == 40
    assert "Spent $0.0026" in printed

    rows = [
        json.loads(line)
        for line in (files["out"] / "predictions_claude-haiku-5-5.jsonl")
        .read_text(encoding="utf-8")
        .splitlines()
    ]
    assert [(r["id"], r["menu_id"], r["status"]) for r in rows] == [
        ("m1-a", "m1", "ok"),
        ("m1-b", "m1", "ok"),
        ("m2-a", "m2", "ok"),
    ]
    assert rows[0]["facts"] == TRUTH["m1-a"]


def test_the_answers_are_scored_with_the_dish_table_unless_told_not_to(
    tmp_path: Path,
) -> None:
    truth = facts(dairy="possible", dairy_kind="other")
    files = {
        "dishes": write_jsonl(
            tmp_path / "dishes.jsonl", [dish_row("a", "m", "Moussaka")]
        ),
        "truth": write_jsonl(tmp_path / "t.jsonl", [{"id": "a", "facts": truth}]),
        "out": tmp_path / "bakeoff_work",
    }
    args = ["--truth", str(files["truth"]), "--models", "claude-haiku-5-5"]
    for extra, exact in ([], 1), (["--no-dish-table"], 0):
        with respx.mock() as router:
            router.post(ANTHROPIC_URL).mock(side_effect=answering(anthropic_reply))
            assert run([*args, *extra], files)[0] == 0
        report = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))
        assert report["dish_table"] is not bool(extra)
        assert report["models"][0]["scores"]["groups"]["dairy"]["exact"] == exact
        # The predictions keep what the model wrote.
        lines = files["out"] / "predictions_claude-haiku-5-5.jsonl"
        assert json.loads(lines.read_text(encoding="utf-8"))["facts"] == facts()


def test_the_report_reads_as_tables_and_names_the_dangerous_error(
    files: dict[str, Path],
) -> None:
    with respx.mock() as router:
        router.post(ANTHROPIC_URL).mock(side_effect=answering(anthropic_reply))
        run(["--truth", str(files["truth"]), "--models", "claude-haiku-5-5"], files)

    text = (files["out"] / "report.md").read_text(encoding="utf-8")

    assert text.startswith("# Fact-extractor bake-off report\n")
    assert "3 dishes in 2 menus (2 requests a model" in text
    assert (
        "| Claude Haiku 5.5 | `claude-haiku-5-5` | low | schema | $0.100 / $0.500 |"
        in text
    )
    assert "## Did the answers come, and were they valid" in text
    assert "## Cost and speed" in text
    assert "## Quality against the approved truth" in text
    assert "| `dairy` | 66.7% (2 of 3) | 66.7% (2 of 3) | 1 of 1 |" in text
    assert "### Claude Haiku 5.5, by ingredient group" in text
    assert "## How alike the models answer" not in text, "one model has no pair"


def test_without_truth_the_report_has_validity_cost_and_agreement_only(
    files: dict[str, Path],
) -> None:
    with respx.mock() as router:
        router.post(ANTHROPIC_URL).mock(side_effect=answering(anthropic_reply))
        router.post(OPENAI_URL).mock(
            side_effect=answering(
                openai_reply, lambda local: facts(dairy="core"), reasoning=40
            )
        )
        code, _ = run(["--models", "claude-haiku-5-5,gpt-6-luna"], files)

    report = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))
    text = (files["out"] / "report.md").read_text(encoding="utf-8")

    assert code == 0
    assert report["has_truth"] is False
    assert "scores" not in report["models"][0]
    assert report["models"][1]["tokens"]["thinking"] == 80
    assert report["agreement"] == [
        {
            "first": "claude-haiku-5-5",
            "second": "gpt-6-luna",
            "dishes": 3,
            "roles": 42,
            "roles_alike": 39,
            "role_agreement": 39 / 42,
            "dishes_all_roles_alike": 0,
            "dish_agreement": 0.0,
        }
    ]
    assert "No truth file: validity, cost, speed and agreement only." in text
    assert "## Quality against the approved truth" not in text
    assert "| Claude Haiku 5.5 | GPT-6 Luna | 3 | 92.9% (39 of 42) | 0.0% (0) |" in text


def test_invalid_missing_and_unreadable_answers_are_counted_and_kept_as_written(
    files: dict[str, Path],
) -> None:
    def respond(request: httpx.Request) -> httpx.Response:
        if "[d2]" in _user_text(request):
            text = answer_text({"d1": facts(dairy="plenty")})
            return httpx.Response(200, json=anthropic_reply(text))
        return httpx.Response(200, json=anthropic_reply("I cannot say.", 500, 40))

    with respx.mock() as router:
        router.post(ANTHROPIC_URL).mock(side_effect=respond)
        code, _ = run(["--models", "claude-haiku-5-5"], files)

    report = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))
    model = report["models"][0]
    rows = [
        json.loads(line)
        for line in (files["out"] / "predictions_claude-haiku-5-5.jsonl")
        .read_text(encoding="utf-8")
        .splitlines()
    ]

    assert code == 0
    assert model["dishes"] == {"answered": 0, "invalid": 1, "missing": 2, "not_sent": 0}
    assert model["requests"]["unreadable"] == 1
    assert model["tokens"]["input"] == 1500, "an unreadable reply is still billed"
    assert rows[0] == {
        "id": "m1-a",
        "menu_id": "m1",
        "status": "invalid",
        "facts": facts(dairy="plenty"),
        "errors": ["facts.groups.dairy: is not an allowed value"],
    }
    assert rows[1] == {"id": "m1-b", "menu_id": "m1", "status": "missing"}
    assert rows[2] == {"id": "m2-a", "menu_id": "m2", "status": "missing"}


def test_a_long_menu_is_split_and_its_parts_are_one_menu_in_the_cost(
    files: dict[str, Path],
) -> None:
    with respx.mock() as router:
        route = router.post(ANTHROPIC_URL).mock(side_effect=answering(anthropic_reply))
        run(["--models", "claude-haiku-5-5", "--max-dishes-per-request", "1"], files)

    cost = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))[
        "models"
    ][0]["cost"]

    assert route.call_count == 3
    assert cost["menus_measured"] == 2
    assert cost["usd_per_menu"] == pytest.approx(0.0003)
    assert cost["median_seconds_per_menu"] == 3.0, "4 s for two parts, 2 s for one"


def test_effort_can_be_raised_for_one_model_and_is_sent_and_reported(
    files: dict[str, Path],
) -> None:
    with respx.mock() as router:
        anthropic = router.post(ANTHROPIC_URL).mock(
            side_effect=answering(anthropic_reply)
        )
        google = router.post(GEMINI_URL).mock(side_effect=answering(gemini_reply))
        run(
            [
                "--models",
                "claude-haiku-5-5,gemini-3.1-flash-lite",
                "--effort",
                "claude-haiku-5-5=high",
                "--max-output-tokens",
                "9000",
            ],
            files,
        )

    report = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))
    sent = json.loads(anthropic.calls.last.request.content)
    other = json.loads(google.calls.last.request.content)

    assert [m["effort"] for m in report["models"]] == ["high", "minimal"]
    assert sent["output_config"]["effort"] == "high"
    assert sent["max_tokens"] == 9000
    assert sent["system"] == system_prompt()
    assert other["generationConfig"]["thinkingConfig"] == {"thinkingLevel": "minimal"}


# --- the spending limit ----------------------------------------------------------


def test_max_usd_stops_before_the_request_that_could_pass_it(
    files: dict[str, Path],
) -> None:
    requests = plan_requests(read_dishes(files["dishes"]), 60)
    options = RunOptions(max_output_tokens=16000, timeout=300, output_tokens_per_dish=1)
    model = entry("claude-haiku-5-5")
    first = guard_usd(
        model,
        body_for(model, "low", requests[0], SCHEMA, system_prompt(), options),
        options,
    )
    limit = first + 0.0001

    with respx.mock(assert_all_called=False) as router:
        anthropic = router.post(ANTHROPIC_URL).mock(
            side_effect=answering(anthropic_reply, tokens_in=1000, tokens_out=5000)
        )
        google = router.post(GEMINI_URL).mock(side_effect=answering(gemini_reply))
        code, printed = run(
            [
                "--models",
                "claude-haiku-5-5,gemini-3.1-flash-lite",
                "--max-usd",
                f"{limit:.6f}",
            ],
            files,
        )

    report = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))
    haiku, flash = report["models"]

    assert code == 0
    assert anthropic.call_count == 1, "the second request was not sent"
    assert google.call_count == 0, "one limit covers every model of the run"
    assert haiku["dishes"] == {"answered": 2, "invalid": 0, "missing": 0, "not_sent": 1}
    assert flash["dishes"]["not_sent"] == 3
    assert "the spending limit of" in haiku["halted"]
    assert report["usd_spent"] == pytest.approx(0.0026) and report["usd_spent"] < limit
    assert "claude-haiku-5-5 stopped early: the spending limit" in printed
    rows = (
        (files["out"] / "predictions_gemini-3.1-flash-lite.jsonl")
        .read_text(encoding="utf-8")
        .splitlines()
    )
    assert [json.loads(row)["status"] for row in rows] == ["not_sent"] * 3


def test_the_default_spending_limit_is_two_dollars() -> None:
    assert parser().parse_args([]).max_usd == 2.00
    assert parser().parse_args([]).max_dishes_per_request == 60


def test_a_limit_of_zero_sends_nothing(files: dict[str, Path]) -> None:
    with respx.mock(assert_all_called=False) as router:
        route = router.post(ANTHROPIC_URL).mock(side_effect=answering(anthropic_reply))
        code, _ = run(["--models", "claude-haiku-5-5", "--max-usd", "0"], files)

    assert code == 0
    assert route.call_count == 0


# --- the request limit -----------------------------------------------------------


def slots(files: dict[str, Path], url: str) -> int:
    """How many requests the provider of ``url`` has been counted."""
    folder = files["out"].parent / "request_slots" / httpx.URL(url).host
    return len(list(folder.iterdir())) if folder.is_dir() else 0


def test_the_default_request_limit_is_thirty_in_one_fixed_folder() -> None:
    assert parser().parse_args([]).max_requests == 30
    assert SLOTS_DIR == Path(cli.__file__).parents[2] / "bakeoff_work/request_slots"


def test_the_request_limit_holds_over_every_run(files: dict[str, Path]) -> None:
    """Two requests a run and a limit of three: the second run sends one,
    the third none, each into a work folder of its own."""
    args = ["--models", "gemini-3.1-flash-lite", "--max-requests", "3"]
    sent = []
    printed = ""
    for name in ("first", "second", "third"):
        with respx.mock(assert_all_called=False) as router:
            route = router.post(GEMINI_URL).mock(side_effect=answering(gemini_reply))
            code, printed = run([*args, "--out", str(files["out"] / name)], files)
        assert code == 0
        sent.append(route.call_count)

    assert sent == [2, 1, 0]
    assert slots(files, GEMINI_URL) == 3
    assert (
        "gemini-3.1-flash-lite stopped early: the limit of 3 requests to "
        "generativelanguage.googleapis.com, over every run, is reached"
    ) in printed
    report = json.loads(
        (files["out"] / "third" / "report.json").read_text(encoding="utf-8")
    )
    assert report["models"][0]["dishes"]["not_sent"] == 3


def test_a_retry_takes_a_slot_of_its_own(files: dict[str, Path]) -> None:
    with respx.mock() as router:
        route = router.post(GEMINI_URL).respond(429)
        run(["--models", "gemini-3.1-flash-lite", "--max-requests", "2"], files)

    assert route.call_count == 2, "the first try and one retry, then no more"
    assert slots(files, GEMINI_URL) == 2


def test_two_models_of_one_provider_share_its_limit(files: dict[str, Path]) -> None:
    second = gemini_url("gemini-3.5-flash-lite")
    with respx.mock(assert_all_called=False) as router:
        one = router.post(GEMINI_URL).mock(side_effect=answering(gemini_reply))
        two = router.post(second).mock(side_effect=answering(gemini_reply))
        run(
            [
                "--models",
                "gemini-3.1-flash-lite,gemini-3.5-flash-lite",
                "--max-requests",
                "3",
            ],
            files,
        )

    assert (one.call_count, two.call_count) == (2, 1)


def test_a_request_that_never_arrived_keeps_its_slot(files: dict[str, Path]) -> None:
    with respx.mock() as router:
        router.post(GEMINI_URL).mock(side_effect=httpx.ReadTimeout("slow"))
        run(["--models", "gemini-3.1-flash-lite"], files)

    assert slots(files, GEMINI_URL) == 2


def test_a_limit_of_no_requests_sends_none(files: dict[str, Path]) -> None:
    with respx.mock(assert_all_called=False) as router:
        route = router.post(GEMINI_URL).mock(side_effect=answering(gemini_reply))
        code, _ = run(["--models", "gemini-3.1-flash-lite", "--max-requests=0"], files)
        refused, printed = run(
            ["--models", "gemini-3.1-flash-lite", "--max-requests=-1"], files
        )

    assert (code, refused, route.call_count) == (0, 2, 0)
    assert "--max-requests must not be negative" in printed


def test_a_request_with_an_unknown_bill_counts_against_the_limit(
    files: dict[str, Path],
) -> None:
    """A timeout may have been billed: the guard counts its high guess."""
    with respx.mock(assert_all_called=False) as router:
        route = router.post(ANTHROPIC_URL).mock(side_effect=httpx.ReadTimeout("slow"))
        run(["--models", "claude-haiku-5-5", "--max-usd", "0.012"], files)

    model = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))[
        "models"
    ][0]

    assert route.call_count == 1
    assert model["requests"]["failed"] == 1
    assert model["requests"]["not_sent"] == 1
    assert model["errors"] == ["network: ReadTimeout"]
    assert model["cost"]["usd_spent"] == 0.0


# --- the dry run -----------------------------------------------------------------


def test_a_dry_run_sends_nothing_writes_nothing_and_needs_no_key(
    files: dict[str, Path],
) -> None:
    with respx.mock(assert_all_called=False) as router:
        route = router.route().respond(500)
        code, printed = run(
            ["--models", "claude-haiku-5-5,gemma-4-26b-cloudflare", "--dry-run"],
            files,
            env={},
        )

    assert code == 0
    assert not route.called
    assert not files["out"].exists()
    assert printed.startswith("DRY RUN: nothing is sent.")
    assert f"claude-haiku-5-5: 2 requests to {ANTHROPIC_URL}" in printed
    assert "thinking level low, JSON mode schema, key from ANTHROPIC_API_KEY" in printed
    assert "accounts/{CLOUDFLARE_ACCOUNT_ID}/ai/v1/chat/completions" in printed
    assert "thinking level provider default, JSON mode none" in printed
    assert "request 1: menu m1 part 1/1, 2 dishes, about " in printed
    assert "200 out" in printed, "100 output tokens a dish by default"
    assert "Estimated for the run: $" in printed
    assert "(the spending limit is $2.00)" in printed


def test_a_dry_runs_estimate_is_the_token_guess_at_the_tables_prices(
    files: dict[str, Path],
) -> None:
    _, printed = run(
        [
            "--models",
            "gemini-helium",
            "--dry-run",
            "--output-tokens-per-dish",
            "1000",
        ],
        files,
        env={},
    )

    found = re.findall(r"about (\d+) tokens in, (\d+) out, about \$([\d.]+)", printed)
    assert [int(out) for _, out, _ in found] == [2000, 1000]
    for tokens_in, tokens_out, dollars in found:
        expected = (int(tokens_in) * 1.50 + int(tokens_out) * 7.50) / 1_000_000
        assert float(dollars) == pytest.approx(expected, abs=1e-5)
    # Each printed request is already rounded, so the sum of the printed
    # figures and the printed total may differ in the last digit shown.
    total = sum(float(dollars) for _, _, dollars in found)
    stated = re.search(r"Estimated for the run: \$([\d.]+)", printed)
    assert stated is not None
    assert float(stated.group(1)) == pytest.approx(total, abs=1e-4)


def test_show_payload_prints_the_first_request_body_and_no_key(
    files: dict[str, Path],
) -> None:
    code, printed = run(
        ["--models", "gpt-6-luna", "--dry-run", "--show-payload"], files
    )

    assert code == 0
    assert '"reasoning_effort": "none"' in printed
    assert f"מנה: {DISH_NAMES[1]}" in printed, "the payload is the real request"
    assert printed.count('"model": "gpt-6-luna"') == 1, "the first request only"
    assert not [secret for secret in SECRETS if secret in printed]


# --- keys ------------------------------------------------------------------------


def test_no_key_appears_in_anything_printed_or_written(files: dict[str, Path]) -> None:
    key = ENV["OPENAI_API_KEY"]
    with respx.mock() as router:
        anthropic = router.post(ANTHROPIC_URL).mock(
            side_effect=answering(anthropic_reply)
        )
        router.post(GEMINI_URL).respond(
            403, json={"error": {"message": f"key {ENV['GEMINI_API_KEY']} refused"}}
        )
        router.post(OPENAI_URL).respond(
            401, json={"error": {"message": f"Incorrect API key provided: {key}"}}
        )
        code, printed = run(
            [
                "--truth",
                str(files["truth"]),
                "--models",
                "claude-haiku-5-5,gemini-3.1-flash-lite,gpt-6-luna",
            ],
            files,
        )

    written = everything_written(files)

    assert code == 0
    assert anthropic.calls.last.request.headers["x-api-key"] == ENV["ANTHROPIC_API_KEY"]
    assert "HTTP 401: Incorrect API key provided: [secret]" in written
    assert "HTTP 403: key [secret] refused" in written
    for secret in SECRETS:
        assert secret not in printed
        assert secret not in written
    assert "ANTHROPIC_API_KEY" not in written, "not even the variable's name"


def test_no_dish_text_reaches_the_report_or_the_screen(files: dict[str, Path]) -> None:
    with respx.mock() as router:
        router.post(ANTHROPIC_URL).mock(side_effect=answering(anthropic_reply))
        _, printed = run(
            ["--truth", str(files["truth"]), "--models", "claude-haiku-5-5"], files
        )

    reports = (files["out"] / "report.md").read_text(encoding="utf-8") + (
        files["out"] / "report.json"
    ).read_text(encoding="utf-8")

    for name in DISH_NAMES:
        assert name not in reports
        assert name not in printed


def test_a_model_whose_key_is_not_set_is_skipped_and_the_others_run(
    files: dict[str, Path],
) -> None:
    env = {"ANTHROPIC_API_KEY": ENV["ANTHROPIC_API_KEY"]}
    with respx.mock(assert_all_called=False) as router:
        router.post(ANTHROPIC_URL).mock(side_effect=answering(anthropic_reply))
        openai = router.post(OPENAI_URL).respond(200, json={})
        code, printed = run(["--models", "gpt-6-luna,claude-haiku-5-5"], files, env=env)

    report = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))
    luna, haiku = report["models"]

    assert code == 0
    assert openai.call_count == 0
    assert luna["halted"] == "the environment variable OPENAI_API_KEY is not set"
    assert luna["dishes"]["not_sent"] == 3
    assert haiku["dishes"]["answered"] == 3
    assert (
        "gpt-6-luna stopped early: the environment variable OPENAI_API_KEY" in printed
    )
    text = (files["out"] / "report.md").read_text(encoding="utf-8")
    assert "- GPT-6 Luna stopped early: the environment variable OPENAI_API_KEY" in text


# --- early stops and odd replies -------------------------------------------------


def test_three_failures_in_a_row_stop_a_model(tmp_path: Path) -> None:
    files = {
        "dishes": write_jsonl(
            tmp_path / "dishes.jsonl", [dish_row(f"d{n}", f"m{n}") for n in range(5)]
        ),
        "out": tmp_path / "out",
    }
    with respx.mock() as router:
        route = router.post(ANTHROPIC_URL).respond(
            404, json={"error": {"type": "not_found_error", "message": "model: x"}}
        )
        code, printed = run(["--models", "claude-haiku-5-5"], files)

    model = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))[
        "models"
    ][0]

    assert code == 0
    assert route.call_count == 3
    assert model["halted"] == "3 requests in a row failed"
    assert model["dishes"] == {"answered": 0, "invalid": 0, "missing": 3, "not_sent": 2}
    assert model["errors"] == ["HTTP 404: model: x"]
    assert model["cost"]["usd_per_menu"] is None
    assert "request 1/5 failed" in printed


def test_cut_off_fenced_and_uncounted_replies_each_show_in_the_report(
    files: dict[str, Path],
) -> None:
    def respond(request: httpx.Request) -> httpx.Response:
        if "[d2]" in _user_text(request):
            payload = openai_reply('{"dishes": [', finish="length")
            return httpx.Response(200, json=payload)
        payload = openai_reply("```json\n" + answer_text({"d1": facts()}) + "\n```")
        del payload["usage"]
        return httpx.Response(200, json=payload)

    with respx.mock() as router:
        router.post(OPENAI_URL).mock(side_effect=respond)
        run(["--models", "gpt-6-luna"], files)

    model = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))[
        "models"
    ][0]
    text = (files["out"] / "report.md").read_text(encoding="utf-8")

    assert model["requests"]["truncated"] == 1
    assert model["requests"]["unreadable"] == 1
    assert model["requests"]["fenced"] == 1
    assert model["requests"]["no_token_count"] == 1
    assert model["dishes"] == {"answered": 1, "invalid": 0, "missing": 2, "not_sent": 0}
    assert "1 replies carried no token count" in text


def test_a_retried_request_is_counted(files: dict[str, Path]) -> None:
    answer = answering(anthropic_reply)
    calls = {"n": 0}

    def respond(request: httpx.Request) -> httpx.Response:
        calls["n"] += 1
        return httpx.Response(429) if calls["n"] == 1 else answer(request)

    with respx.mock() as router:
        route = router.post(ANTHROPIC_URL).mock(side_effect=respond)
        run(["--models", "claude-haiku-5-5"], files)

    model = json.loads((files["out"] / "report.json").read_text(encoding="utf-8"))[
        "models"
    ][0]

    assert route.call_count == 3
    assert model["requests"]["retried"] == 1
    assert model["dishes"]["answered"] == 3


# --- usage errors ----------------------------------------------------------------


@pytest.mark.parametrize(
    ("args", "words"),
    [
        (["--models", "gpt-9"], "error: unknown model 'gpt-9'"),
        ([], "error: give --dishes and --models"),
        (["--models", "gpt-6-luna", "--effort", "minimal"], "effort must be one of"),
        (
            ["--models", "gpt-6-luna", "--effort", "claude-haiku-5-5=low"],
            "--effort names a model that is not run",
        ),
        (["--models", "gpt-6-luna", "--max-usd", "-1"], "must be positive"),
        (
            ["--models", "gpt-6-luna", "--max-dishes-per-request", "0"],
            "must be 1 or more",
        ),
        (["--models", "gpt-6-luna", "--truth", "nowhere.jsonl"], "cannot read"),
        (["--models", "gpt-6-luna", "--schema", "nowhere.json"], "cannot read"),
        (["--models", "gpt-6-luna", "--prices", "nowhere.json"], "cannot read"),
        (["--models", "gpt-6-luna", "--prompt", "nowhere.md"], "error: "),
    ],
)
def test_a_usage_error_exits_2_before_anything_is_sent(
    files: dict[str, Path], args: list[str], words: str
) -> None:
    with respx.mock(assert_all_called=False) as router:
        route = router.route().respond(500)
        code, printed = run(args, files)

    assert code == 2
    assert words in printed
    assert not route.called
    assert not files["out"].exists()


def test_list_models_shows_the_table_and_no_key(files: dict[str, Path]) -> None:
    out = io.StringIO()

    code = main(["--list-models"], env=ENV, out=out)

    printed = out.getvalue()
    assert code == 0
    assert (
        "claude-haiku-5-5\n  Claude Haiku 5.5 (anthropic, id `claude-haiku-5-5`)"
        in printed
    )
    assert "$0.1 / $0.5 per 1M tokens in / out; batch $0.05 / $0.25" in printed
    assert "key from CLOUDFLARE_API_TOKEN; thinking level provider default" in printed
    assert "Gemini Helium (quality ceiling only)" in printed
    assert not [secret for secret in SECRETS if secret in printed]


def test_the_tool_is_a_thin_door_to_the_same_main() -> None:
    import tools.fact_bakeoff as tool

    assert tool.main is main
    assert "--max-usd" in (tool.__doc__ or "")
